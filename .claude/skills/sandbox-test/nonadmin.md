# Non-admin run (`nonadmin`)

Read this only when `/sandbox-test` is given `nonadmin`. It changes the steps in
SKILL.md as listed below; everything else there still applies.

On a real PC, install.ps1 runs in a normal, non-elevated window, in the README's order:
the person turns on Developer Mode by hand first (install.ps1's symlinks count on it),
then runs install.ps1, where installers that need admin show a UAC prompt, then runs
`install-admin.ps1` elevated when install.ps1 warns that it's needed. (It can't run
first: it loads `lib\registry.ps1` from the clone.) The sandbox differs in two ways:

- **Its user is always an elevated administrator.** `runas /trustlevel:0x20000` starts a
  process whose Administrators group is deny-only, so install.ps1's admin check is false
  and it takes the non-admin path. The integrity level stays High (a runas quirk), so
  this is close to a non-elevated window, not the same.
- **UAC is off (`EnableLUA=0`).** Nothing can show a UAC prompt, so an installer that would
  ask fails with access denied (exit code 2147942405, or 1603 for an MSI). It can't be
  turned on: that takes a restart, and sandbox-mcp's agent doesn't come back after one
  (tried 2026-12-01).

So the run goes: Developer Mode on, then run 1 without elevation, where each prompting
installer fails. Then, elevated, those packages get installed and `install-admin.ps1`
gets run, standing in for the person approving the prompts and following the warning.
Then run 2 without elevation, which should finish everything, and run 3, which should
change nothing.

Changes to the steps:

- **Step 3:** after `guest-prep.ps1`, turn on Developer Mode the way the Settings toggle
  does, in an elevated `sandbox_exec`:
  `New-Item -Force 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' | Out-Null; Set-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' AllowDevelopmentWithoutDevLicense 1 -Type DWord`
  (the value `registry/admin/developer-mode.reg` sets).
- **Step 4:** don't `sandbox_launch` the console. Open it with `sandbox_exec`:
  `runas /trustlevel:0x20000 "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoExit -Command Set-Location $HOME"`,
  then find its pid: the `powershell.exe` whose command line contains
  `-NoExit -Command Set-Location` (`Get-CimInstance Win32_Process`). Its title bar says
  "running as". The first line typed is
  `Start-Transcript C:\test\run.log; "admin: " + ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)`,
  and it must print `admin: False`: read it back with `sandbox_exec`
  `Select-String -Path C:\test\run.log -Pattern '^admin: '`, not with a screenshot. If
  it doesn't say False, stop: the run would test the elevated path.
- **Step 6:** in run 1, expect `WARNING: <id> didn't install` for each installer that
  would prompt (with `-MinimalWinget` on 2026-12-01: GitHub.cli, Microsoft.DotNet.SDK.10,
  Python.Python.3.14, and astral-sh.uv, dandavison.delta and jdx.mise through their
  Microsoft.VCRedist.2015+.x64 dependency). Expect the knock-on warnings from those (mise,
  uv, npm, the hook's Python), their `FAIL` checks, and the warning that
  `admin\long-paths.reg` and `admin\run-as-different-user.reg` need `install-admin.ps1`
  (`developer-mode.reg` should say "already set"). Report the packages as "prompts for
  UAC on a real PC", not as bugs. A package that installed per-user before but now
  fails is news, though, and so is any throw or non-zero exit. So is "Couldn't make a
  symlink": with Developer Mode on, the non-elevated pwsh should make every link.
- **Between steps 6 and 7, approve the prompts.** In one elevated `sandbox_exec`, install
  each ID from run 1's `didn't install` warnings, then run `install-admin.ps1` from the
  clone:

  ```powershell
  $ids = Select-String -Path C:\test\run.log -Pattern '^WARNING: (\S+) didn''t install' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Select-Object -Unique
  $winget = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
  foreach ($id in $ids) { & $winget install --id $id --exact --source winget --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Select-String 'Successfully installed|failed|error' | Select-Object -Last 1 | ForEach-Object { "${id}: $_" } }
  powershell -ExecutionPolicy Bypass -File "$HOME\src\dotfiles\install-admin.ps1" 2>&1 | Select-String '==>|WARNING|imported|already'
  ```

- **Step 7:** run 2 (`install-2`) in the same console, read with `guest-report.ps1 -LastRun`
  (checks included). It should install what run 1 skipped (Node through mise, the uv
  tools, the npm packages), report every registry file as already set, and pass every
  check. Then run 3 (`install-3`), read with `-LastRun -NoChecks`, which should change
  nothing. On 2026-12-01 these took about 150, 20 and 12 seconds.
  (That day's run turned on Developer Mode only between runs 1 and 2, so run 1 made
  copies and run 2 replaced them with links, without a warning, since they matched.
  That path, for someone who skipped the README's first step, works too.)
