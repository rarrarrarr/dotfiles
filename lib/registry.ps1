# Registry helpers shared by install.ps1 and install-admin.ps1, which dot-source
# this file. Written for Windows PowerShell 5.1, like both scripts.

# Lists the values in a .reg file's text that the registry doesn't have yet, as
# objects with Setting ("HKCU\key\name"), Now (what the registry has) and Repo
# (what the file says). Reading needs no admin, even for HKEY_LOCAL_MACHINE.
#
# It understands what the repo's files use: dword, string and hex (binary)
# values, a key's default value (@=) and deleted values (=-). A line it can't
# read counts as different, so it never wrongly says everything is set.
function Get-RegDifferences($Text) {
    $show = { param($v) if ($null -eq $v) { '(not set)' } elseif ($v -is [byte[]]) { $h = ($v | ForEach-Object { $_.ToString('x2') }) -join ''; if ($h.Length -gt 24) { $h.Substring(0, 24) + '...' } else { $h } } elseif ($v -is [string]) { "`"$v`"" } else { "$v" } }
    $key = $null
    foreach ($line in ($Text -split '\r?\n')) {
        $line = $line.Trim()
        if (-not $line -or $line.StartsWith(';') -or $line -like 'Windows Registry Editor*') { continue }
        if ($line -match '^\[(.+)\]$') { $keyName = $Matches[1]; $key = Get-Item -LiteralPath "Registry::$keyName" -ErrorAction SilentlyContinue; continue }
        if ($line -notmatch '^(@|"((?:[^"\\]|\\.)*)")=(.*)$') { [pscustomobject]@{ Setting = "$keyName ($line)"; Now = '?'; Repo = '?' }; continue }
        $name = if ($Matches[1] -eq '@') { '' } else { $Matches[2] -replace '\\(.)', '$1' }
        $data = $Matches[3]
        if ($data -eq '-') { $want = $null }
        elseif ($data -match '^dword:([0-9a-fA-F]{8})$') { $want = [Convert]::ToUInt32($Matches[1], 16) }
        elseif ($data -match '^"(.*)"$') { $want = $Matches[1] -replace '\\(.)', '$1' }
        elseif ($data -match '^hex:([0-9a-fA-F]{2}(,[0-9a-fA-F]{2})*)?$') { $want = [byte[]]@($data.Substring(4) -split ',' | Where-Object { $_ } | ForEach-Object { [Convert]::ToByte($_, 16) }) }
        else { [pscustomobject]@{ Setting = "$keyName ($line)"; Now = '?'; Repo = '?' }; continue }
        # Assigned directly: `$have = if (...) { ... }` would unroll a binary value into object[].
        $have = $null
        if ($key) { $have = $key.GetValue($name, $null, 'DoNotExpandEnvironmentNames') }
        if ($have -is [int]) { $have = [BitConverter]::ToUInt32([BitConverter]::GetBytes($have), 0) }   # dwords read back signed
        $same = if ($null -eq $want) { $null -eq $have }
                elseif ($want -is [byte[]]) { $have -is [byte[]] -and (($have | ForEach-Object { $_.ToString('x2') }) -join '') -eq (($want | ForEach-Object { $_.ToString('x2') }) -join '') }
                else { $null -ne $have -and "$have" -ceq "$want" }
        if (-not $same) {
            $setting = ($keyName -replace '^HKEY_CURRENT_USER\\', 'HKCU\' -replace '^HKEY_LOCAL_MACHINE\\', 'HKLM\') + '\' + $(if ($name) { $name } else { '(default)' })
            [pscustomobject]@{ Setting = $setting; Now = (& $show $have); Repo = (& $show $want) }
        }
    }
}

# Imports a .reg file only if a value in it differs from the registry, printing
# each difference with the value it replaces, so a setting that something else
# changed, or that you changed by hand and meant to keep, shows up instead of
# being silently put back. Checks again afterwards, since Windows refuses scripted
# writes to a few values. $Content is the file's text, with any placeholders
# already filled in; $Name is how messages refer to the file.
function Sync-RegFile($Name, $Content) {
    $differences = @(Get-RegDifferences $Content)
    if (-not $differences) { Write-Host "  $Name is already set"; return }

    Write-Host "  ${Name}: $($differences.Count) value(s) differ from the repo, so it was imported:" -ForegroundColor Yellow
    foreach ($d in $differences) { Write-Host "    $($d.Setting): was $($d.Now), repo has $($d.Repo)" -ForegroundColor Yellow }
    $expanded = Join-Path ([IO.Path]::GetTempPath()) "dotfiles-$PID-$(Split-Path $Name -Leaf)"
    [IO.File]::WriteAllText($expanded, $Content, [Text.Encoding]::Unicode)   # UTF-16, the native .reg encoding
    # reg.exe reports success on stderr, which 5.1 turns into an error under 'Stop'.
    & { $ErrorActionPreference = 'Continue'; reg import $expanded 2>&1 | Out-Null }
    $exit = $LASTEXITCODE
    Remove-Item $expanded
    $stillDifferent = @(Get-RegDifferences $Content)
    if ($exit -ne 0 -or $stillDifferent) {
        Write-Warning "Importing $Name didn't set everything (exit code $exit). Still different: $(($stillDifferent | ForEach-Object Setting) -join '; ')"
    }
    Write-Host "    If you changed one of these on purpose, the repo's value has replaced it: set it again, and put the new value in registry\$Name."
}