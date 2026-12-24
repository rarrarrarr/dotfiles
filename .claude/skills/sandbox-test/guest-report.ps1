<#
.SYNOPSIS
    Reports an install.ps1 run in a Windows Sandbox guest in one short output: the step
    results, the console transcript without its noise, and whether the tools work.

.DESCRIPTION
    Prints three parts:

    1. steps.txt, the "==> name exit=N seconds=N" result lines.
    2. The transcript ($Log) with known noise taken out: winget's license lines, download
       URLs, progress bars and hash checks, git's and uv's progress, blank and repeated
       lines. A run of more than $KeepIndented lines indented 4+ spaces (like the
       per-value registry diffs) is cut to its first $KeepIndented lines and a count,
       unless it has an error in it. Everything else is kept, so an unexpected line still
       shows. The last line says how many lines were left out; -Raw prints them all.
    3. Checks, one "ok" or "FAIL" line each, with PATH reloaded from the registry as a
       new terminal would have it: git, pwsh, node (from mise's shims), npm, uv, mise,
       each package in npm\packages.txt, uv\tools.txt, dotnet\tools.txt and
       scoop\apps.txt, uv's and .NET's tool folders on PATH,
       UV_CONFIG_FILE, the Claude hook's Python, and the links install.ps1 makes.

    Reads files only; it changes nothing. The transcript can be read while it's still
    being written.
#>
param(
    [string]$Log = 'C:\test\run.log',
    [string]$Steps = 'C:\test\steps.txt',
    [string]$DotfilesPath = (Join-Path $HOME 'src\dotfiles'),
    # Only the newest install run in the transcript (a second run appends to the same one).
    [switch]$LastRun,
    # The whole transcript, without its header (wrapped lines are still joined).
    [switch]$Raw,
    [switch]$NoChecks,
    [int]$KeepIndented = 3
)

# --- 1. Step results ----------------------------------------------------------------
'--- steps.txt'
if (Test-Path $Steps) { Get-Content $Steps } else { "(no $Steps)" }

# --- 2. Transcript -------------------------------------------------------------------
"--- $Log"
if (-not (Test-Path $Log)) { "(no $Log)" }
else {
    $lines = @(Get-Content $Log)

    # The transcript hard-wraps output at the console's width, so a line that long
    # continues on the next; so does one a character short, when the wrap fell on a
    # space, which is dropped. The width is the most common length among lines of 80+
    # characters, when at least 3 have it (typed commands aren't wrapped, so the
    # longest line can be longer). A line that starts a step, a warning or a prompt is
    # never treated as a continuation.
    $common = $lines | Where-Object { $_.Length -ge 80 } | Group-Object Length |
        Sort-Object Count -Descending | Select-Object -First 1
    if ($common -and $common.Count -ge 3) {
        $width = [int]$common.Name
        $joined = New-Object System.Collections.Generic.List[string]
        $carry = ''
        foreach ($line in $lines) {
            if ($carry -and $line -match '^(==> |WARNING: |PS [A-Za-z]:\\)') {
                $joined.Add($carry.TrimEnd())
                $carry = ''
            }
            if ($line.Length -eq $width) { $carry += $line; continue }
            if ($line.Length -eq $width - 1) { $carry += $line + ' '; continue }
            $joined.Add(($carry + $line).TrimEnd())
            $carry = ''
        }
        if ($carry) { $joined.Add($carry) }
        $lines = $joined.ToArray()
    }

    # Skip the transcript header: everything up to the second line of asterisks.
    $stars = 0
    for ($i = 0; $i -lt $lines.Count -and $stars -lt 2; $i++) {
        if ($lines[$i] -match '^\*{10,}$') { $stars++ }
    }
    $from = $(if ($stars -eq 2) { $i } else { 0 })
    $to = $lines.Count

    $prompt = '^PS [A-Za-z]:\\[^>]*> '
    if ($LastRun) {
        $start = -1
        for ($i = $lines.Count - 1; $i -ge $from; $i--) {
            if ($lines[$i] -match $prompt -and $lines[$i] -match 'install') { $start = $i; break }
        }
        if ($start -lt 0) { '(no install command found in the transcript, so all of it follows)' }
        else {
            $from = $start
            for ($i = $start + 1; $i -lt $lines.Count; $i++) {
                if ($lines[$i] -match $prompt) { $to = $i; break }
            }
        }
    }

    $noise = @(
        '^This application is licensed to you by its owner'
        '^Microsoft is not responsible for, nor does it grant'
        '^Downloading https?://'
        '[\u2580-\u259F]'                         # progress bars (winget, mise)
        '^Successfully verified installer hash'
        '^Starting package install'
        '^Command line alias added: '
        '^(Extracting archive|Successfully extracted archive)'
        '^remote: '
        '^(Receiving|Resolving|Counting|Compressing) (objects|deltas)'
        '^ \+ \S+=='                              # uv: one line per resolved package
        '^(Resolved|Prepared|Installed|Uninstalled|Audited) \d+ packages? in'
        '^\s*[-\\|/]?\s*$'                        # blank lines and spinner frames
    ) -join '|'
    $errorLike = 'error|exception|fail|CategoryInfo|FullyQualifiedErrorId'

    $kept = New-Object System.Collections.Generic.List[string]
    $previous = $null
    $total = $to - $from
    if ($total -le 0) { '(nothing after the transcript header)' }
    elseif ($Raw) { $lines[$from..($to - 1)] }
    else {
        foreach ($line in $lines[$from..($to - 1)]) {
            if ($line -match $prompt -and $line.Length -gt 200) { $line = $line.Substring(0, 200) + ' ...' }
            if ($line -match $noise -or $line -eq $previous) { continue }
            $kept.Add($line)
            $previous = $line
        }

        # Shorten long runs of lines indented 4+ spaces, unless one looks like an error.
        $kept = $kept.ToArray()
        $shown = 0
        $i = 0
        while ($i -lt $kept.Count) {
            $j = $i
            while ($j -lt $kept.Count -and $kept[$j] -match '^ {4,}\S') { $j++ }
            if ($j -eq $i) { $kept[$i]; $shown++; $i++; continue }
            $run = $kept[$i..($j - 1)]
            if ($run.Count -le $KeepIndented + 1 -or ($run -match $errorLike)) { $run; $shown += $run.Count }
            else {
                $run[0..($KeepIndented - 1)]
                "    ... ($($run.Count - $KeepIndented) more lines like these)"
                $shown += $KeepIndented
            }
            $i = $j
        }
        "(transcript: $shown of $total lines shown; -Raw shows all)"
    }
}

if ($NoChecks) { return }

# --- 3. Checks -----------------------------------------------------------------------
'--- checks'
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
$script:failed = 0
$script:passed = 0
function Write-Check([bool]$Ok, [string]$Name, [string]$Detail) {
    if ($Ok) { $script:passed++ } else { $script:failed++ }
    '{0,-4}  {1}: {2}' -f $(if ($Ok) { 'ok' } else { 'FAIL' }), $Name, $Detail
}
# First line of a command's output, stderr included, without 5.1's error wrappers.
function Get-FirstLine([scriptblock]$Command) {
    $out = & { $ErrorActionPreference = 'Continue'; & $Command 2>&1 } | Select-Object -First 1
    "$out".Trim()
}
function Get-ListFile($Path) {
    Get-Content $Path | ForEach-Object { ($_ -replace '#.*$', '').Trim() } | Where-Object { $_ }
}

foreach ($tool in 'git', 'pwsh', 'node', 'npm', 'uv', 'mise') {
    $cmd = Get-Command $tool -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { Write-Check $false $tool 'not on PATH'; continue }
    $version = Get-FirstLine { & $cmd.Source --version }
    if ($tool -eq 'node') {
        $shims = Join-Path $env:LOCALAPPDATA 'mise\shims'
        $fromMise = $cmd.Source -like "$shims\*"
        Write-Check $fromMise $tool "$version from $($cmd.Source)$(if (-not $fromMise) { ", not mise's shims ($shims)" })"
    }
    else { Write-Check $true $tool "$version from $($cmd.Source)" }
}

$npmList = Join-Path $DotfilesPath 'npm\packages.txt'
if (-not (Test-Path $npmList)) { Write-Check $false 'npm packages' "no $npmList" }
elseif (Get-Command npm -ErrorAction SilentlyContinue) {
    $globals = & { $ErrorActionPreference = 'Continue'; npm ls -g --depth=0 --json 2>$null | Out-String }
    $installed = @{}
    try { foreach ($p in ($globals | ConvertFrom-Json).dependencies.PSObject.Properties) { $installed[$p.Name] = $p.Value.version } } catch { }
    foreach ($p in Get-ListFile $npmList) {
        $name = $p -replace '(?<=.)@[^/]*$', ''
        if ($installed.ContainsKey($name)) {
            $bin = Get-Command ($name -replace '^@[^/]+/', '') -ErrorAction SilentlyContinue | Select-Object -First 1
            Write-Check $true "npm $name" "$($installed[$name])$(if ($bin) { ", $($bin.Source)" })"
        }
        else { Write-Check $false "npm $name" 'not in npm ls -g' }
    }
}

$uvList = Join-Path $DotfilesPath 'uv\tools.txt'
if (-not (Test-Path $uvList)) { Write-Check $false 'uv tools' "no $uvList" }
elseif (Get-Command uv -ErrorAction SilentlyContinue) {
    $tools = @{}
    foreach ($line in (& { $ErrorActionPreference = 'Continue'; uv tool list 2>$null })) {
        if ($line -match '^(\S+) v(\S+)') { $tools[$Matches[1]] = $Matches[2] }
    }
    foreach ($t in Get-ListFile $uvList) {
        Write-Check $tools.ContainsKey($t) "uv tool $t" $(if ($tools.ContainsKey($t)) { $tools[$t] } else { 'not in uv tool list' })
    }
    $uvBin = Get-FirstLine { uv tool dir --bin }
    $onPath = @($env:Path -split ';' | Where-Object { $_.TrimEnd('\') -eq $uvBin.TrimEnd('\') }).Count -gt 0
    Write-Check $onPath "uv tool folder on PATH" $uvBin
}

$dotnetList = Join-Path $DotfilesPath 'dotnet\tools.txt'
if (-not (Test-Path $dotnetList)) { Write-Check $false '.NET tools' "no $dotnetList" }
elseif (Get-Command dotnet -ErrorAction SilentlyContinue) {
    $tools = @{}
    foreach ($line in (& { $ErrorActionPreference = 'Continue'; dotnet tool list -g 2>$null })) {
        if ($line -match '^(\S+)\s+(\d\S*)') { $tools[$Matches[1]] = $Matches[2] }
    }
    foreach ($t in Get-ListFile $dotnetList) {
        Write-Check $tools.ContainsKey($t) "dotnet tool $t" $(if ($tools.ContainsKey($t)) { $tools[$t] } else { 'not in dotnet tool list -g' })
    }
    $dotnetBin = Join-Path $HOME '.dotnet\tools'
    $onPath = @($env:Path -split ';' | Where-Object { $_.TrimEnd('\') -eq $dotnetBin }).Count -gt 0
    Write-Check $onPath ".NET tool folder on PATH" $dotnetBin
}

$scoopList = Join-Path $DotfilesPath 'scoop\apps.txt'
if (-not (Test-Path $scoopList)) { Write-Check $false 'scoop apps' "no $scoopList" }
elseif (-not (Get-Command scoop.cmd -ErrorAction SilentlyContinue)) { Write-Check $false 'scoop' 'not on PATH' }
else {
    $apps = @{}
    $export = & { $ErrorActionPreference = 'Continue'; scoop.cmd export 2>$null | Out-String }
    try { foreach ($a in ($export | ConvertFrom-Json).apps) { if ($a.Info -notmatch 'Install failed') { $apps[$a.Name] = $a.Version } } } catch { }
    foreach ($a in Get-ListFile $scoopList) {
        Write-Check $apps.ContainsKey($a) "scoop app $a" $(if ($apps.ContainsKey($a)) { $apps[$a] } else { 'not in scoop export' })
    }
}

$uvConfig = [Environment]::GetEnvironmentVariable('UV_CONFIG_FILE', 'User')
$wantUvConfig = Join-Path $DotfilesPath 'uv\uv.toml'
Write-Check ($uvConfig -eq $wantUvConfig) 'UV_CONFIG_FILE' $(if ($uvConfig) { $uvConfig } else { '(not set)' })

$hookPython = Join-Path $HOME 'AppData\Local\Programs\Python\Python314\python.exe'
if (Test-Path $hookPython) { Write-Check $true 'hook python' "$(Get-FirstLine { & $hookPython --version }) at $hookPython" }
else { Write-Check $false 'hook python' "no $hookPython" }

$links = [ordered]@{
    (Join-Path $HOME '.claude\settings.json')      = 'SymbolicLink'
    (Join-Path $HOME '.claude\CLAUDE.md')          = 'SymbolicLink'
    (Join-Path $HOME '.claude\hooks')              = 'Junction'
    (Join-Path $HOME '.config\mise\config.toml')   = 'SymbolicLink'
}
foreach ($path in $links.Keys) {
    $item = Get-Item $path -Force -ErrorAction SilentlyContinue
    $name = $path.Replace($HOME, '~')
    if (-not $item) { Write-Check $false $name 'missing'; continue }
    $target = "$(@($item.Target)[0])"
    $ok = $item.LinkType -eq $links[$path] -and $target -like "$DotfilesPath\*"
    if ($item.LinkType) { Write-Check $ok $name "$($item.LinkType) -> $target" }
    else { Write-Check $false $name 'a plain file or folder, not a link (a copy, if install.ps1 warned it could not make a symlink)' }
}

"checks: $script:passed ok, $script:failed failed"
