<#
.SYNOPSIS
    Applies the settings from the rarrarrarr/dotfiles repo that need admin.

.DESCRIPTION
    install.ps1 does everything that doesn't need admin, and at the end says
    whether this script still needs running. This one imports the repo's
    registry\admin\*.reg files, which Windows lets only administrators write:
      - developer-mode.reg         Developer Mode, so install.ps1 can make symlinks
      - long-paths.reg             paths longer than 260 characters
      - run-as-different-user.reg  "Run as different user" in Start, a policy
    The policy is under HKEY_CURRENT_USER, so elevate as your own account (the
    usual UAC prompt), not by signing in as a separate admin account.
    Safe to re-run: importing values that are already set changes nothing.
    Each file has an undo file in registry\undo\, which is never imported.

.EXAMPLE
    # From an elevated PowerShell, in the clone:
    powershell -ExecutionPolicy Bypass -File .\install-admin.ps1
#>
#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'

$adminRegDir = Join-Path $PSScriptRoot 'registry\admin'
Write-Host "`n==> Importing admin-only registry settings from $adminRegDir" -ForegroundColor Cyan
$files = Get-ChildItem $adminRegDir -Filter *.reg -File -ErrorAction SilentlyContinue
if (-not $files) { Write-Warning "No .reg files found in $adminRegDir" }
foreach ($file in $files) {
    # reg.exe reports success on stderr, which 5.1 turns into an error under 'Stop'.
    & { $ErrorActionPreference = 'Continue'; reg import $file.FullName 2>&1 | Out-Null }
    if ($LASTEXITCODE -ne 0) { Write-Warning "reg import of $($file.Name) failed (exit code $LASTEXITCODE)" }
    else { Write-Host "  Imported $($file.Name)" }
}
Write-Host "`n==> Done. These apply to programs started from now on; Start picks up the policy after you sign in again." -ForegroundColor Cyan
