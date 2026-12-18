#!/bin/sh
# Linux (Debian, Ubuntu) only: installs the apt packages in apt/packages.txt that
# are missing, with sudo. It's the counterpart of install-admin.ps1: install.sh
# never uses sudo, and only says when this needs running. Safe to re-run.
# macOS needs no counterpart: install.sh installs brew/packages.txt itself.
set -eu

dotfiles=$(cd "$(dirname "$0")" && pwd -P)

if ! command -v apt-get >/dev/null 2>&1 || ! command -v dpkg-query >/dev/null 2>&1; then
    echo "install-admin.sh is for Debian and Ubuntu (apt). Nothing to do here." >&2
    exit 1
fi

missing=
for pkg in $(sed 's/#.*//' "$dotfiles/apt/packages.txt"); do
    dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed' \
        || missing="$missing $pkg"
done

if [ -z "$missing" ]; then
    echo "Every package in apt/packages.txt is already installed."
    exit 0
fi

if [ "$(id -u)" -eq 0 ]; then sudo=; else sudo=sudo; fi
echo "Installing:$missing"
$sudo apt-get update
# shellcheck disable=SC2086 # one word per package
$sudo apt-get install -y $missing
