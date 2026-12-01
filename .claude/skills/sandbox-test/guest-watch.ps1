<#
.SYNOPSIS
    Watches an install.ps1 run in a Windows Sandbox guest and prints a timestamped line
    whenever the set of installer processes changes.

.DESCRIPTION
    install.ps1 runs as a child powershell.exe of the visible console window ($WindowPid).
    This prints which installers are running (and CPU load) each time that set changes,
    and stops when the child ends or after $Minutes. Its output shows where the time
    went, and a long stretch with an installer at low CPU means it's waiting on something.
#>
param(
    [Parameter(Mandatory)][int]$WindowPid,
    [int]$Minutes = 25
)

$pattern = 'winget|msiexec|python|Git-|PowerShell-|VC_redist|uv|mise|node|npm|pwsh|setup|install'
$start = Get-Date
$last = $null
while ((Get-Date) -lt $start.AddMinutes($Minutes)) {
    $elapsed = '{0,6:N0}s' -f ((Get-Date) - $start).TotalSeconds
    $child = Get-CimInstance Win32_Process -Filter "ParentProcessId=$WindowPid" | Where-Object Name -eq 'powershell.exe'
    if (-not $child) { "$elapsed  install.ps1 has ended"; return }

    $names = (Get-CimInstance Win32_Process |
        Where-Object { $_.Name -match $pattern -and $_.ProcessId -ne $PID } |
        ForEach-Object Name | Sort-Object -Unique) -join ', '
    if ($names -ne $last) {
        $cpu = [math]::Round((Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average)
        "$elapsed  cpu {0,3}%  {1}" -f $cpu, $(if ($names) { $names } else { '(no installer running)' })
        $last = $names
    }
    Start-Sleep 10
}
"{0,6:N0}s  still running after $Minutes minutes; run this again to keep watching" -f ((Get-Date) - $start).TotalSeconds
