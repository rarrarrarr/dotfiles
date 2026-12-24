<#
.SYNOPSIS
    Sets up a fresh Windows machine from the rarrarrarr/dotfiles repo.

.DESCRIPTION
    Written for Windows PowerShell 5.1, since that's all a fresh machine has.
    Safe to re-run: each step checks before it changes anything.

    Steps:
      1. Check winget is available, and install it for this user if it isn't
      2. Install git and PowerShell 7 (needed before anything else)
      3. Clone the dotfiles repo (or pull if already cloned)
      4. Make ~/.gitconfig include the repo's git\gitconfig and use its git\gitattributes
      5. Install any package from the repo's winget\*.json lists that isn't installed yet
         (with -MinimalWinget, only those also in winget\minimal.txt), plus any -WingetIds
      6. Link mise's global config to the repo's mise\config.toml, and install the Node it names
      7. Add the folders listed in path\user.txt and path\machine.txt to the user and machine PATH
         (mise's shims folder among them)
      8. Install the PowerShell 7 modules listed in pwsh\modules.txt
      9. Set up uv: point it at the repo's uv\uv.toml, put its cache on the repo's drive so
         it can hardlink, install the tools listed in uv\tools.txt, and put its tool folder on PATH
     10. Point JAVA_HOME and ANDROID_HOME at Android Studio's JDK and SDK, if it's installed
     11. Install the .NET global tools listed in dotnet\tools.txt
     12. Install the global npm packages listed in npm\packages.txt into mise's default Node
     13. Install Scoop, and the apps listed in scoop\apps.txt
     14. Make ~/.inputrc include the repo's readline\inputrc
     15. Make ~/.bashrc and ~/.bash_profile source the repo's bash\bashrc and bash\bash_profile
     16. Point PowerShell 7's $PROFILE at the repo's pwsh\profile.ps1
     17. Link ~\.claude\settings.json, ~\.claude\CLAUDE.md and ~\.claude\hooks to the repo's claude\ folder
     18. Link Windows Terminal's settings.json to the repo's terminal\settings.json, and set
         DOTFILES_PARENT, the folder its new tabs start in (the one that holds the repo)
     19. Import any of the repo's registry\*.reg files whose values differ, listing each value
         it replaces (File Explorer opens to that same folder, plus
         Explorer, taskbar, appearance, input, region and clipboard settings), and check
         whether install-admin.ps1 still needs running for registry\admin\*.reg
     20. Pin that folder to File Explorer's Quick access

.EXAMPLE
    # Fresh machine, nothing cloned yet:
    powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1 | iex"

.EXAMPLE
    # From an existing clone:
    powershell -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    # Fresh machine, only the winget packages the script itself needs (see winget\minimal.txt):
    powershell -ExecutionPolicy Bypass -c "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1))) -MinimalWinget"

.EXAMPLE
    # The same, plus what a project needs (several IDs: separate them with commas):
    .\install.ps1 -MinimalWinget -WingetIds Microsoft.DotNet.SDK.10
#>
param(
    # Where the repo lives. Defaults to X:\projects\... if an X: drive exists, else ~\src\dotfiles.
    [string]$DotfilesPath = $(if (Test-Path 'X:\') { 'X:\projects\github\rarrarrarr\dotfiles' } else { Join-Path $HOME 'src\dotfiles' }),

    # In step 5, install only the packages listed in winget\minimal.txt (the ones later
    # steps need), not everything in the winget\*.json lists. Every other step runs as usual.
    [switch]$MinimalWinget,

    # More winget package IDs to install in step 5, e.g. what a project needs that the
    # lists don't have yet, or (with -MinimalWinget) that minimal.txt leaves out. An ID
    # that's in a JSON list comes from that list's source; any other, from winget's.
    [string[]]$WingetIds = @()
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

# Runs mise, indenting its output. mise writes UTF-8 (dashes, arrows, progress bars),
# but 5.1 reads a program's output in the console's code page (often 437), which
# garbles those, so the console reads UTF-8 while mise runs. It writes progress to
# stderr, which 5.1 turns into an error under 'Stop', hence 'Continue'.
function Invoke-Mise {
    $ErrorActionPreference = 'Continue'
    $previous = [Console]::OutputEncoding
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    try { mise @args 2>&1 | ForEach-Object { "  $_" } }
    finally { [Console]::OutputEncoding = $previous }
}

function Install-WingetPackage($Id) {
    # --source winget: without it, winget also searches the msstore source, and when
    # that errors (as on a fresh machine) it calls the ID ambiguous and installs nothing.
    winget list --id $Id -e --source winget --accept-source-agreements *> $null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  $Id is already installed"
        return
    }
    winget install --id $Id -e --source winget --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) { throw "winget failed to install $Id (exit code $LASTEXITCODE)" }
}

# Makes $HomeFile a symlink to $RepoFile, for tools whose config can't include
# another file. A plain file already there is copied to a .bak- file with a warning
# (unless it matches the repo's), since it may hold a change to copy into the repo:
# a tool that saves by replacing the file turns the link back into a plain file.
# Symlinks need Developer Mode or an elevated run; without either, the file is
# copied instead and the two drift until a re-run.
function Set-RepoLink($HomeFile, $RepoFile) {
    $item = Get-Item $HomeFile -Force -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType -eq 'SymbolicLink' -and @($item.Target) -contains $RepoFile) {
        Write-Host "  $HomeFile already points at the repo"
        return
    }
    if ($item) {
        $same = -not $item.LinkType -and (Get-Content $HomeFile -Raw) -eq (Get-Content $RepoFile -Raw)
        if (-not $same) {
            $backup = "$HomeFile.bak-$(Get-Date -Format yyyyMMddHHmmss)"
            Copy-Item $HomeFile $backup
            Write-Warning "$HomeFile differed from the repo's, so it was copied to $backup before being replaced. Copy any change you want to keep into $RepoFile."
        }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path $HomeFile) | Out-Null
    # Windows PowerShell 5.1 can't make a symlink without admin even in Developer Mode; pwsh 7 can.
    # Its error output goes to stderr, which 5.1 turns into an error under 'Stop'.
    # The link is made under a temporary name, then renamed over $HomeFile in one step,
    # so the file is never missing: a running Windows Terminal writes a new default
    # settings.json the moment its own disappears, which would block the link.
    $linkError = & {
        $ErrorActionPreference = 'Continue'
        pwsh -NoProfile -Command {
            param($link, $target)
            $tmp = "$link.tmp-link"
            Remove-Item $tmp -Force -ErrorAction SilentlyContinue
            New-Item -ItemType SymbolicLink -Path $tmp -Target $target -ErrorAction Stop | Out-Null
            try { [IO.File]::Move($tmp, $link, $true) }
            catch { Remove-Item $tmp -Force; throw }
        } -args $HomeFile, $RepoFile 2>&1 | ForEach-Object { "$_" }
    }
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  $HomeFile now points at $RepoFile"
    }
    else {
        Remove-Item $HomeFile -Force -ErrorAction SilentlyContinue   # an old link would be written through
        Copy-Item $RepoFile $HomeFile -Force
        Write-Warning "Couldn't make a symlink ($(@($linkError)[0])), so $RepoFile was copied to $HomeFile. If Developer Mode is off, turn it on (run install-admin.ps1 elevated, or Settings > System > For developers), then re-run to link it."
    }
}

# ---------------------------------------------------------------------------
# A fresh Windows can lack winget until the Store updates App Installer. Microsoft's
# Microsoft.WinGet.Client module can install it for this user, without admin.
Write-Step 'Checking for winget'
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Host "  winget isn't installed; installing it with the Microsoft.WinGet.Client module (about a minute)"
    # 5.1 may default to TLS 1.0, which the PowerShell Gallery refuses.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # Its app package installs leave a progress banner at the top of the console for the
    # rest of the run, which also writes over later output, so progress is hidden here.
    $previousProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    # Install-Module writes %APPDATA%\NuGet\nuget.config with no package sources when
    # there's none. While that file exists, the .NET SDK never writes its default one
    # (with nuget.org), so every `dotnet restore` fails. Remove it if this made it.
    $nugetConfig = Join-Path $env:APPDATA 'NuGet\nuget.config'
    $hadNugetConfig = Test-Path $nugetConfig
    try {
        Install-PackageProvider NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force | Out-Null
        Install-Module Microsoft.WinGet.Client -Scope CurrentUser -Repository PSGallery -Force
        # This downloads winget from GitHub, which sometimes answers with a server error
        # (500) for a few minutes, so it's tried 3 times before giving up.
        for ($attempt = 1; ; $attempt++) {
            try { Repair-WinGetPackageManager -Latest -Force -ErrorAction Stop; break }
            catch {
                if ($attempt -ge 3) {
                    throw "Installing winget failed: $($_.Exception.Message) This is often GitHub, where winget comes from, being briefly unavailable. Wait a few minutes and re-run this script; re-running is safe."
                }
                Write-Warning "Installing winget failed ($($_.Exception.Message)); trying again in 30 seconds."
                Start-Sleep -Seconds 30
            }
        }
    }
    finally {
        $ProgressPreference = $previousProgress
        if (-not $hadNugetConfig -and (Test-Path $nugetConfig) -and
            -not ([xml](Get-Content $nugetConfig -Raw)).configuration.packageSources.add) {
            Remove-Item $nugetConfig
        }
    }
    Update-SessionPath
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget still isn't available. Install or update 'App Installer' from the Microsoft Store, then re-run this script."
    }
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
# ~/.gitconfig keeps machine-specific values (user.email, credential helpers) and
# includes the shared settings from the repo. A symlink wouldn't survive
# `git config --global`, which replaces the file whenever it writes. This runs as
# soon as the clone exists, since that's all it needs.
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

# With -MinimalWinget, only the IDs in winget\minimal.txt are installed. They're still
# looked up in the JSON lists, which say what source each comes from.
$minimal = $null
if ($MinimalWinget) {
    $minimalList = Join-Path $DotfilesPath 'winget\minimal.txt'
    Write-Host "  -MinimalWinget: only the packages in $minimalList"
    $minimal = @{}
    # One package ID per line; blank lines and # comments are ignored.
    Get-Content $minimalList |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ } |
        ForEach-Object { $minimal[$_] = $false }   # becomes $true once found in a JSON list
}
# `powershell -File install.ps1 -WingetIds a,b` passes "a,b" as one string, so split it here.
$WingetIds = @($WingetIds | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$extra = @{}
foreach ($id in $WingetIds) { $extra[$id] = $false }   # becomes $true once found in a JSON list
if ($extra.Count) { Write-Host "  -WingetIds: also $($WingetIds -join ', ')" }

$packageFiles = Get-ChildItem (Join-Path $DotfilesPath 'winget') -Filter *.json -ErrorAction SilentlyContinue
if (-not $packageFiles) { Write-Warning "No package lists found in $DotfilesPath\winget\" }
$attempted = 0
foreach ($file in $packageFiles) {
    foreach ($source in (Get-Content $file.FullName -Raw | ConvertFrom-Json).Sources) {
        foreach ($package in $source.Packages) {
            $id = $package.PackageIdentifier
            if ($extra.ContainsKey($id)) { $extra[$id] = $true }
            if ($minimal) {
                if (-not ($minimal.ContainsKey($id) -or $extra.ContainsKey($id))) { continue }
                if ($minimal.ContainsKey($id)) { $minimal[$id] = $true }
            }
            if ($installed.ContainsKey($id)) { continue }
            $attempted++
            Write-Host "  Installing $id"
            winget install --id $id -e --source $source.SourceDetails.Name --accept-package-agreements --accept-source-agreements
            if ($LASTEXITCODE -ne 0) { Write-Warning "$id didn't install (exit code $LASTEXITCODE)" }
            $installed[$id] = $true   # don't retry it if it's in more than one list
        }
    }
}
if ($minimal) {
    foreach ($id in $minimal.Keys) {
        if (-not $minimal[$id]) { Write-Warning "$id is in winget\minimal.txt but in no winget\*.json list, so it wasn't installed. Add it to a JSON list." }
    }
}
# -WingetIds that no JSON list has come from winget's own source.
foreach ($id in $WingetIds) {
    if ($extra[$id] -or $installed.ContainsKey($id)) { continue }
    $attempted++
    Write-Host "  Installing $id (from -WingetIds; it's in no winget\*.json list)"
    winget install --id $id -e --source winget --accept-package-agreements --accept-source-agreements
    if ($LASTEXITCODE -ne 0) { Write-Warning "$id didn't install (exit code $LASTEXITCODE)" }
    $installed[$id] = $true
}
if ($attempted -eq 0) { Write-Host '  Everything in the package lists is already installed' }
Update-SessionPath

# ---------------------------------------------------------------------------
# mise (jdx.mise in the winget list) picks the Node version: the one in the
# nearest .nvmrc, else the global default in the repo's mise\config.toml. Its
# global config ~\.config\mise\config.toml is a symlink to that file. mise
# writes through the link (`mise use -g`, `mise settings set` edit the repo file
# in place, which was checked with mise 2026.11), so commit those changes here.
#
# `mise install` installs the versions the config names, without editing it
# (`mise use -g` would). It runs from $HOME so a project's own versions don't
# count. It also creates mise's shims folder, which path\user.txt puts on PATH
# in the next step; the npm step below needs that.
$repoMiseConfig = Join-Path $DotfilesPath 'mise\config.toml'
Write-Step "Linking mise's global config to $repoMiseConfig"
Set-RepoLink (Join-Path $HOME '.config\mise\config.toml') $repoMiseConfig
if (-not (Get-Command mise -ErrorAction SilentlyContinue)) {
    Write-Warning "mise isn't on PATH, so Node wasn't installed. Check jdx.mise installed from the winget list, or open a new terminal and re-run."
}
else {
    Push-Location $HOME
    Invoke-Mise install
    if ($LASTEXITCODE -ne 0) { Write-Warning "mise install failed (exit code $LASTEXITCODE)" }
    Pop-Location
}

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
    # -Repository PSGallery: PowerShell 7.7 also registers Microsoft's artifact registry
    # and searches it first, which prints a "Not Found" error for every Gallery module.
    # -ErrorAction Stop makes a real failure end pwsh with a non-zero exit code.
    foreach ($m in $modules) {
        pwsh -NoProfile -Command "if (Get-Module -ListAvailable '$m') { '  $m is already installed' } else { Install-PSResource '$m' -Repository PSGallery -Scope CurrentUser -TrustRepository -ErrorAction Stop; '  installed $m' }"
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
        Set-Item "env:$Name" $Value   # for the steps below, such as the uv tool installs
        Write-Host "  Set $Name to $Value"
    }
}

$toolList = Join-Path $DotfilesPath 'uv\tools.txt'
Write-Step "Setting up uv: its config (uv\uv.toml), cache, and the tools in $toolList"
Set-UserEnv 'UV_CONFIG_FILE' (Join-Path $DotfilesPath 'uv\uv.toml')
$repoDrive = [IO.Path]::GetPathRoot($DotfilesPath)
if ($repoDrive -ne [IO.Path]::GetPathRoot($env:LOCALAPPDATA)) {
    Set-UserEnv 'UV_CACHE_DIR' (Join-Path $repoDrive '.cache\uv')
}
$appdataUvConfig = Join-Path $env:APPDATA 'uv\uv.toml'
if (Test-Path $appdataUvConfig) {
    Write-Warning "uv now ignores $appdataUvConfig. Move any settings you want from it into uv\uv.toml, then delete it."
}

# uv itself comes from the winget list (astral-sh.uv). `uv tool install` puts each
# tool's executables in uv's tool bin folder (~\.local\bin), and
# `uv tool update-shell` adds that folder to the user PATH so every shell finds them.
# That runs first, and this session's PATH is reloaded, because `uv tool install`
# warns that the folder isn't on PATH otherwise.
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    Write-Warning "uv isn't on PATH, so uv tools were skipped. Add astral-sh.uv to a winget list, or open a new terminal and re-run."
}
elseif (-not (Test-Path $toolList)) {
    Write-Warning "No uv tool list at $toolList"
}
else {
    uv tool update-shell
    if ($LASTEXITCODE -ne 0) { Write-Warning "uv tool update-shell failed; add $(uv tool dir --bin) to PATH yourself." }
    Update-SessionPath

    # `uv tool list` prints "name vX.Y.Z" for each tool, then "- exe" lines for its executables.
    # With no tools yet it prints "No tools installed" to stderr, which 5.1 turns into an
    # error under 'Stop', hence 'Continue'.
    $installedTools = @{}
    foreach ($line in (& { $ErrorActionPreference = 'Continue'; uv tool list 2>$null })) {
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
}

# ---------------------------------------------------------------------------
# Android Studio (Google.AndroidStudio in the winget list) ships a JDK in its jbr
# folder, and downloads the Android SDK to %LOCALAPPDATA%\Android\Sdk the first time
# it's opened. Studio finds both without environment variables, but Gradle run from
# a terminal (`.\gradlew assembleDebug`) doesn't: it needs JAVA_HOME (or java on
# PATH) to run at all, and ANDROID_HOME to find the SDK in a project Studio never
# opened, which has no local.properties. JAVA_HOME points at Studio's JDK, so
# terminal builds use the same Java as Studio's, updated along with it.
# adb is on PATH from path\user.txt.
$studioJdk = Join-Path $env:ProgramFiles 'Android\Android Studio\jbr'
$androidSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
Write-Step 'Pointing JAVA_HOME and ANDROID_HOME at Android Studio''s JDK and SDK'
if (-not (Test-Path $studioJdk)) {
    Write-Host "  Android Studio isn't installed (no $studioJdk), so this was skipped"
}
else {
    Set-UserEnv 'JAVA_HOME' $studioJdk
    if (Test-Path $androidSdk) { Set-UserEnv 'ANDROID_HOME' $androidSdk }
    else { Write-Warning "No Android SDK at $androidSdk yet, so ANDROID_HOME wasn't set. Open Android Studio once to download it, then re-run." }
}

# ---------------------------------------------------------------------------
# The .NET SDK comes from the winget list (Microsoft.DotNet.SDK.10). Global tools go
# in ~\.dotnet\tools, which the SDK adds to the user PATH itself the first time
# `dotnet` runs, so this only checks that it did.
$dotnetToolList = Join-Path $DotfilesPath 'dotnet\tools.txt'
Write-Step "Installing .NET global tools from $dotnetToolList"
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Write-Warning "dotnet isn't on PATH, so .NET tools were skipped. Add Microsoft.DotNet.SDK.10 to a winget list, or open a new terminal and re-run."
}
elseif (-not (Test-Path $dotnetToolList)) {
    Write-Warning "No .NET tool list at $dotnetToolList"
}
else {
    # `dotnet tool list -g` prints two header lines, then "id version commands" per tool.
    # The first `dotnet` run also prints a welcome banner to stdout; it doesn't match.
    $installedDotnetTools = @{}
    foreach ($line in (& { $ErrorActionPreference = 'Continue'; dotnet tool list -g 2>$null })) {
        if ($line -match '^(\S+)\s+\d') { $installedDotnetTools[$Matches[1]] = $true }
    }
    # One package ID per line; blank lines and # comments are ignored.
    $dotnetTools = Get-Content $dotnetToolList |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ }
    foreach ($t in $dotnetTools) {
        if ($installedDotnetTools.ContainsKey($t)) {   # case-insensitive, like NuGet IDs
            Write-Host "  $t is already installed"
            continue
        }
        & { $ErrorActionPreference = 'Continue'; dotnet tool install -g $t 2>&1 | ForEach-Object { "  $_" } }
        if ($LASTEXITCODE -ne 0) { Write-Warning "dotnet tool install -g $t failed (exit code $LASTEXITCODE)" }
    }
    $dotnetToolDir = Join-Path $HOME '.dotnet\tools'
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User') -split ';' |
        ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).TrimEnd('\') }
    if ($userPath -notcontains $dotnetToolDir) {
        Write-Warning "$dotnetToolDir isn't on the user PATH, so .NET tools won't be found. Add it to path\user.txt and re-run."
    }
}

# ---------------------------------------------------------------------------
# Global npm packages go into the Node version's own folder, and each version
# mise installs has its own, so this installs them for the global default in
# mise\config.toml (it runs from $HOME, where no .nvmrc applies). Re-run after
# changing that version. A project on another version (from its .nvmrc) doesn't
# get them; use npx or that project's own dependencies there.
#
# `mise reshim` then adds shims for the commands they bring (pnpm.exe...), since
# mise doesn't notice `npm install -g` on its own.
$npmList = Join-Path $DotfilesPath 'npm\packages.txt'
$miseShims = Join-Path $env:LOCALAPPDATA 'mise\shims'
Write-Step "Installing global npm packages from $npmList"
$node = Get-Command node -ErrorAction SilentlyContinue
if ($node -and (Split-Path $node.Source) -ne $miseShims) {
    Write-Warning "node runs $($node.Source), not mise's shim, so .nvmrc files are ignored. Remove that folder from PATH (an nvm-windows leftover is C:\Program Files\nodejs; uninstall nvm-windows first), then re-run."
}
Push-Location $HOME
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    Write-Warning "npm isn't on PATH, so global npm packages were skipped. Check the mise step above installed Node, then open a new terminal and re-run."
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
    if (Get-Command mise -ErrorAction SilentlyContinue) {
        Invoke-Mise reshim
        if ($LASTEXITCODE -ne 0) { Write-Warning "mise reshim failed (exit code $LASTEXITCODE), so new npm commands may not be on PATH." }
    }
}
Pop-Location

# ---------------------------------------------------------------------------
# Scoop installs apps under ~\scoop without admin, and puts its shims folder on the
# user PATH itself. Its installer runs in its own pwsh, since it can end the script
# that calls it. The installer refuses an elevated run unless it gets -RunAsAdmin,
# which does nothing else, so it's always passed.
#
# scoop.cmd rather than scoop: that would run scoop.ps1 inside this script, under
# its 'Stop' setting. `scoop install` can exit with 0 after a failure (an unknown
# app, for one), so what's installed is checked again afterwards.
function Get-ScoopApps {
    $apps = @{}
    $export = & { $ErrorActionPreference = 'Continue'; scoop.cmd export 2>$null | Out-String }
    try {
        foreach ($app in ($export | ConvertFrom-Json).apps) {
            if ($app.Name -and $app.Info -notmatch 'Install failed') { $apps[$app.Name] = $true }
        }
    }
    catch { Write-Warning "Couldn't list the installed Scoop apps." }
    $apps
}

$scoopList = Join-Path $DotfilesPath 'scoop\apps.txt'
Write-Step "Installing Scoop and the apps in $scoopList"
if (Get-Command scoop.cmd -ErrorAction SilentlyContinue) {
    Write-Host '  Scoop is already installed'
}
else {
    pwsh -NoProfile -ExecutionPolicy Bypass -Command '& ([scriptblock]::Create((Invoke-RestMethod https://get.scoop.sh))) -RunAsAdmin'
    Update-SessionPath
}
if (-not (Get-Command scoop.cmd -ErrorAction SilentlyContinue)) {
    Write-Warning "Scoop didn't install, so its apps were skipped. See the output above, then re-run."
}
elseif (-not (Test-Path $scoopList)) {
    Write-Warning "No Scoop app list at $scoopList"
}
else {
    # One app name per line; blank lines and # comments are ignored.
    $scoopApps = @(Get-Content $scoopList |
        ForEach-Object { ($_ -replace '#.*$', '').Trim() } |
        Where-Object { $_ })
    $installedScoop = Get-ScoopApps
    $missingScoop = @()
    foreach ($a in $scoopApps) {
        if ($installedScoop.ContainsKey($a)) { Write-Host "  $a is already installed"; continue }
        scoop.cmd install $a
        $missingScoop += $a
    }
    if ($missingScoop) {
        $installedScoop = Get-ScoopApps
        foreach ($a in $missingScoop) {
            if (-not $installedScoop.ContainsKey($a)) { Write-Warning "scoop install $a failed; see the output above." }
        }
        Update-SessionPath   # an app can add its own folder to PATH, as bun does
    }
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
# a symlink to the repo's file (see Set-RepoLink).
#
# ~\.claude\hooks is a junction (no admin needed) to the repo's claude\hooks, so
# the hook command in settings.json can always say $HOME/.claude/hooks/... wherever
# this clone is. That command is POSIX sh, run in Git Bash (install.sh sets up
# the same links on Linux and macOS). It picks the per-user Python 3.14 from the
# winget list by full path ($hookPython below), falling back to the Linux and
# macOS paths, so a python.exe in the working folder can't run instead.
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
    Set-RepoLink (Join-Path $claudeDir $fileName) (Join-Path $repoClaude $fileName)
}

$hookPython = Join-Path $HOME 'AppData\Local\Programs\Python\Python314\python.exe'
if (-not (Test-Path $hookPython)) {
    Write-Warning "The Claude Code hook needs $hookPython (Python.Python.3.14 in the winget list). Until it's there, the hook can't run and only the permission rules in settings.json apply."
}

# ---------------------------------------------------------------------------
# Windows Terminal's settings.json is a symlink to the repo's terminal\settings.json,
# so changes made in Terminal's Settings page land in the repo. New tabs start in
# %DOTFILES_PARENT% (profiles.defaults.startingDirectory there), a user environment
# variable set here to the folder that holds this clone, since that differs per
# machine. "Open in Terminal" from Explorer and VS Code's terminal pass their own
# folder and aren't affected. Terminal adds entries for the profiles it finds on
# each machine (Visual Studio, WSL, ...) to the list in that file; commit them.
$startDir = Split-Path $DotfilesPath
$repoWtSettings = Join-Path $DotfilesPath 'terminal\settings.json'
Write-Step "Linking Windows Terminal's settings.json to $repoWtSettings"
Set-UserEnv 'DOTFILES_PARENT' $startDir
$wtSettingsDirs = @(
    Get-AppxPackage Microsoft.WindowsTerminal* | ForEach-Object { "$env:LOCALAPPDATA\Packages\$($_.PackageFamilyName)\LocalState" }
    Get-Item "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json" -ErrorAction SilentlyContinue | ForEach-Object DirectoryName   # unpackaged installs
)
if (-not $wtSettingsDirs) { Write-Warning "Windows Terminal isn't installed, so its settings weren't linked." }
foreach ($dir in $wtSettingsDirs) {
    Set-RepoLink (Join-Path $dir 'settings.json') $repoWtSettings
}

# ---------------------------------------------------------------------------
# Each registry\*.reg (not registry\undo\) is imported only if a value in it
# differs from the registry, and each difference is printed with the value it
# replaces (see Sync-RegFile in lib\registry.ps1). {{DotfilesParent}} in a file is
# replaced with the folder that holds this clone, since that differs per machine.
. (Join-Path $DotfilesPath 'lib\registry.ps1')
$regDir = Join-Path $DotfilesPath 'registry'
Write-Step "Checking the registry settings in $regDir"
$regFiles = Get-ChildItem $regDir -Filter *.reg -File -ErrorAction SilentlyContinue
if (-not $regFiles) { Write-Warning "No .reg files found in $regDir" }
# In a .reg string value a backslash is written \\ and a quote \".
$escapedParent = $startDir.Replace('\', '\\').Replace('"', '\"')
foreach ($file in $regFiles) {
    Sync-RegFile $file.Name ((Get-Content $file.FullName -Raw).Replace('{{DotfilesParent}}', $escapedParent))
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
