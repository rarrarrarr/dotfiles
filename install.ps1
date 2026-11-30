<#
.SYNOPSIS
    Sets up a fresh Windows machine from the rarrarrarr/dotfiles repo.

.DESCRIPTION
    Written for Windows PowerShell 5.1, since that's all a fresh machine has.
    Safe to re-run: each step checks before it changes anything.

    Steps:
      1. Check winget is available
      2. Install git and PowerShell 7 (needed before anything else)
      3. Clone the dotfiles repo (or pull if already cloned)
      4. Install any package from the repo's winget\*.json lists that isn't installed yet
      5. Add the folders listed in path\user.txt and path\machine.txt to the user and machine PATH
      6. Install the PowerShell 7 modules listed in pwsh\modules.txt
      7. Point uv at the repo's uv\uv.toml, and put uv's cache on the repo's drive so uv can hardlink
      8. Install the uv tools listed in uv\tools.txt and put uv's tool folder on PATH,
         and the global npm packages listed in npm\packages.txt
      9. Make ~/.gitconfig include the repo's git\gitconfig and use its git\gitattributes
     10. Make ~/.inputrc include the repo's readline\inputrc
     11. Make ~/.bashrc and ~/.bash_profile source the repo's bash\bashrc and bash\bash_profile
     12. Point PowerShell 7's $PROFILE at the repo's pwsh\profile.ps1
     13. Link ~\.claude\settings.json, ~\.claude\CLAUDE.md and ~\.claude\hooks to the repo's claude\ folder
     14. Make new Windows Terminal tabs start in the folder that holds the repo
     15. Import any of the repo's registry\*.reg files whose values differ, listing each value
         it replaces (File Explorer opens to that same folder, plus
         Explorer, taskbar, appearance, input, region and clipboard settings), and check
         whether install-admin.ps1 still needs running for registry\admin\*.reg
     16. Pin that folder to File Explorer's Quick access

.EXAMPLE
    # Fresh machine, nothing cloned yet:
    powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1 | iex"

.EXAMPLE
    # From an existing clone:
    powershell -ExecutionPolicy Bypass -File .\install.ps1
#>
param(
    # Where the repo lives. Defaults to X:\projects\... if an X: drive exists, else ~\src\dotfiles.
    [string]$DotfilesPath = $(if (Test-Path 'X:\') { 'X:\projects\github\rarrarrarr\dotfiles' } else { Join-Path $HOME 'src\dotfiles' })
)

$ErrorActionPreference = 'Stop'
$RepoUrl = 'https://github.com/rarrarrarr/dotfiles'

# If this script is running from inside a clone, use that clone (unless a path was given explicitly).
if ($PSScriptRoot -and (Test-Path (Join-Path $PSScriptRoot 'pwsh\profile.ps1')) -and -not $PSBoundParameters.ContainsKey('DotfilesPath')) {
    $DotfilesPath = $PSScriptRoot
}

function Write-Step($Message) { Write-Host "`n==> $Message" -ForegroundColor Cyan }

# winget installs update the registry PATH, not this session's PATH.
function Update-SessionPath {
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Install-WingetPackage($Id) {
    winget list --id $Id -e --accept-source-agreements *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  $Id is already installed"
        return
    }
    winget install --id $Id -e --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) { throw "winget failed to install $Id (exit code $LASTEXITCODE)" }
}

# ---------------------------------------------------------------------------
Write-Step 'Checking for winget'
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget wasn't found. Install or update 'App Installer' from the Microsoft Store, then re-run this script."
}
winget --version

# ---------------------------------------------------------------------------
Write-Step 'Installing git and PowerShell 7'
Install-WingetPackage 'Git.Git'
Install-WingetPackage 'Microsoft.PowerShell'
Update-SessionPath

foreach ($tool in 'git', 'pwsh') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "$tool was installed but isn't on PATH yet. Open a new terminal and re-run this script."
    }
}

# ---------------------------------------------------------------------------
Write-Step "Getting the dotfiles repo at $DotfilesPath"
if (Test-Path (Join-Path $DotfilesPath '.git')) {
    git -C $DotfilesPath pull --ff-only
    if ($LASTEXITCODE -ne 0) { Write-Warning "Couldn't fast-forward $DotfilesPath; continuing with what's there." }
}
else {
    New-Item -ItemType Directory -Force -Path (Split-Path $DotfilesPath) | Out-Null
    git clone $RepoUrl $DotfilesPath
    if ($LASTEXITCODE -ne 0) { throw "git clone of $RepoUrl failed." }
}

# ---------------------------------------------------------------------------
# Install only what's in the package lists but missing from this machine. One
# `winget export` of the installed packages plus a diff is far faster than
# `winget import`, which checks every listed package one at a time.
Write-Step 'Installing missing winget packages'
$installed = @{}   # hashtable keys are case-insensitive
$installedFile = Join-Path ([IO.Path]::GetTempPath()) "winget-installed-$PID.json"
winget export -o $installedFile --accept-source-agreements *> $null
if (Test-Path $installedFile) {
    foreach ($id in (Get-Content $installedFile -Raw | ConvertFrom-Json).Sources.Packages.PackageIdentifier) { $installed[$id] = $true }
    Remove-Item $installedFile
}
else {
    Write-Warning "Couldn't list installed packages; winget will check each listed package itself."
}

$packageFiles = Get-ChildItem (Join-Path $DotfilesPath 'winget') -Filter *.json -ErrorAction SilentlyContinue
if (-not $packageFiles) { Write-Warning "No package lists found in $DotfilesPath\winget\" }
$attempted = 0
foreach ($file in $packageFiles) {
    foreach ($source in (Get-Content $file.FullName -Raw | ConvertFrom-Json).Sources) {
        foreach ($package in $source.Packages) {
            $id = $package.PackageIdentifier
            if ($installed.ContainsKey($id)) { continue }
            $attempted++
            Write-Host "  Installing $id"
            winget install --id $id -e --source $source.SourceDetails.Name --accept-package-agreements --accept-source-agreements
            if ($LASTEXITCODE -ne 0) { Write-Warning "$id didn't install (exit code $LASTEXITCODE)" }
            $installed[$id] = $true   # don't retry it if it's in more than one list
        }
    }
}
if ($attempted -eq 0) { Write-Host '  Everything in the package lists is already installed' }
Update-SessionPath

# ---------------------------------------------------------------------------
# Some packages don't put themselves on PATH, so path\user.txt and path\machine.txt
# list folders to add. PATH is read and written in the registry directly, rather
# than with [Environment]::Get/SetEnvironmentVariable, so %VARIABLES% in it stay
# unexpanded and the value stays REG_EXPAND_SZ. Entries are only ever appended.
function Send-EnvironmentChange {
    # Tells Explorer (and so newly started programs) that the environment changed.
    if (-not ('Dotfiles.NativeMethods' -as [type])) {
        Add-Type -Namespace Dotfiles -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
    }
    $result = [UIntPtr]::Zero
    # HWND_BROADCAST, WM_SETTINGCHANGE, SMTO_ABORTIFHUNG
    [void][Dotfiles.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$result)
}

function Add-PathEntries($Scope, $ListFile) {
    if (-not (Test-Path $ListFile)) { Write-Warning "No PATH list at $ListFile"; return }
    # One folder per line; blank lines and # comments are ignored.
    $entries = @(Get-Content $ListFile |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ })
    if (-not $entries) { Write-Host "  Nothing listed in $ListFile"; return }

    if ($Scope -eq 'Machine') { $hive = [Microsoft.Win32.Registry]::LocalMachine; $subKey = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment' }
    else                      { $hive = [Microsoft.Win32.Registry]::CurrentUser;  $subKey = 'Environment' }

    $key = $hive.OpenSubKey($subKey)
    $current = [string]$key.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $key.Close()

    # Compare expanded, without a trailing \, ignoring case (hashtable keys are case-insensitive).
    $normalize = { param($p) [Environment]::ExpandEnvironmentVariables($p).TrimEnd('\') }
    $have = @{}
    foreach ($p in ($current -split ';')) { if ($p) { $have[(& $normalize $p)] = $true } }

    $missing = @()
    foreach ($entry in $entries) {
        $n = & $normalize $entry
        if ($have.ContainsKey($n)) { Write-Host "  $entry is already on the $($Scope.ToLower()) PATH"; continue }
        if (-not (Test-Path $n -PathType Container)) { Write-Warning "$entry doesn't exist, so it wasn't added to the $($Scope.ToLower()) PATH."; continue }
        $missing += $entry
        $have[$n] = $true   # in case it's listed twice
    }
    if (-not $missing) { return }

    if ($Scope -eq 'Machine') {
        $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        if (-not $isAdmin) {
            Write-Warning "These need adding to the machine PATH, which needs an elevated install.ps1: $($missing -join '; ')"
            return
        }
    }

    $new = (@($current.TrimEnd(';')) + $missing | Where-Object { $_ }) -join ';'
    $key = $hive.OpenSubKey($subKey, $true)
    $key.SetValue('Path', $new, [Microsoft.Win32.RegistryValueKind]::ExpandString)
    $key.Close()
    foreach ($entry in $missing) { Write-Host "  Added $entry to the $($Scope.ToLower()) PATH" }
    Send-EnvironmentChange
}

Write-Step 'Adding the repo''s path\*.txt folders to PATH'
Add-PathEntries 'User'    (Join-Path $DotfilesPath 'path\user.txt')
Add-PathEntries 'Machine' (Join-Path $DotfilesPath 'path\machine.txt')
Update-SessionPath

# ---------------------------------------------------------------------------
# Modules must be installed from PowerShell 7: modules installed from 5.1 land in a
# different folder (Documents\WindowsPowerShell\Modules) that pwsh 7 doesn't read.
$moduleList = Join-Path $DotfilesPath 'pwsh\modules.txt'
Write-Step "Installing PowerShell 7 modules from $moduleList"
if (-not (Test-Path $moduleList)) {
    Write-Warning "No module list at $moduleList"
}
else {
    # One module name per line; blank lines and # comments are ignored.
    $modules = Get-Content $moduleList |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ }
    foreach ($m in $modules) {
        pwsh -NoProfile -Command "if (Get-Module -ListAvailable '$m') { '  $m is already installed' } else { Install-PSResource '$m' -Scope CurrentUser -TrustRepository; '  installed $m' }"
        if ($LASTEXITCODE -ne 0) { Write-Warning "Installing module $m failed." }
    }
}

# ---------------------------------------------------------------------------
# uv's settings live in the repo's uv\uv.toml. uv has no include directive, so the
# user environment variable UV_CONFIG_FILE points uv at that file instead; uv reads
# it from every shell, in place of %APPDATA%\uv\uv.toml.
#
# The cache can't go in that shared file, because it depends on this machine's
# drives: uv hardlinks packages from its cache into each project's .venv, but
# hardlinks can't cross drives, and the default cache is under %LOCALAPPDATA%
# (usually C:). So when this clone, and the projects beside it, is on another
# drive, UV_CACHE_DIR puts the cache on that drive.
function Set-UserEnv($Name, $Value) {
    $current = [Environment]::GetEnvironmentVariable($Name, 'User')
    if ($current -eq $Value) { Write-Host "  $Name is already $Value" }
    elseif ($current) { Write-Warning "$Name is already set to $current, so it was left alone. Expected $Value." }
    else {
        [Environment]::SetEnvironmentVariable($Name, $Value, 'User')
        Set-Item "env:$Name" $Value   # for the uv tool installs below
        Write-Host "  Set $Name to $Value"
    }
}

Write-Step 'Pointing uv at the repo''s uv\uv.toml'
Set-UserEnv 'UV_CONFIG_FILE' (Join-Path $DotfilesPath 'uv\uv.toml')
$repoDrive = [IO.Path]::GetPathRoot($DotfilesPath)
if ($repoDrive -ne [IO.Path]::GetPathRoot($env:LOCALAPPDATA)) {
    Set-UserEnv 'UV_CACHE_DIR' (Join-Path $repoDrive '.cache\uv')
}
$appdataUvConfig = Join-Path $env:APPDATA 'uv\uv.toml'
if (Test-Path $appdataUvConfig) {
    Write-Warning "uv now ignores $appdataUvConfig. Move any settings you want from it into uv\uv.toml, then delete it."
}
# ---------------------------------------------------------------------------
# uv itself comes from the winget list (astral-sh.uv). `uv tool install` puts each
# tool's executables in uv's tool bin folder (~\.local\bin), and
# `uv tool update-shell` adds that folder to the user PATH so every shell finds them.
$toolList = Join-Path $DotfilesPath 'uv\tools.txt'
Write-Step "Installing uv tools from $toolList"
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Warning "uv isn't on PATH, so uv tools were skipped. Add astral-sh.uv to a winget list, or open a new terminal and re-run."
}
elseif (-not (Test-Path $toolList)) {
    Write-Warning "No uv tool list at $toolList"
}
else {
    # `uv tool list` prints "name vX.Y.Z" for each tool, then "- exe" lines for its executables.
    $installedTools = @{}
    foreach ($line in (uv tool list 2>$null)) {
        if ($line -match '^(\S+) v') { $installedTools[$Matches[1]] = $true }
    }
    # One package name per line; blank lines and # comments are ignored.
    $tools = Get-Content $toolList |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ }
    foreach ($t in $tools) {
        if ($installedTools.ContainsKey($t)) {
            Write-Host "  $t is already installed"
            continue
        }
        uv tool install $t
        if ($LASTEXITCODE -ne 0) { Write-Warning "uv tool install $t failed (exit code $LASTEXITCODE)" }
    }

    uv tool update-shell
    if ($LASTEXITCODE -ne 0) { Write-Warning "uv tool update-shell failed; add $(uv tool dir --bin) to PATH yourself." }
    Update-SessionPath
}

# ---------------------------------------------------------------------------
# Global npm packages go into the active Node version's folder, and nvm-windows
# gives each version its own, so this installs them for whichever version
# `nvm use` picked. Re-run after switching to a new one.
$npmList = Join-Path $DotfilesPath 'npm\packages.txt'
Write-Step "Installing global npm packages from $npmList"
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Write-Warning "npm isn't on PATH, so global npm packages were skipped. Install Node (nvm install lts, then nvm use lts), then re-run."
}
elseif (-not (Test-Path $npmList)) {
    Write-Warning "No npm package list at $npmList"
}
else {
    # npm writes warnings to stderr, which 5.1 turns into an error under 'Stop'.
    $globals = & { $ErrorActionPreference = 'Continue'; npm ls -g --depth=0 --json 2>$null | Out-String }
    $installedNpm = @{}
    try { foreach ($n in ($globals | ConvertFrom-Json).dependencies.PSObject.Properties.Name) { $installedNpm[$n] = $true } }
    catch { Write-Warning "Couldn't list global npm packages; npm will check each listed package itself." }
    # One package per line, optionally with a version; blank lines and # comments are ignored.
    $packages = Get-Content $npmList |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ }
    foreach ($p in $packages) {
        $name = $p -replace '(?<=.)@[^/]*$', ''   # pnpm@12 -> pnpm, @scope/pkg@1 -> @scope/pkg
        if ($installedNpm.ContainsKey($name)) { Write-Host "  $name is already installed"; continue }
        & { $ErrorActionPreference = 'Continue'; npm install -g $p 2>&1 | ForEach-Object { "  $_" } }
        if ($LASTEXITCODE -ne 0) { Write-Warning "npm install -g $p failed (exit code $LASTEXITCODE)" }
    }
}

# ---------------------------------------------------------------------------
# ~/.gitconfig keeps machine-specific values (user.email, credential helpers) and
# includes the shared settings from the repo. A symlink wouldn't survive
# `git config --global`, which replaces the file whenever it writes.
$repoGitConfig = (Join-Path $DotfilesPath 'git\gitconfig') -replace '\\', '/'
Write-Step "Making ~/.gitconfig include $repoGitConfig"
$includes = @(git config --global --get-all include.path)
if ($includes -contains $repoGitConfig) {
    Write-Host '  ~/.gitconfig already includes it'
}
else {
    git config --global --add include.path $repoGitConfig
    if ($LASTEXITCODE -ne 0) { throw 'Adding include.path to ~/.gitconfig failed.' }
    Write-Host '  Added include.path to ~/.gitconfig'
}

# core.attributesFile is a path to this clone, which differs per machine, so it
# goes in ~/.gitconfig rather than the shared git\gitconfig.
$repoGitAttributes = (Join-Path $DotfilesPath 'git\gitattributes') -replace '\\', '/'
if ((git config --global core.attributesFile) -eq $repoGitAttributes) {
    Write-Host '  ~/.gitconfig already uses it as core.attributesFile'
}
else {
    git config --global core.attributesFile $repoGitAttributes
    if ($LASTEXITCODE -ne 0) { throw 'Setting core.attributesFile in ~/.gitconfig failed.' }
    Write-Host "  Set core.attributesFile to $repoGitAttributes"
}
if (-not (git config --global user.email)) {
    Write-Warning "user.email isn't set. Run: git config --global user.email <your GitHub noreply address>"
}

# ---------------------------------------------------------------------------
# ~/.inputrc (read by Git Bash's readline) includes the shared settings from the
# repo with readline's $include directive, the same way ~/.gitconfig does.
# Existing lines are kept after the include, so they still apply and override it.
$repoInputrc  = (Join-Path $DotfilesPath 'readline\inputrc') -replace '\\', '/'
$homeInputrc  = Join-Path $HOME '.inputrc'
$includeLine  = "`$include $repoInputrc"
Write-Step "Making ~/.inputrc include $repoInputrc"
$existing = if (Test-Path $homeInputrc) { @(Get-Content $homeInputrc) } else { @() }
if ($existing | Where-Object { $_.Trim() -eq $includeLine }) {
    Write-Host '  ~/.inputrc already includes it'
}
else {
    if ($existing) {
        $backup = "$homeInputrc.bak-$(Get-Date -Format yyyyMMddHHmmss)"
        Copy-Item $homeInputrc $backup
        Write-Host "  Backed up existing ~/.inputrc to $backup"
    }
    # No BOM and LF endings: readline would treat a BOM as part of the first line.
    $content = (@($includeLine) + $existing) -join "`n"
    [IO.File]::WriteAllText($homeInputrc, "$content`n", (New-Object Text.UTF8Encoding $false))
    Write-Host "  Added `$include to ~/.inputrc"
}

# ---------------------------------------------------------------------------
# ~/.bashrc (read by every interactive Git Bash) and ~/.bash_profile (read by login
# shells, which Git Bash windows are) each source the matching file in the repo's
# bash\ folder on their first line. Bash has no include directive, so it's a `.`
# line. Existing lines are kept after it, so they still run and override it,
# except copies of what the repo file already does: a line in both that sources
# a file (Git for Windows' stub ~/.bash_profile has `. ~/.bashrc`, which would
# then run twice), and a block appended by `npm completion >> ~/.bashrc` (the
# repo's bashrc loads npm's completion itself).
function Add-BashSourceLine($HomeFile, $RepoFile) {
    $repoPath = $RepoFile -replace '\\', '/'
    $name = "~/$(Split-Path $HomeFile -Leaf)"
    $sourceLine = "test -f '$repoPath' && . '$repoPath'"
    Write-Step "Making $name source $repoPath"
    $repoSources = @(Get-Content $RepoFile | ForEach-Object Trim | Where-Object { $_ -match '(^|[\s;&|])(\.|source)\s' })
    $existing = if (Test-Path $HomeFile) { @(Get-Content $HomeFile) } else { @() }
    $kept = [Collections.Generic.List[string]]::new()
    $dropped = [Collections.Generic.List[string]]::new()
    $inNpmBlock = $false
    foreach ($line in $existing) {
        if ($line.Trim() -eq '###-begin-npm-completion-###') { $inNpmBlock = $true; $dropped.Add('the npm completion block'); continue }
        if ($inNpmBlock) { if ($line.Trim() -eq '###-end-npm-completion-###') { $inNpmBlock = $false }; continue }
        if ($repoSources -contains $line.Trim()) { $dropped.Add($line.Trim()); continue }
        $kept.Add($line)
    }
    $hasSource = $kept.Count -and $kept[0].Trim() -eq $sourceLine
    if ($hasSource -and -not $dropped.Count) { Write-Host "  $name already sources it"; return }

    if ($existing) {
        $backup = "$HomeFile.bak-$(Get-Date -Format yyyyMMddHHmmss)"
        Copy-Item $HomeFile $backup
        Write-Host "  Backed up existing $name to $backup"
    }
    $lines = @($sourceLine) + @($kept | Where-Object { $_.Trim() -ne $sourceLine })
    # No BOM and LF endings: bash would run a BOM as part of the first command, and a CR as part of every line.
    [IO.File]::WriteAllText($HomeFile, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
    if (-not $hasSource) { Write-Host "  Added the source line to $name" }
    foreach ($d in $dropped) { Write-Host "  Removed $d from $name ($(Split-Path $RepoFile -Leaf) in the repo does it now)" }
}

Add-BashSourceLine (Join-Path $HOME '.bashrc')       (Join-Path $DotfilesPath 'bash\bashrc')
Add-BashSourceLine (Join-Path $HOME '.bash_profile') (Join-Path $DotfilesPath 'bash\bash_profile')

# ---------------------------------------------------------------------------
# Ask pwsh 7 for its own $PROFILE path; 5.1's $PROFILE points somewhere else,
# and Documents may be redirected into OneDrive.
#
# When Documents is in OneDrive, $PROFILE syncs to every PC on that account, and
# each PC may have the repo somewhere different. So $PROFILE lists every known
# clone location and loads the first that exists. Locations already listed (by
# other PCs) are kept, and this PC's is added if it's missing, so every PC ends
# up writing the same file.
Write-Step 'Linking the PowerShell 7 profile'
$pwshProfile = (pwsh -NoProfile -Command '$PROFILE').Trim()
$repoProfile = Join-Path $DotfilesPath 'pwsh\profile.ps1'

# Entries are PowerShell string literals, written into $PROFILE as-is.
$candidates = [Collections.Generic.List[string]]@(
    "'X:\projects\github\rarrarrarr\dotfiles\pwsh\profile.ps1'"
    '"$HOME\src\dotfiles\pwsh\profile.ps1"'
)
$existingProfile = if (Test-Path $pwshProfile) { @(Get-Content $pwshProfile) } else { @() }
foreach ($line in $existingProfile) {
    if ($line -match '^    (''[^'']+''|"[^"]+")\s*$') { $literal = $Matches[1] }   # entry in our list
    elseif ($line -match "^\. '([^']+)'\s*$")       { $literal = "'$($Matches[1])'" }  # old one-line format
    else { continue }
    if ($candidates -notcontains $literal) { $candidates.Add($literal) }
}
$expand = { param($literal) $literal.Substring(1, $literal.Length - 2).Replace('$HOME', $HOME) }
if (-not ($candidates | Where-Object { (& $expand $_) -eq $repoProfile })) {
    $candidates.Add("'$repoProfile'")
}

$profileContent = @"
# Written by dotfiles\install.ps1; re-run it rather than editing this file.
# This file may sync between PCs through OneDrive, so it lists every place the
# dotfiles repo is cloned and loads the profile from the first one that exists.
foreach (`$dotfilesProfile in @(
$(($candidates | ForEach-Object { "    $_" }) -join "`n")
)) {
    if (Test-Path `$dotfilesProfile) { . `$dotfilesProfile; break }
}
Remove-Variable dotfilesProfile
"@

if (($existingProfile -join "`n").Trim() -eq ($profileContent -replace '\r', '').Trim()) {
    Write-Host "  $pwshProfile already loads the repo profile"
}
else {
    if ($existingProfile) {
        $backup = "$pwshProfile.bak-$(Get-Date -Format yyyyMMddHHmmss)"
        Copy-Item $pwshProfile $backup
        Write-Host "  Backed up existing profile to $backup"
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $pwshProfile) | Out-Null
    Set-Content -Path $pwshProfile -Value $profileContent -Encoding UTF8
    Write-Host "  $pwshProfile now loads the repo profile from the first of:"
    $candidates | ForEach-Object { Write-Host "    $_" }
}

# ---------------------------------------------------------------------------
# Claude Code's settings.json has no include mechanism (it merges user, project and
# managed files, but a file can't pull in another), so ~\.claude\settings.json is
# a symlink to the repo's file. Symlinks need Developer Mode or an elevated run;
# without either, the file is copied instead and the two drift until a re-run.
#
# ~\.claude\hooks is a junction (no admin needed) to the repo's claude\hooks, so
# the hook command in settings.json can always say $HOME/.claude/hooks/... wherever
# this clone is. That command runs in Git Bash, or PowerShell if Git Bash is
# missing; both expand "$HOME". It uses the per-user Python 3.14 from the winget
# list by full path, so a python.exe in the working folder can't run instead.
#
# If Claude Code ever saves settings by replacing the file (/config, /model), the
# link becomes a plain file again; the next run backs that file up, warns, and
# relinks, so compare the backup with claude\settings.json to keep any change.
$claudeDir     = Join-Path $HOME '.claude'
$repoClaude    = Join-Path $DotfilesPath 'claude'
$homeHooks     = Join-Path $claudeDir 'hooks'
$repoHooks     = Join-Path $repoClaude 'hooks'
$stamp         = Get-Date -Format yyyyMMddHHmmss
Write-Step "Linking ~\.claude\settings.json, CLAUDE.md and hooks to $repoClaude"
New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null

$item = Get-Item $homeHooks -Force -ErrorAction SilentlyContinue
if ($item -and $item.LinkType -eq 'Junction' -and @($item.Target) -contains $repoHooks) {
    Write-Host "  $homeHooks already points at the repo"
}
else {
    if ($item) {
        Rename-Item $homeHooks "hooks.bak-$stamp"
        Write-Host "  Moved the existing $homeHooks to hooks.bak-$stamp"
    }
    New-Item -ItemType Junction -Path $homeHooks -Target $repoHooks | Out-Null
    Write-Host "  $homeHooks now points at $repoHooks"
}

# ~\.claude\CLAUDE.md (instructions for every project) is linked the same way.
foreach ($fileName in 'settings.json', 'CLAUDE.md') {
    $homeFile = Join-Path $claudeDir $fileName
    $repoFile = Join-Path $repoClaude $fileName
    $item = Get-Item $homeFile -Force -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType -eq 'SymbolicLink' -and @($item.Target) -contains $repoFile) {
        Write-Host "  $homeFile already points at the repo"
        continue
    }
    if ($item) {
        $same = -not $item.LinkType -and (Get-Content $homeFile -Raw) -eq (Get-Content $repoFile -Raw)
        if ($same) { Remove-Item $homeFile }
        else {
            $backup = "$homeFile.bak-$stamp"
            Move-Item $homeFile $backup
            Write-Warning "$homeFile differed from the repo's, so it was moved to $backup. Copy any change you want to keep into $repoFile."
        }
    }
    # Windows PowerShell 5.1 can't make a symlink without admin even in Developer Mode; pwsh 7 can.
    # Its error output goes to stderr, which 5.1 turns into an error under 'Stop'.
    & {
        $ErrorActionPreference = 'Continue'
        pwsh -NoProfile -Command {
            param($link, $target)
            New-Item -ItemType SymbolicLink -Path $link -Target $target -ErrorAction Stop | Out-Null
        } -args $homeFile, $repoFile 2>&1 | Out-Null
    }
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  $homeFile now points at $repoFile"
    }
    else {
        Copy-Item $repoFile $homeFile
        Write-Warning "Couldn't make a symlink, so $repoFile was copied to $homeFile. Turn on Developer Mode (run install-admin.ps1 elevated, or Settings > System > For developers), then re-run to link it."
    }
}

$hookPython = Join-Path $HOME 'AppData\Local\Programs\Python\Python314\python.exe'
if (-not (Test-Path $hookPython)) {
    Write-Warning "The Claude Code hook needs $hookPython (Python.Python.3.14 in the winget list). Until it's there, the hook can't run and only the permission rules in settings.json apply."
}

# ---------------------------------------------------------------------------
# New Windows Terminal tabs (PowerShell, Git Bash, ...) start in the folder that
# holds this clone, e.g. X:\projects\github\rarrarrarr. This sets the default for
# all profiles; a profile with its own startingDirectory keeps it. "Open in
# Terminal" from Explorer and VS Code's terminal pass their own folder and aren't
# affected. Edited from pwsh 7, whose JSON cmdlets read comments and write tidier
# output than 5.1's.
$startDir = Split-Path $DotfilesPath
Write-Step "Making new Windows Terminal tabs start in $startDir"
$wtSettingsFiles = @(
    Get-ChildItem "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal*\LocalState\settings.json" -ErrorAction SilentlyContinue
    Get-Item "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json" -ErrorAction SilentlyContinue   # unpackaged installs
)
if (-not $wtSettingsFiles) {
    Write-Warning "Windows Terminal hasn't created its settings.json yet. Open Windows Terminal once, then re-run."
}
foreach ($file in $wtSettingsFiles) {
    pwsh -NoProfile -Command {
        param($path, $dir)
        $settings = Get-Content $path -Raw | ConvertFrom-Json
        if (-not $settings.profiles.defaults) {
            $settings.profiles | Add-Member -Force defaults ([pscustomobject]@{})
        }
        if ($settings.profiles.defaults.startingDirectory -eq $dir) {
            "  $path already starts in it"
        }
        else {
            $backup = "$path.bak-$(Get-Date -Format yyyyMMddHHmmss)"
            Copy-Item $path $backup
            $settings.profiles.defaults | Add-Member -Force startingDirectory $dir
            Set-Content $path ($settings | ConvertTo-Json -Depth 100) -Encoding utf8NoBOM
            "  Set profiles.defaults.startingDirectory in $path (backup: $backup)"
        }
        foreach ($p in $settings.profiles.list) {
            if ($p.startingDirectory -and $p.startingDirectory -ne $dir) {
                "  Note: profile '$($p.name)' has its own startingDirectory ($($p.startingDirectory)), so it won't use this"
            }
        }
    } -args $file.FullName, $startDir
    if ($LASTEXITCODE -ne 0) { Write-Warning "Updating $($file.FullName) failed." }
}

# ---------------------------------------------------------------------------
# Each registry\*.reg (not registry\undo\) is compared with the registry first, and
# imported only if a value in it differs. Each difference is printed with the value
# it replaces, so a setting that something else changed, or that you changed by
# hand and meant to keep, shows up instead of being silently put back: to keep
# yours, set it again and put the new value in the .reg file. After an import the
# file is checked again, since Windows refuses scripted writes to a few values.
#
# {{DotfilesParent}} in a file is replaced with the folder that holds this clone,
# since that differs per machine.
#
# Get-RegDifferences understands what the repo's files use: dword, string and hex
# (binary) values, a key's default value (@=) and deleted values (=-). A line it
# can't read counts as different, so it never wrongly says everything is set.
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

$regDir = Join-Path $DotfilesPath 'registry'
Write-Step "Checking the registry settings in $regDir"
$regFiles = Get-ChildItem $regDir -Filter *.reg -File -ErrorAction SilentlyContinue
if (-not $regFiles) { Write-Warning "No .reg files found in $regDir" }
# In a .reg string value a backslash is written \\ and a quote \".
$escapedParent = $startDir.Replace('\', '\\').Replace('"', '\"')
foreach ($file in $regFiles) {
    $content = (Get-Content $file.FullName -Raw).Replace('{{DotfilesParent}}', $escapedParent)
    $differences = @(Get-RegDifferences $content)
    if (-not $differences) { Write-Host "  $($file.Name) is already set"; continue }

    Write-Host "  $($file.Name): $($differences.Count) value(s) differ from the repo, so it was imported:" -ForegroundColor Yellow
    foreach ($d in $differences) { Write-Host "    $($d.Setting): was $($d.Now), repo has $($d.Repo)" -ForegroundColor Yellow }
    $expanded = Join-Path ([IO.Path]::GetTempPath()) "dotfiles-$PID-$($file.Name)"
    [IO.File]::WriteAllText($expanded, $content, [Text.Encoding]::Unicode)   # UTF-16, the native .reg encoding
    # reg.exe reports success on stderr, which 5.1 turns into an error under 'Stop'.
    & { $ErrorActionPreference = 'Continue'; reg import $expanded 2>&1 | Out-Null }
    $exit = $LASTEXITCODE
    Remove-Item $expanded
    $stillDifferent = @(Get-RegDifferences $content)
    if ($exit -ne 0 -or $stillDifferent) {
        Write-Warning "Importing $($file.Name) didn't set everything (exit code $exit). Still different: $(($stillDifferent | ForEach-Object Setting) -join '; ')"
    }
    Write-Host "    If you changed one of these on purpose, the repo's value has replaced it: set it again, and put the new value in registry\$($file.Name)."
}

# registry\admin\*.reg hold values that only administrators can write (under
# HKEY_LOCAL_MACHINE, and policies), so install-admin.ps1 imports them. Reading
# them needs no admin, so this only checks them, and says so if that script still
# needs running.
$adminRegDir = Join-Path $regDir 'admin'
foreach ($file in (Get-ChildItem $adminRegDir -Filter *.reg -File -ErrorAction SilentlyContinue)) {
    $differences = @(Get-RegDifferences (Get-Content $file.FullName -Raw))
    if (-not $differences) { Write-Host "  admin\$($file.Name) is already set"; continue }
    Write-Warning "admin\$($file.Name) isn't set yet, and needs admin to set. Run install-admin.ps1 from an elevated PowerShell."
    foreach ($d in $differences) { Write-Host "    $($d.Setting): is $($d.Now), repo has $($d.Repo)" -ForegroundColor Yellow }
}

# ---------------------------------------------------------------------------
# Pin the same folder to Explorer's Quick access/Home, so it's one click away even
# where the registry override above doesn't reach (new tabs, or if Windows breaks it).
Write-Step "Pinning $startDir to Explorer's Quick access"
$shell = New-Object -ComObject Shell.Application
$quickAccess = $shell.Namespace('shell:::{679f85cb-0220-4080-b29b-5540cc05aab6}')
$pinned = $quickAccess.Items() | Where-Object { $_.Path -eq $startDir -and $_.ExtendedProperty('System.Home.IsPinned') }
if ($pinned) {
    Write-Host '  Already pinned'
}
elseif (-not (Test-Path $startDir)) {
    Write-Warning "$startDir doesn't exist, so it wasn't pinned."
}
else {
    $shell.Namespace($startDir).Self.InvokeVerb('pintohome')
    Write-Host '  Pinned'
}

# ---------------------------------------------------------------------------
Write-Step 'Done'
