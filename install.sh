#!/bin/sh
# Sets up Claude Code, git, bash, pwsh, mise, uv and .NET tools on Linux or macOS from
# this clone: the counterpart of install.ps1, which is Windows-only. Like it, this
# only points things at files in the repo (symlinks, an include, a source line);
# it generates no config, needs no sudo, and is safe to re-run.
#
# Steps:
#   1. Packages: on macOS, brew install what's missing from brew/packages.txt; on
#      Linux, check apt/packages.txt and say if install-admin.sh (sudo) needs running
#   2. Link ~/.config/mise/config.toml to mise/config.toml, install the Node it
#      names, and install the global npm packages in npm/packages.txt
#   3. Link ~/.config/uv/uv.toml to uv/uv.toml, install uv on Linux with Astral's
#      installer if it's missing, and install the tools in uv/tools.txt
#   4. Install the .NET global tools in dotnet/tools.txt
#   5. Link pwsh's profile to pwsh/profile.ps1, and install the modules in
#      pwsh/modules.txt
#   6. Link ~/.claude/settings.json, ~/.claude/CLAUDE.md and ~/.claude/hooks to
#      the repo's claude/ folder, and warn if the hook's Python is missing
#   7. Make ~/.gitconfig include git/gitconfig and use git/gitattributes, and
#      warn if delta (git/gitconfig's pager) is missing
#   8. Make ~/.bashrc source bash/bashrc on its first line
#
# TODO: readline/inputrc and bash/bash_profile aren't hooked up. inputrc only
# turns off bracketed paste, a workaround for Git Bash on Windows. bash_profile
# would make Ubuntu run ~/.bashrc twice, since its ~/.profile already sources it.
#
# Portable between GNU and BSD/macOS tools: no readlink -f, no GNU-only flags.
set -eu

dotfiles=$(cd "$(dirname "$0")" && pwd -P)
stamp=$(date +%Y%m%d%H%M%S)

step() { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }

# Make $1 a symlink to $2. Anything else already there is moved to
# <name>.bak-<timestamp> first, with a warning, unless it's a plain file with
# the same content. Claude Code can replace the settings.json link with a plain
# file when it saves settings (/config, /model), and a re-run repairs that.
link() {
    home=$1 repo=$2
    if [ -L "$home" ] && [ "$(readlink "$home")" = "$repo" ]; then
        echo "  $home already points at the repo"
        return
    fi
    if [ -L "$home" ] || [ -e "$home" ]; then
        if [ -f "$home" ] && [ ! -L "$home" ] && cmp -s "$home" "$repo"; then
            rm "$home"
        else
            mv "$home" "$home.bak-$stamp"
            warn "$home differed from the repo's, so it was moved to $home.bak-$stamp. Copy any change you want to keep into $repo."
        fi
    fi
    ln -s "$repo" "$home"
    echo "  $home now points at $repo"
}

# Package names from a list file: one per line, # comments ignored.
read_list() { sed 's/#.*//' "$1"; }

# ---------------------------------------------------------------------------
# Homebrew needs no sudo, so macOS packages are installed here. apt does, so on
# Linux install-admin.sh installs them and this only checks.
if [ "$(uname -s)" = Darwin ]; then
    step "Installing what's missing from brew/packages.txt"
    brew=
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
        if [ -x "$b" ]; then brew=$b; break; fi
    done
    if [ -z "$brew" ]; then
        warn "Homebrew isn't installed (https://brew.sh), so brew/packages.txt was skipped. Install it and re-run."
    else
        for f in $(read_list "$dotfiles/brew/packages.txt"); do
            if "$brew" list --formula "$f" >/dev/null 2>&1; then
                echo "  $f already installed"
            else
                "$brew" install "$f"
            fi
        done
    fi
elif command -v dpkg-query >/dev/null 2>&1; then
    step "Checking apt/packages.txt"
    missing=
    for pkg in $(read_list "$dotfiles/apt/packages.txt"); do
        dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed' \
            || missing="$missing $pkg"
    done
    if [ -n "$missing" ]; then
        warn "Not installed:$missing. Run $dotfiles/install-admin.sh (it uses sudo), then re-run this."
    else
        echo "  Every package in it is installed"
    fi
else
    warn "No Homebrew or apt here, so install the packages in apt/packages.txt yourself."
fi

# ---------------------------------------------------------------------------
# mise picks the Node version, as on Windows: a project's .nvmrc, else the default
# in mise/config.toml, which ~/.config/mise/config.toml links to (mise writes
# through the link, so `mise use -g` edits the repo file). bash/bashrc puts its
# shims on PATH. `mise install` runs from $HOME so a project's versions don't count.
step "Linking mise's global config to $dotfiles/mise/config.toml"
mkdir -p "$HOME/.config/mise"
link "$HOME/.config/mise/config.toml" "$dotfiles/mise/config.toml"
if ! command -v mise >/dev/null 2>&1; then
    warn "mise isn't installed (Linux: install-admin.sh; macOS: brew/packages.txt), so Node and the npm packages were skipped. Re-run after installing it."
else
    (cd "$HOME" && mise install)

    # Global npm packages go into the default Node version's own folder; a project
    # whose .nvmrc picks another version won't have them. `mise reshim` then adds
    # shims for the commands they bring, since mise doesn't notice npm install -g.
    step "Installing global npm packages from npm/packages.txt"
    for p in $(read_list "$dotfiles/npm/packages.txt"); do
        case $p in   # pnpm@12 -> pnpm, @scope/pkg@1 -> @scope/pkg
            @*/*@*) name=@${p#@}; name=${name%@*} ;;
            @*)     name=$p ;;
            *)      name=${p%%@*} ;;
        esac
        if (cd "$HOME" && mise exec -- npm ls -g --depth=0 "$name" >/dev/null 2>&1); then
            echo "  $name is already installed"
        else
            (cd "$HOME" && mise exec -- npm install -g "$p") || warn "npm install -g $p failed"
        fi
    done
    mise reshim || warn "mise reshim failed, so new npm commands may not be on PATH."
fi

# ---------------------------------------------------------------------------
# uv reads ~/.config/uv/uv.toml on Linux and macOS, so that's a link to the repo's
# file (Windows uses UV_CONFIG_FILE instead). No UV_CACHE_DIR here: install.ps1
# sets it to keep the cache on the clone's drive so uv can hardlink, which a
# one-disk Linux or Mac doesn't need.
#
# uv comes from Homebrew on macOS. Ubuntu doesn't package it, so on Linux it comes
# from Astral's own installer, into ~/.local/bin, which `uv self update` keeps
# current; UV_NO_MODIFY_PATH stops it editing shell files, since bash/bashrc puts
# ~/.local/bin on PATH. `uv tool install` puts the tools there too.
step "Setting up uv: its config (uv/uv.toml) and the tools in uv/tools.txt"
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/uv"
link "${XDG_CONFIG_HOME:-$HOME/.config}/uv/uv.toml" "$dotfiles/uv/uv.toml"
local_bin=${XDG_BIN_HOME:-$HOME/.local/bin}
case ":$PATH:" in *":$local_bin:"*) ;; *) PATH="$local_bin:$PATH" ;; esac
if ! command -v uv >/dev/null 2>&1 && [ "$(uname -s)" = Linux ]; then
    echo "  Installing uv with Astral's installer"
    curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh
fi
if ! command -v uv >/dev/null 2>&1; then
    warn "uv isn't installed (macOS: brew/packages.txt), so uv tools were skipped."
else
    # `uv tool list` prints "name vX.Y.Z" for each tool, then "- exe" lines.
    tools=$(uv tool list 2>/dev/null | sed -n 's/^\([^ ]*\) v.*/\1/p')
    for t in $(read_list "$dotfiles/uv/tools.txt"); do
        if printf '%s\n' "$tools" | grep -qxF "$t"; then
            echo "  $t is already installed"
        else
            uv tool install "$t" || warn "uv tool install $t failed"
        fi
    done
fi

# ---------------------------------------------------------------------------
# The .NET SDK comes from apt/packages.txt (dotnet-sdk-10.0) on Linux. Global
# tools go in ~/.dotnet/tools, which bash/bashrc puts on PATH in new shells once
# it exists. It's added here too, or `dotnet tool install` tells you to edit
# ~/.bash_profile, which bash/bashrc already makes unnecessary.
step "Installing .NET global tools from dotnet/tools.txt"
case ":$PATH:" in *":$HOME/.dotnet/tools:"*) ;; *) PATH="$HOME/.dotnet/tools:$PATH" ;; esac
if ! command -v dotnet >/dev/null 2>&1; then
    warn "dotnet isn't installed (Linux: install-admin.sh), so .NET tools were skipped."
else
    # `dotnet tool list -g` prints two header lines, then "id version commands" per
    # tool. IDs are case-insensitive, like NuGet's, so compare in lower case.
    tools=$(dotnet tool list -g 2>/dev/null | sed -n 's/^\([^ ]*\)  *[0-9].*/\1/p' | tr '[:upper:]' '[:lower:]')
    for t in $(read_list "$dotfiles/dotnet/tools.txt"); do
        if printf '%s\n' "$tools" | grep -qxF "$(printf '%s' "$t" | tr '[:upper:]' '[:lower:]')"; then
            echo "  $t is already installed"
        else
            dotnet tool install -g "$t" || warn "dotnet tool install -g $t failed"
        fi
    done
fi

# ---------------------------------------------------------------------------
# pwsh's $PROFILE on Linux and macOS is ~/.config/powershell/Microsoft.PowerShell_profile.ps1,
# so that's a link to the repo's profile. (On Windows install.ps1 writes a loader
# instead, since Documents may sync between PCs through OneDrive.) The profile
# loads posh-git, so the modules in pwsh/modules.txt are installed too, the same
# way install.ps1 does it.
step "Linking pwsh's profile to $dotfiles/pwsh/profile.ps1"
mkdir -p "${XDG_CONFIG_HOME:-$HOME/.config}/powershell"
link "${XDG_CONFIG_HOME:-$HOME/.config}/powershell/Microsoft.PowerShell_profile.ps1" "$dotfiles/pwsh/profile.ps1"
if ! command -v pwsh >/dev/null 2>&1; then
    warn "pwsh isn't installed (Linux: install-admin.sh), so the modules in pwsh/modules.txt were skipped."
else
    # -Repository PSGallery: PowerShell 7.7 also searches Microsoft's artifact
    # registry first, which prints a "Not Found" error for every Gallery module.
    for m in $(read_list "$dotfiles/pwsh/modules.txt"); do
        pwsh -NoProfile -Command "if (Get-Module -ListAvailable '$m') { '  $m is already installed' } else { Install-PSResource '$m' -Repository PSGallery -Scope CurrentUser -TrustRepository -ErrorAction Stop; '  installed $m' }" \
            || warn "Installing module $m failed."
    done
fi

# ---------------------------------------------------------------------------
step "Linking ~/.claude/settings.json, CLAUDE.md and hooks to $dotfiles/claude"
mkdir -p "$HOME/.claude"
link "$HOME/.claude/settings.json" "$dotfiles/claude/settings.json"
link "$HOME/.claude/CLAUDE.md" "$dotfiles/claude/CLAUDE.md"
link "$HOME/.claude/hooks" "$dotfiles/claude/hooks"

# The same list, in the same order, as the hook commands in claude/settings.json.
hook_python=
for p in "$HOME/AppData/Local/Programs/Python/Python314/python.exe" \
         /opt/homebrew/bin/python3 /usr/bin/python3; do
    if [ -x "$p" ]; then hook_python=$p; break; fi
done
if [ -n "$hook_python" ]; then
    echo "  The Claude Code hook will run with $hook_python"
else
    warn "The Claude Code hook needs /usr/bin/python3 (Linux: install-admin.sh) or /opt/homebrew/bin/python3 (macOS: brew/packages.txt). Until one is there, the hook can't run and only the permission rules in settings.json apply."
fi

# ---------------------------------------------------------------------------
# ~/.gitconfig keeps machine-specific values (user.email, credential helpers) and
# includes the shared settings. A symlink wouldn't survive `git config --global`,
# which replaces the file whenever it writes.
step "Making ~/.gitconfig include $dotfiles/git/gitconfig"
if ! command -v git >/dev/null 2>&1; then
    warn "git isn't installed, so ~/.gitconfig was left alone. Install git and re-run."
else
    if git config --global --get-all include.path | grep -qxF "$dotfiles/git/gitconfig"; then
        echo "  ~/.gitconfig already includes it"
    else
        git config --global --add include.path "$dotfiles/git/gitconfig"
        echo "  Added include.path to ~/.gitconfig"
    fi
    # core.attributesFile is a path to this clone, which differs per machine.
    if [ "$(git config --global core.attributesFile || true)" = "$dotfiles/git/gitattributes" ]; then
        echo "  ~/.gitconfig already uses it as core.attributesFile"
    else
        git config --global core.attributesFile "$dotfiles/git/gitattributes"
        echo "  Set core.attributesFile to $dotfiles/git/gitattributes"
    fi
    if [ -z "$(git config --global user.email || true)" ]; then
        warn "user.email isn't set. Run: git config --global user.email <your GitHub noreply address>"
    fi
    if ! command -v delta >/dev/null 2>&1; then
        warn "git/gitconfig makes delta git's pager, so git diff, log and add -p fail until it's installed (Linux: install-admin.sh; macOS: brew/packages.txt)."
    fi
fi

# ---------------------------------------------------------------------------
# Bash has no include directive, so ~/.bashrc gets a `.` line first. Its existing
# lines are kept after it, so they still run and override the shared ones. (On
# macOS the default shell is zsh, which doesn't read ~/.bashrc.)
step "Making ~/.bashrc source $dotfiles/bash/bashrc"
bashrc=$HOME/.bashrc
source_line="test -f '$dotfiles/bash/bashrc' && . '$dotfiles/bash/bashrc'"
if [ -f "$bashrc" ] && [ "$(head -n 1 "$bashrc")" = "$source_line" ]; then
    echo "  ~/.bashrc already sources it"
else
    if [ -e "$bashrc" ]; then
        cp "$bashrc" "$bashrc.bak-$stamp"
        echo "  Backed up existing ~/.bashrc to $bashrc.bak-$stamp"
    fi
    {
        printf '%s\n' "$source_line"
        if [ -e "$bashrc" ]; then grep -vxF "$source_line" "$bashrc" || true; fi
    } > "$bashrc.tmp-$stamp"
    mv "$bashrc.tmp-$stamp" "$bashrc"
    echo "  Added the source line to ~/.bashrc"
fi

printf '\nDone.\n'
