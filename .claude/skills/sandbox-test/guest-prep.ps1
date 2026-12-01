<#
.SYNOPSIS
    Prepares a Windows Sandbox guest for an install.ps1 test, and prints facts about it.

.DESCRIPTION
    FOR WINDOWS SANDBOX ONLY. Never run this on a real machine: it turns off Smart App
    Control, which Windows can't turn back on without a reinstall. It refuses to run
    unless the user is WDAGUtilityAccount, the sandbox's own account.

    Why: with Smart App Control on, the sandbox (Windows 11 24H2, since KB5051987) waits
    about 2 minutes at the signature check of every Windows Installer package, so
    Python's installer alone takes about 20 minutes. See
    https://github.com/microsoft/Windows-Sandbox/issues/68. Real PCs don't do this, so
    install.ps1 must not change this setting.

    Run it as administrator in the guest (sandbox-mcp's sandbox_exec already does).
    Prints one "name: value" line per fact.
#>
$ErrorActionPreference = 'Stop'

if ($env:USERNAME -ne 'WDAGUtilityAccount') {
    throw "This is for Windows Sandbox only (user WDAGUtilityAccount), and this is $env:USERNAME. It turns off Smart App Control, which can't be turned back on."
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = ([Security.Principal.WindowsPrincipal]$identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { throw 'Run this as administrator: it writes HKLM.' }

# Smart App Control: VerifiedAndReputablePolicyState is 2 while it's on, 0 when off.
# CiTool -r reloads the code integrity policies, so it applies without a restart. It
# runs even when the value is already 0, in case an earlier run set it but didn't
# reload. --json stops it from waiting for a keypress, which would hang here.
$key = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy'
$name = 'VerifiedAndReputablePolicyState'
$before = (Get-ItemProperty $key -Name $name -ErrorAction SilentlyContinue).$name
if ($before -ne 0) { Set-ItemProperty $key -Name $name -Value 0 -Type DWord }
$refresh = & CiTool.exe -r --json
if ($LASTEXITCODE -ne 0) { Write-Warning "CiTool.exe -r failed (exit code $LASTEXITCODE): $refresh. MSI installs may still be slow." }
$after = (Get-ItemProperty $key -Name $name).$name

"smart-app-control: $(if ($null -eq $before) { '(not set)' } else { $before }) -> $after"
"user: $($identity.Name)"
"admin: $isAdmin"
"windows-build: $([Environment]::OSVersion.Version)"
"powershell: $($PSVersionTable.PSVersion)"
"winget: $([bool](Get-Command winget -ErrorAction SilentlyContinue))"
"git: $([bool](Get-Command git -ErrorAction SilentlyContinue))"
"x-drive: $(Test-Path 'X:\')"
"cpus: $((Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors)"
"memory-gb: $([math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1))"
