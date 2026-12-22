## START TAB COMPLETION

# show all tab completion options for a command
Set-PSReadlineKeyHandler -Key Tab -Function MenuComplete

# az cli tab completion:
Register-ArgumentCompleter -Native -CommandName az -ScriptBlock {
    param($commandName, $wordToComplete, $cursorPosition)
    $completion_file = New-TemporaryFile
    $env:ARGCOMPLETE_USE_TEMPFILES = 1
    $env:_ARGCOMPLETE_STDOUT_FILENAME = $completion_file
    $env:COMP_LINE = $wordToComplete
    $env:COMP_POINT = $cursorPosition
    $env:_ARGCOMPLETE = 1
    $env:_ARGCOMPLETE_SUPPRESS_SPACE = 0
    $env:_ARGCOMPLETE_IFS = "`n"
    $env:_ARGCOMPLETE_SHELL = 'powershell'
    az 2>&1 | Out-Null
    Get-Content $completion_file | Sort-Object | ForEach-Object {
        [System.Management.Automation.CompletionResult]::new($_, $_, "ParameterValue", $_)
    }
    Remove-Item $completion_file, Env:\_ARGCOMPLETE_STDOUT_FILENAME, Env:\ARGCOMPLETE_USE_TEMPFILES, Env:\COMP_LINE, Env:\COMP_POINT, Env:\_ARGCOMPLETE, Env:\_ARGCOMPLETE_SUPPRESS_SPACE, Env:\_ARGCOMPLETE_IFS, Env:\_ARGCOMPLETE_SHELL
}

# winget tab completion: 
Register-ArgumentCompleter -Native -CommandName winget -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
        [Console]::InputEncoding = [Console]::OutputEncoding = $OutputEncoding = [System.Text.Utf8Encoding]::new()
        $Local:word = $wordToComplete.Replace('"', '""')
        $Local:ast = $commandAst.ToString().Replace('"', '""')
        winget complete --word="$Local:word" --commandline "$Local:ast" --position $cursorPosition | ForEach-Object {
            [System.Management.Automation.CompletionResult]::new($_, $_, 'ParameterValue', $_)
        }
}

# npm tab completion. For `npm run <script>` this reads the scripts from package.json
# itself, so it's instant: like npm, it uses the nearest package.json at or above the
# current folder. Everything else (commands, flags, package names) comes from npm's
# own completion, which takes about 0.4s per Tab since it starts Node.
#
# `npm completion` is meant for bash: it reads the command line from COMP_CWORD,
# COMP_LINE and COMP_POINT, and refuses to run unless MSYSTEM is MINGW32 or MINGW64.
# So this sets those for the one call, the way bash/bashrc does, and puts back
# whatever was there before.
Register-ArgumentCompleter -Native -CommandName npm -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    $words = @($commandAst.CommandElements | ForEach-Object { $_.ToString() })
    # The word being completed; it's a new, empty one after a trailing space.
    $index = if ($wordToComplete) { $words.Count - 1 } else { $words.Count }

    if ($index -ne 2 -or $words[1] -notin 'run', 'run-script', 'rum', 'urn') {
        if (-not $wordToComplete) { $words += '' }
        $line = $commandAst.Extent.Text.Substring(0, [Math]::Min($cursorPosition - $commandAst.Extent.StartOffset, $commandAst.Extent.Text.Length))
        $compEnv = @{ COMP_CWORD = "$index"; COMP_LINE = $line; COMP_POINT = "$($line.Length)"; MSYSTEM = 'MINGW64' }
        $saved = @{}
        foreach ($name in $compEnv.Keys) { $saved[$name] = [Environment]::GetEnvironmentVariable($name); [Environment]::SetEnvironmentVariable($name, $compEnv[$name]) }
        try { $results = @(npm completion -- @words 2>$null) }
        finally { foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) } }
        foreach ($r in $results) {
            if (-not $r) { continue }
            [System.Management.Automation.CompletionResult]::new($r, $r, 'ParameterValue', $r)
        }
        return
    }

    $dir = (Get-Location -PSProvider FileSystem).ProviderPath
    while ($dir -and -not (Test-Path -LiteralPath (Join-Path $dir 'package.json'))) { $dir = Split-Path $dir }
    if (-not $dir) { return }
    try { $scripts = (Get-Content -LiteralPath (Join-Path $dir 'package.json') -Raw | ConvertFrom-Json -AsHashtable).scripts }
    catch { return }
    if (-not $scripts) { return }

    $prefix = $wordToComplete.Trim('''', '"')
    foreach ($name in $scripts.Keys) {
        if (-not $name.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $text = if ($name -match '[\s''"`$;,(){}@&|<>#]') { "'$($name -replace "'", "''")'" } else { $name }
        [System.Management.Automation.CompletionResult]::new($text, $name, 'ParameterValue', $scripts[$name])
    }
}

# 1. Generate completion scripts off the main thread so that the prompt is instantly available.
#    Each only if its command is installed: on Linux and macOS (install.sh), gh, glab and
#    azd usually aren't, and a missing one would print an error at every start.
$global:__completionJob = Start-ThreadJob {
    if (Get-Command dotnet -ErrorAction Ignore) { dotnet completions script pwsh }
    if (Get-Command gh     -ErrorAction Ignore) { gh completion -s powershell }
    if (Get-Command glab   -ErrorAction Ignore) { glab completion -s powershell }
    if (Get-Command azd    -ErrorAction Ignore) { azd completion powershell }
    if (Get-Command uv     -ErrorAction Ignore) { uv generate-shell-completion powershell }
    if (Get-Command uvx    -ErrorAction Ignore) { uvx --generate-shell-completion powershell }
}

# 2. When the prompt is idle and the job is done, load everything into this session
$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -Action {
    if ($global:__completionJob.State -notin 'Completed', 'Failed') { return }   # not ready, try next idle
    $lines = (Receive-Job $global:__completionJob | Out-String) -split '\r?\n'
    Remove-Job $global:__completionJob
    # `using` statements must come first in a script, and dotnet's and uv's completion
    # scripts each start with the same ones. Move them to the top, once each: a repeated
    # `using namespace` silently breaks the -Native completers that rely on it.
    $using = $lines | Where-Object { $_ -match '^\s*using\s' } | ForEach-Object Trim | Select-Object -Unique
    $rest  = $lines | Where-Object { $_ -notmatch '^\s*using\s' }
    Invoke-Expression ((@($using) + @($rest)) -join "`n")
    if (Get-Module -ListAvailable posh-git) { Import-Module posh-git -Global }   # from pwsh/modules.txt
    Unregister-Event -SubscriptionId $EventSubscriber.SubscriptionId
}

## END TAB COMPLETION


# PSReadLine Tweaks

Set-PSReadLineKeyHandler -Key UpArrow   -Function HistorySearchBackward        # type "git", press Up: only git history
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward
Set-PSReadLineKeyHandler -Chord Ctrl+u -Function BackwardDeleteLine
Set-PSReadLineOption -HistoryNoDuplicates

# Aliases. A PowerShell alias can't include arguments, so these are functions;
# @args passes on anything typed after them (gs -s runs git status -s).

function gs { git status @args }
