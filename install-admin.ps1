<#
.SYNOPSIS
    Applies the settings from the rarrarrarr/dotfiles repo that need admin.

.DESCRIPTION
    install.ps1 does everything that doesn't need admin, and at the end says
    whether this script still needs running. This one imports the repo's
    registry\admin\*.reg files, which Windows lets only administrators write:
      - developer-mode.reg         Developer Mode, so install.ps1 can make symlinks
      - long-paths.reg             paths longer than 260 characters
      - openal-version.reg         a version for OpenAL, so winget stops offering it
      - run-as-different-user.reg  "Run as different user" in Start, a policy
    The policy is under HKEY_CURRENT_USER, so elevate as your own account (the
    usual UAC prompt), not by signing in as a separate admin account.
    Safe to re-run: a file is imported only if one of its values differs.
    Each file has an undo file in registry\undo\, which is never imported.

.EXAMPLE
    # From an elevated PowerShell, in the clone:
    powershell -ExecutionPolicy Bypass -File .\install-admin.ps1
#>
#Requires -RunAsAdministrator
$ErrorActionPreference = 'Stop'

# Each file is imported only if a value in it differs, and each difference is
# printed with the value it replaces (see Sync-RegFile in lib\registry.ps1).
. (Join-Path $PSScriptRoot 'lib\registry.ps1')
$adminRegDir = Join-Path $PSScriptRoot 'registry\admin'
Write-Host "`n==> Checking the admin-only registry settings in $adminRegDir" -ForegroundColor Cyan
$files = Get-ChildItem $adminRegDir -Filter *.reg -File -ErrorAction SilentlyContinue
if (-not $files) { Write-Warning "No .reg files found in $adminRegDir" }
foreach ($file in $files) { Sync-RegFile "admin\$($file.Name)" (Get-Content $file.FullName -Raw) }
Write-Host "`n==> Done. These apply to programs started from now on; Start picks up the policy after you sign in again." -ForegroundColor Cyan
