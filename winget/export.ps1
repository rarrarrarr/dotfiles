#Requires -Version 7.5
<#
.SYNOPSIS
    Adds this PC's winget packages to winget\winget-packages.json, and with
    -RemoveUninstalled, removes the ones this PC doesn't have.

.DESCRIPTION
    `winget export -o winget\winget-packages.json` replaces the list with only this
    PC's packages, so running it on a second PC would drop everything only the first
    one has. This script exports to a temporary file instead, fixes the IDs winget is
    known to get wrong (see winget\corrections.txt), and appends each package the list
    doesn't have yet to the end of its source's list. The file is only written when
    something changed.

    Packages in the list that this PC doesn't have are listed at the end, and left in
    unless -RemoveUninstalled is given.

.EXAMPLE
    # On any PC: add what it has that the list doesn't
    pwsh -File winget\export.ps1

.EXAMPLE
    # On the PC whose packages the list should match: also drop what was uninstalled
    pwsh -File winget\export.ps1 -RemoveUninstalled
#>
param(
    # Also remove listed packages that this PC doesn't have. Only for the PC that has
    # everything the list should hold: on any other, this drops the packages only the
    # other PCs have. winget also misses some installed apps, so check the diff.
    [switch]$RemoveUninstalled,

    # The list to change. Only worth changing to try the script on a copy.
    [string]$ListFile = (Join-Path $PSScriptRoot 'winget-packages.json')
)
$ErrorActionPreference = 'Stop'

# Writes the list the way `winget export` does (tabs, " : ", no newline at the
# end), so this script's changes show up as small diffs.
function Format-PackageList($List) {
    $q = { param($s) ConvertTo-Json ([string]$s) }   # a quoted, escaped JSON string
    $sources = foreach ($source in $List.Sources) {
        $packages = foreach ($p in $source.Packages) {
            "`t`t`t`t{`n`t`t`t`t`t`"PackageIdentifier`" : $(& $q $p.PackageIdentifier)`n`t`t`t`t}"
        }
        $details = foreach ($name in $source.SourceDetails.PSObject.Properties.Name) {
            "`t`t`t`t`"$name`" : $(& $q $source.SourceDetails.$name)"
        }
        "`t`t{`n`t`t`t`"Packages`" : `n`t`t`t[`n" + ($packages -join ",`n") + "`n`t`t`t],`n" +
        "`t`t`t`"SourceDetails`" : `n`t`t`t{`n" + ($details -join ",`n") + "`n`t`t`t}`n`t`t}"
    }
    "{`n`t`"`$schema`" : $(& $q $List.'$schema'),`n`t`"CreationDate`" : $(& $q $List.CreationDate),`n" +
    "`t`"Sources`" : `n`t[`n" + ($sources -join ",`n") + "`n`t],`n" +
    "`t`"WinGetVersion`" : $(& $q $List.WinGetVersion)`n}"
}

$corrections = foreach ($line in Get-Content (Join-Path $PSScriptRoot 'corrections.txt') -ErrorAction SilentlyContinue) {
    $fields = -split ($line -replace '#.*')
    if ($fields.Count -eq 3) { [pscustomobject]@{ Id = $fields[0]; Version = $fields[1]; NewId = $fields[2] } }
    elseif ($fields) { Write-Warning "Skipping a line in corrections.txt that doesn't have 3 fields: $line" }
}

# winget prints a line for each installed package it can't find in any source;
# those can't go in the list anyway, so its output is dropped. Versions are only
# exported so corrections.txt can match on them; the list itself has none.
$tmp = Join-Path ([IO.Path]::GetTempPath()) "winget-export-$PID.json"
Write-Host 'Exporting this PC''s winget packages (takes a minute)'
winget export -o $tmp --include-versions --accept-source-agreements | Out-Null
if (-not (Test-Path $tmp)) { throw "winget export didn't write $tmp (exit code $LASTEXITCODE)" }
try { $exported = Get-Content $tmp -Raw | ConvertFrom-Json -DateKind String }
finally { Remove-Item $tmp }

# PowerShell hashtables ignore case, like winget's IDs.
$list = Get-Content $ListFile -Raw | ConvertFrom-Json -DateKind String   # dates stay as winget wrote them
$listed = @{}
foreach ($source in $list.Sources) { foreach ($p in $source.Packages) { $listed[$p.PackageIdentifier] = $true } }
$wasListed = @($listed.Keys)
$onThisPc = @{}
$added = @()

foreach ($source in $exported.Sources) {
    $target = $list.Sources | Where-Object { $_.SourceDetails.Name -eq $source.SourceDetails.Name } | Select-Object -First 1
    if (-not $target) {
        $target = [pscustomobject]@{ Packages = @(); SourceDetails = $source.SourceDetails }
        $list.Sources = @($list.Sources) + $target
    }
    foreach ($p in $source.Packages) {
        $id = $p.PackageIdentifier
        $fix = $corrections | Where-Object { $_.Id -eq $id -and $p.Version -like $_.Version } | Select-Object -First 1
        if ($fix) {
            Write-Host "  winget calls $($p.Version) $id; corrected to $($fix.NewId) (corrections.txt)"
            $id = $fix.NewId
        }
        $onThisPc[$id] = $true
        if (-not $listed[$id]) {
            $target.Packages = @($target.Packages) + [pscustomobject]@{ PackageIdentifier = $id }
            $listed[$id] = $true
            $added += $id
        }
    }
}

$notHere = @($wasListed | Where-Object { -not $onThisPc[$_] } | Sort-Object)
$removed = @()
if ($RemoveUninstalled -and $notHere) {
    $removed = $notHere
    foreach ($source in $list.Sources) {
        $source.Packages = @($source.Packages | Where-Object { $onThisPc[$_.PackageIdentifier] })
    }
    # A source left with no packages is dropped, as winget export would.
    $list.Sources = @($list.Sources | Where-Object { $_.Packages.Count })
}

if ($added -or $removed) {
    $list.CreationDate = $exported.CreationDate
    $list.WinGetVersion = $exported.WinGetVersion
    [IO.File]::WriteAllText($ListFile, (Format-PackageList $list))   # UTF-8 without BOM, LF
    Write-Host "Updated $ListFile`:"
    $added | ForEach-Object { Write-Host "  + $_" }
    $removed | ForEach-Object { Write-Host "  - $_" }
}
else {
    Write-Host "Every package on this PC is already in $ListFile; it wasn't changed."
}

if ($removed) {
    # install.ps1 -MinimalWinget only installs minimal.txt's packages if a JSON list has them.
    $minimal = Get-Content (Join-Path $PSScriptRoot 'minimal.txt') -ErrorAction SilentlyContinue |
        ForEach-Object { ($_ -replace '#.*').Trim() } | Where-Object { $_ }
    $stillNeeded = $removed | Where-Object { $_ -in $minimal }
    if ($stillNeeded) {
        Write-Warning "winget\minimal.txt still names $($stillNeeded -join ', '), which install.ps1 can't install now that it's out of the list. Remove it there too, or put it back."
    }
}
elseif ($notHere) {
    Write-Host "`n$($notHere.Count) listed package(s) aren't on this PC (left in the list; -RemoveUninstalled drops them):"
    $notHere | ForEach-Object { Write-Host "    $_" }
}
