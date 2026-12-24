# dotfiles

My Windows dev setup: a PowerShell 7 profile, shell tab completion, and the list of packages I install with winget.

## What's here

| Path | What it is |
| --- | --- |
| [`install.ps1`](install.ps1) | Sets up a machine from this repo, without admin. Safe to re-run. |
| [`install.sh`](install.sh) | The Linux and macOS counterpart, for the Claude Code, git, bash, PowerShell, mise and uv settings, Node, and the global npm, uv and .NET tools. No sudo, safe to re-run. See [Linux and macOS](#linux-and-macos). |
| [`install-admin.sh`](install-admin.sh) | Linux (Debian, Ubuntu) only: adds Canonical's `dotnet/backports` PPA (for the .NET 11 SDK), Microsoft's apt repository (for PowerShell) and mise's (through extrepo), then installs the missing packages in `apt/packages.txt` with sudo. `install.sh` checks them and says when this needs running. |
| [`apt/packages.txt`](apt/packages.txt), [`brew/packages.txt`](brew/packages.txt) | Packages for Linux (apt, installed by `install-admin.sh`: delta, Python for the Claude hook, the .NET 10 and 11 SDKs, PowerShell and mise) and macOS (Homebrew, installed by `install.sh` itself: delta, mise, uv and Python). |
| [`install-admin.ps1`](install-admin.ps1) | The settings only administrators can write, so it needs an elevated run: imports `registry/admin/`. `install.ps1` checks those settings (reading them needs no admin) and says when this needs running. Like `install.ps1`, it imports a file only if one of its values differs. |
| [`lib/registry.ps1`](lib/registry.ps1) | The registry check both scripts use: compares a `.reg` file with the registry, and imports it only if something differs, printing each value it replaces. |
| [`pwsh/profile.ps1`](pwsh/profile.ps1) | PowerShell 7 profile. Tab completion for dotnet, az, git, winget, gh, glab, azd and uv, loaded in the background so the prompt appears right away, and for npm: `npm run <script>` reads the nearest `package.json` itself, so it's instant, and everything else (commands, package names) comes from npm's own completion, about 0.4 s per Tab. |
| [`bash/bashrc`](bash/bashrc) | Shared Git Bash settings: npm tab completion (`npm run <script>` and the rest), using the script that ships with npm, and a shell that starts in `~` (like the Start menu's Git Bash) moves to the folder that holds this repo. `~/.bashrc` sources it on its first line and keeps anything machine-specific after it. Shell customizations go here. |
| [`bash/bash_profile`](bash/bash_profile) | Shared Git Bash login settings. Git Bash windows are login shells, which skip `~/.bashrc`, so this loads it. Only for things to do once per login. `~/.bash_profile` sources it on its first line. |
| [`git/gitconfig`](git/gitconfig) | Shared git settings (delta as the pager, `core.autocrlf = false`). `~/.gitconfig` includes it and keeps the machine-specific parts, like `user.email`. |
| [`git/gitattributes`](git/gitattributes) | Global git attributes: LF line endings by default, CRLF for `.sln`, `.reg`, `.bat`, `.cmd` and `.ps1`. `~/.gitconfig` points `core.attributesFile` at it. |
| [`readline/inputrc`](readline/inputrc) | Shared readline settings for Git Bash. `~/.inputrc` includes it with `$include` and keeps anything machine-specific. |
| [`claude/settings.json`](claude/settings.json) | Claude Code user settings: no co-author line in commits, permission rules (read-only git/gh allowed; commits, pushes and az changes ask; secret-printing az commands and credential files denied) and the shell hook below, plus a `UserPromptSubmit` hook that adds `git status --short --branch` to every message you send, so Claude never goes by an old idea of what's committed (it uses `--no-optional-locks` so it can't block your own git commands, shows at most 20 changes, and adds nothing outside a git repo). `~\.claude\settings.json` is a symlink to it. |
| [`claude/CLAUDE.md`](claude/CLAUDE.md) | Claude Code instructions for every project. `~\.claude\CLAUDE.md` is a symlink to it. |
| [`claude/hooks/`](claude/hooks/) | `guard_shell.py`, a PreToolUse hook that searches the whole text of each Bash/PowerShell command for the same patterns, so wrappers like `pwsh -c` or `a && b` are caught too. `~\.claude\hooks` is a junction to this folder. Test it with `python -I claude\hooks\guard_shell_test.py`; add a line to `guard_shell_cases.txt` for every pattern change. |
| [`terminal/settings.json`](terminal/settings.json) | Windows Terminal settings. Terminal's own `settings.json` (under `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState`) is a symlink to it, so changes made in Terminal's Settings page show up here to commit. New tabs start in `%DOTFILES_PARENT%`, a user environment variable `install.ps1` sets per machine. Terminal adds an entry for each profile it finds on a machine (Visual Studio, WSL and so on); commit those too. Terminal doesn't notice changes that reach the file through the link, its own Settings page included, until it's fully restarted; the quake window (Win+\`) keeps it running when every other window is closed, so quit it with `Stop-Process -Name WindowsTerminal` from outside Terminal (tabs come back). |
| [`registry/`](registry/) | Windows settings for the current user, as `.reg` files that `install.ps1` imports: File Explorer's start folder and view options (file extensions, hidden files, empty drives, compact view, full path, desktop icons), the taskbar and Start, dark mode, the accent color and screen saver, mouse wheel, keyboard and typing, date and time formats, clipboard history, privacy, lock screen tips, Storage Sense and the default terminal. `{{DotfilesParent}}` in a file becomes the folder that holds this repo. `registry/admin/` holds the ones only administrators can write (Developer Mode, long paths, and the "Run as different user" policy), which `install-admin.ps1` imports. Each file has an undo file in `registry/undo/` that puts the Windows defaults back, which is never imported automatically. |
| [`path/user.txt`](path/user.txt), [`path/machine.txt`](path/machine.txt) | Folders to add to the user and machine PATH (one per line), for packages that don't add themselves. Entries are only ever added, never removed. The machine list needs `install.ps1` run as administrator. |
| [`pwsh/modules.txt`](pwsh/modules.txt) | PowerShell Gallery modules to install (one per line). |
| [`uv/tools.txt`](uv/tools.txt) | Python CLI tools to install with `uv tool install` (one per line). uv itself comes from the winget list. |
| [`dotnet/tools.txt`](dotnet/tools.txt) | .NET global tools to install with `dotnet tool install -g` (one per line), like csharprepl. Only tools used everywhere: a project's own tools go in its `.config/dotnet-tools.json`. The .NET SDK comes from the winget list. |
| [`mise/config.toml`](mise/config.toml) | mise's global config. mise is used as a Node version manager, and as this repo's task runner (see [`mise.toml`](mise.toml)): this sets Node 24 as the default and makes mise read each project's `.nvmrc`. `~\.config\mise\config.toml` is a symlink to it. See [Node versions](#node-versions-mise). |
| [`npm/packages.txt`](npm/packages.txt) | npm packages to install globally (one per line), like pnpm. Each Node version has its own, and these go into the default version in `mise/config.toml`, so re-run `install.ps1` after changing it. |
| [`scoop/apps.txt`](scoop/apps.txt) | [Scoop](https://scoop.sh) apps to install with `scoop install` (one per line), like bun. Windows only. `install.ps1` installs Scoop itself too. |
| [`uv/uv.toml`](uv/uv.toml) | Shared uv settings. The user environment variable `UV_CONFIG_FILE` points uv at it, so edits apply right away. The cache path is per machine, so it isn't in here: `UV_CACHE_DIR` sets it. |
| [`mise.toml`](mise.toml) | This repo's tasks, run with `mise run <task>` (or `mise <task>`) from anywhere in the clone; `mise tasks` lists them. `winget-export` and `winget-prune` run `winget/export.ps1` (see [Updating the lists](#updating-the-lists)). It holds only tasks, so mise asks for no `mise trust`. |
| [`winget/winget-packages.json`](winget/winget-packages.json) | Package lists in `winget export` format. `install.ps1` installs any listed package that's missing. `winget/export.ps1` adds this PC's packages to it (see [Updating the lists](#updating-the-lists)). |
| [`.claude/skills/sandbox-test/`](.claude/skills/sandbox-test/) | The Claude Code skill `/sandbox-test`, which runs `install.ps1` on a fresh Windows in Windows Sandbox, in a console window you can watch, and reports what failed. It needs the `windows-sandbox` MCP server (sandbox-mcp). Its `guest-prep.ps1` turns off Smart App Control inside the sandbox only, since that makes every MSI install wait 2 minutes there. |
| [`winget/minimal.txt`](winget/minimal.txt) | The packages `install.ps1 -MinimalWinget` installs instead of the whole list: only the ones its later steps or its linked config need (delta; the .NET 10 SDK, gh, glab and azd, whose tab completion the PowerShell profile loads; mise, uv, the hook's Python, Windows Terminal). Each must also be in a JSON list. |

## Set up a fresh machine

First, turn on Developer Mode by hand: Settings > System > For developers > Developer Mode (it asks for admin). `install.ps1` links some files to this repo (`~\.claude\settings.json`, `~\.claude\CLAUDE.md`, mise's global config), and making a symlink without admin needs Developer Mode. Without it, those files are copied instead, and stay copies until you turn it on and re-run. `install-admin.ps1` also turns it on, but it can't run before this repo is cloned, so turning it on by hand first gets everything linked on the first run.

Then, in Windows PowerShell (the one that ships with Windows):

```powershell
powershell -ExecutionPolicy Bypass -c "irm https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1 | iex"
```

This installs git and PowerShell 7, clones this repo, makes `~/.gitconfig` include `git/gitconfig` and set `core.attributesFile` to `git/gitattributes`, installs the packages in the winget lists, links mise's global config to `mise/config.toml` and installs the Node version it names, adds the folders in `path/user.txt` and `path/machine.txt` to PATH, installs the modules in `pwsh/modules.txt`, points uv at `uv/uv.toml` and puts uv's cache on the same drive as this repo (for example `X:\.cache\uv`) so uv can hardlink packages into each `.venv` instead of copying them, installs the uv tools in `uv/tools.txt` and adds uv's tool folder (`~\.local\bin`) to your user PATH, installs the .NET global tools in `dotnet/tools.txt`, installs the global npm packages in `npm/packages.txt`, installs Scoop and the apps in `scoop/apps.txt`, makes `~/.inputrc` include `readline/inputrc`, makes `~/.bashrc` and `~/.bash_profile` source `bash/bashrc` and `bash/bash_profile`, points PowerShell 7's `$PROFILE` at `pwsh/profile.ps1`, links `~\.claude\settings.json`, `~\.claude\CLAUDE.md` and `~\.claude\hooks` to `claude/` (see [Claude Code settings](#claude-code-settings)), links Windows Terminal's `settings.json` to `terminal/settings.json` and sets the user environment variable `DOTFILES_PARENT` to the folder that holds this repo (for example `X:\projects\github\rarrarrarr`), where new Terminal tabs start, imports the files in `registry/` (which make File Explorer open to that same folder, and set the Windows settings listed above) if any of their values differ, and pins that folder to Explorer's Quick access. An existing profile is backed up first, and an existing linked file (such as Terminal's `settings.json`) that differs from the repo's is moved aside to `<name>.bak-<timestamp>`.

Last, it checks the admin-only settings in `registry/admin/` and, if any aren't set (long paths and the "Run as different user" policy, on a fresh machine), says to run this from an elevated PowerShell, in the clone:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-admin.ps1
```

Expect a few UAC prompts during the package installs: some installers (such as GitHub CLI, the .NET SDK, Python, and the Visual C++ runtime that uv, delta and mise need) install for all users, so Windows asks for admin even though `install.ps1` itself doesn't. To skip the prompts, run both scripts from one elevated Windows PowerShell (Run as administrator, as your own account, since `install.ps1` sets up the account it runs as): the install command above, then `install-admin.ps1` from the clone. An elevated run can make symlinks without Developer Mode, so the first step isn't needed then, and `install-admin.ps1` turns Developer Mode on for later, non-elevated re-runs.

The repo is cloned to `X:\projects\github\rarrarrarr\dotfiles` if an `X:` drive exists, otherwise `~\src\dotfiles`. Pass `-DotfilesPath` to choose another location.

To install only the winget packages the script itself needs (listed in `winget/minimal.txt`) rather than the whole list, pass `-MinimalWinget`. Every other step still runs. Piping to `iex` can't pass a parameter, so on a fresh machine use:

```powershell
powershell -ExecutionPolicy Bypass -c "& ([scriptblock]::Create((irm https://raw.githubusercontent.com/rarrarrarr/dotfiles/main/install.ps1))) -MinimalWinget"
```

A later run without it installs the rest. To install more packages along with either, such as what a project needs that the lists don't have yet, pass their winget IDs with `-WingetIds` (separated by commas), for example `-MinimalWinget -WingetIds Microsoft.DotNet.SDK.10`.

From an existing clone:

```powershell
.\install.ps1
```

Every run installs whatever is in the package lists, modules list, uv and .NET tool lists, Scoop app list and config but missing from the machine, and leaves everything else alone. To add a package, add it to a list in `winget/` and re-run.

For the Windows settings in `registry/`, a run reports each file as "already set" unless one of its values differs. Then it prints each differing value as "was X, repo has Y" before putting the repo's value back. So a run shows you when something else changed a setting, or when you changed one by hand. If the change was yours and you want to keep it, set it again and put the new value in that `.reg` file. Values in `registry/admin/` are only checked, since setting them needs `install-admin.ps1`.

## Linux and macOS

On a Linux or macOS machine (such as a remote host used through VS Code Remote-SSH), clone the repo anywhere and run `install.sh` from the clone:

```sh
git clone https://github.com/rarrarrarr/dotfiles.git ~/src/dotfiles
~/src/dotfiles/install.sh
```

It works out the clone's path from its own location, and, like `install.ps1`:

- on macOS, `brew install`s anything missing from `brew/packages.txt` (Homebrew needs no sudo). On Linux it only checks `apt/packages.txt`, and says to run `install-admin.sh`, which installs them with `sudo apt-get`, then re-run. `install-admin.sh` first adds the three repositories Ubuntu doesn't have: Canonical's `ppa:dotnet/backports` (for `dotnet-sdk-11.0`; global tools such as csharprepl 0.9.4 need .NET 11), Microsoft's (`packages-microsoft-prod.deb`, for `powershell`) and mise's (`extrepo enable mise`). The .NET 10 SDK comes from Ubuntu's own archive, and stays for its runtime.
- links `~/.config/mise/config.toml` to `mise/config.toml`, runs `mise install` for the Node it names, and installs the packages in `npm/packages.txt` into that Node, as on Windows (see [Node versions](#node-versions-mise)). `bash/bashrc` puts mise's shims (`~/.local/share/mise/shims`) on PATH.
- links `~/.config/uv/uv.toml`, uv's own user config path on Linux and macOS, to `uv/uv.toml` (in place of Windows' `UV_CONFIG_FILE`), and installs the tools in `uv/tools.txt`. uv comes from Homebrew on macOS. Ubuntu doesn't package it, so on Linux `install.sh` runs Astral's installer if uv is missing, which puts it in `~/.local/bin` (`uv self update` keeps it current). `UV_CACHE_DIR` isn't set, since a one-disk machine doesn't need it.
- installs the .NET global tools in `dotnet/tools.txt`, once `install-admin.sh` has installed the SDK. `bash/bashrc` puts `~/.dotnet/tools` and `~/.local/bin` on PATH too.
- links pwsh's `$PROFILE` (`~/.config/powershell/Microsoft.PowerShell_profile.ps1`) to `pwsh/profile.ps1`, and installs the modules in `pwsh/modules.txt` (posh-git). There's no OneDrive to sync it there, so it's a plain link rather than the loader Windows uses. The profile only loads the tab completion of tools that are installed, so on Linux, without gh, glab or azd, it starts without errors.
- links `~/.claude/settings.json`, `~/.claude/CLAUDE.md` and `~/.claude/hooks` to `claude/`. Anything else already there is moved to `<name>.bak-<timestamp>` with a warning, so a re-run also repairs a `settings.json` link that Claude Code replaced with a plain file.
- makes `~/.gitconfig` include `git/gitconfig` and set `core.attributesFile` to `git/gitattributes`.
- makes `~/.bashrc` source `bash/bashrc` on its first line, after backing it up. On macOS the default shell is zsh, which doesn't read it.

It never uses sudo. It warns when the hook still has no Python (`/usr/bin/python3`, or on macOS `/opt/homebrew/bin/python3` or the Xcode command-line tools), and when `delta` is still missing, since `git/gitconfig` makes it git's pager. On a fresh Ubuntu host, that means:

```sh
~/src/dotfiles/install.sh        # links, and says what's missing
~/src/dotfiles/install-admin.sh  # sudo: adds the repositories, installs apt/packages.txt
~/src/dotfiles/install.sh        # again, now that mise and dotnet are there: Node, npm and .NET tools
```

`readline/inputrc` and `bash/bash_profile` aren't hooked up there yet: see the TODO at the top of the script.

## How the profile is linked

`$PROFILE` lists the places this repo might be cloned and dot-sources the profile from the first one that exists:

```powershell
foreach ($dotfilesProfile in @(
    'X:\projects\github\rarrarrarr\dotfiles\pwsh\profile.ps1'
    "$HOME\src\dotfiles\pwsh\profile.ps1"
)) {
    if (Test-Path $dotfilesProfile) { . $dotfilesProfile; break }
}
```

A list is needed because when Documents is backed up by OneDrive, `$PROFILE` lives there too and syncs to every PC on that account, and each PC may have the repo somewhere different. `install.ps1` keeps the locations already listed and adds the current PC's if it's missing (for example, one cloned with `-DotfilesPath`), so the PCs never overwrite each other's entries.

Edits to `pwsh/profile.ps1` take effect in the next new terminal, and committing them is all it takes to sync them.

On Linux and macOS, `install.sh` makes `$PROFILE` a plain symlink to `pwsh/profile.ps1` instead (see [Linux and macOS](#linux-and-macos)).

`~/.inputrc` works the same way, using readline's `$include` directive. Its first line is:

```bash
$include X:/projects/github/rarrarrarr/dotfiles/readline/inputrc
```

Anything after that line is machine-specific and overrides the shared settings. Changes apply to new Git Bash windows, or press `Ctrl+X Ctrl+R` to reload in the current one.

`~/.bashrc` does the same with a plain `.` line, since bash has no include directive:

```bash
test -f 'X:/projects/github/rarrarrarr/dotfiles/bash/bashrc' && . 'X:/projects/github/rarrarrarr/dotfiles/bash/bashrc'
```

`~/.bash_profile` does the same for `bash/bash_profile`. Which one to edit: Git Bash windows are login shells and read only `~/.bash_profile`; other interactive shells read only `~/.bashrc`. `bash/bash_profile` loads `~/.bashrc`, so every interactive shell runs `bash/bashrc`, which is where shell customizations go.

When it adds a source line, `install.ps1` backs the file up and removes what the repo file now does, so it doesn't run twice: lines that source the same file as a line in the repo file (like `. ~/.bashrc` in the `~/.bash_profile` that Git for Windows generates), and any block that `npm completion >> ~/.bashrc` appended. npm only completes when `MSYSTEM` is `MINGW32` or `MINGW64`, but Git for Windows 2.56 moved to UCRT64, so Git Bash now starts with `MSYSTEM=UCRT64`. `bash/bashrc` wraps `npm` to set `MSYSTEM=MINGW64` for `npm completion` calls only, and leaves the shell's own value alone.

## Claude Code settings

The shared settings allow only read-only git and gh commands. Azure CLI reads (`az ... show`, `list` and so on) are allowed per project, in that project's `.claude/settings.json`, since `az login` covers your whole account and a session in an unrelated repo has no reason to look around in it. The rules that ask before az changes and deny secret-printing az commands stay here, so they apply everywhere, and a project's allows can't override them.

Claude Code's `settings.json` can't include another file, so `install.ps1` makes `~\.claude\settings.json` a symlink to `claude/settings.json`, and `~\.claude\CLAUDE.md` one to `claude/CLAUDE.md`. Symlinks need Developer Mode (`install-admin.ps1` turns it on) or an elevated run; without either, the file is copied instead and you'll need to re-run after editing it. Settings you change in Claude Code (`/config`, `/model`) land in the repo file, so commit them or revert them. If Claude Code ever replaces the link with a plain file when it saves, the next `install.ps1` run moves that file to a `.bak-` copy, warns, and relinks.

`~\.claude\hooks` is a junction to `claude/hooks/`, so the hook command can say `"$HOME/.claude/hooks/guard_shell.py"` on every PC. The command picks its Python by full path: on Windows, the per-user Python 3.14 from the winget list (`$HOME/AppData/Local/Programs/Python/Python314/python.exe`); otherwise `/opt/homebrew/bin/python3` (macOS with Homebrew), then `/usr/bin/python3` (Linux, or Apple's, which needs the Xcode command-line tools). It runs it as `python -I`, so nothing in the working folder can stand in for Python or its standard library. When Python moves to a new version, update that path (in both hook commands, `install.ps1` and `install.sh`) and the winget list together. A SessionStart hook checks that Python and the script are there, and prints a warning at the start of every Claude Code session if they aren't. The permission rules overlap the hook on purpose: they still apply if Python or the hook is broken, since the hook lets every call through when it fails.

## Node versions (mise)

[mise](https://mise.jdx.dev) picks the Node version, used here as a version manager: no project needs a `mise.toml` for that. (This repo's own `mise.toml` only holds tasks.) `path/user.txt` puts its shims folder (`%LOCALAPPDATA%\mise\shims`) on the user PATH. A shim is a small `node.exe` (and `npm.exe`, `pnpm.exe` and so on) that asks mise which version the current folder wants, then runs that version. Because the shims are on PATH, every program gets the right Node: terminals, VS Code and its extensions, the debugger, and Claude Code's shell tools, none of which run your PowerShell profile.

Which version: the nearest `.nvmrc` (or `.node-version`) going up from the current folder, else the default in `mise/config.toml`. A version that isn't installed yet is downloaded the first time it's needed. A folder with only an `.nvmrc` doesn't ask for `mise trust`.

To change the default, edit `mise/config.toml` (or run `mise use -g node@26`, which edits the same file through the link) and commit it, then re-run `install.ps1` to install it and its global npm packages. `mise ls node` lists the installed versions, `mise current node` shows the one the current folder gets, and `mise config ls` should list `~\.config\mise\config.toml`.

## Where File Explorer opens

Windows only lets File Explorer open to Home, This PC or Downloads. [`registry/explorer-start-folder.reg`](registry/explorer-start-folder.reg) overrides that for the current user, so Win+E and the taskbar icon open the folder that holds this repo. New tabs (Ctrl+T) still open to Home, so `install.ps1` also pins the folder to Quick access. To undo the override:

```powershell
reg import registry\undo\explorer-start-folder.reg
```

## Updating the lists

- **Packages:** `mise winget-export` (which runs `pwsh -File winget\export.ps1`) adds the packages on this PC that the list doesn't have yet. Unlike `winget export -o winget\winget-packages.json`, which replaces the list with only this PC's packages, it never removes one, and lists the ones this PC doesn't have. On your main PC, the one that has everything the list should hold, run `mise winget-prune` instead (the script's `-RemoveUninstalled`) to also drop those, so uninstalling something there takes it off the list. Don't use it on other PCs: it would drop the packages only the others have. winget occasionally misses an installed app too, so check the diff before committing. It also fixes IDs winget is known to get wrong, listed in `winget/corrections.txt` (none at the moment).
- **PATH folders:** add the folder to `path/user.txt` (or `path/machine.txt` if it must be machine-wide)
- **Modules:** add the module name to `pwsh/modules.txt`
- **uv tools:** add the package name to `uv/tools.txt` (`uv tool list` shows what's installed)
- **.NET tools:** add the package ID to `dotnet/tools.txt` (`dotnet tool list -g` shows what's installed)
- **npm packages:** add the package name to `npm/packages.txt` (`npm ls -g --depth=0` shows what's installed)
- **Scoop apps:** add the app name to `scoop/apps.txt` (`scoop list` shows what's installed). Apps from a bucket other than main aren't supported yet: `install.ps1` doesn't add buckets.
- **Default Node version:** change `node` in `mise/config.toml`
- **Windows settings:** add the value to the `.reg` file in `registry/` it fits (or `registry/admin/` if it's under `HKEY_LOCAL_MACHINE` or `Software\Policies`, which only administrators can write), and put its Windows default in the matching `registry/undo/` file. Changing the setting in Settings and then reading it with `reg query` shows the value to use. Windows refuses scripted writes to a few values, like the taskbar's Widgets button, so after adding one, run `reg import` on the file once to check it goes in. A few settings can't be restored from the registry and have to be set by hand on a new PC: the Widgets button, and the mouse pointer's color and size (Windows builds the pointer images from Settings > Accessibility > Mouse pointer and touch).

## License

[0BSD](LICENSE): copy anything you find useful, no attribution needed.
