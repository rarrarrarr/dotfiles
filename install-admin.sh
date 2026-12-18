#!/bin/sh
# Linux (Debian, Ubuntu) only: adds the outside apt repositories that
# apt/packages.txt needs (the dotnet/backports PPA, Microsoft's repository, and
# mise's through extrepo), then installs the packages in it that are missing, with
# sudo. It's the counterpart of install-admin.ps1: install.sh never uses sudo,
# and only says when this needs running. Safe to re-run.
# macOS needs no counterpart: install.sh installs brew/packages.txt itself.
set -eu

dotfiles=$(cd "$(dirname "$0")" && pwd -P)

if ! command -v apt-get >/dev/null 2>&1 || ! command -v dpkg-query >/dev/null 2>&1; then
    echo "install-admin.sh is for Debian and Ubuntu (apt). Nothing to do here." >&2
    exit 1
fi
if [ "$(id -u)" -eq 0 ]; then sudo=; else sudo=sudo; fi

installed() { dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }
. /etc/os-release

# Canonical's .NET backports PPA, for dotnet-sdk-11.0 (Ubuntu's own archive stops
# at 10 on 24.04). It's the source Microsoft's .NET docs give for Ubuntu .NET
# versions the archive doesn't have. add-apt-repository fetches the PPA's key.
# PPAs are Ubuntu-only, so on Debian the .NET 11 SDK is left for you to install.
if [ "$ID" = ubuntu ]; then
    if ! grep -rqs 'ppa.launchpadcontent.net/dotnet/backports' /etc/apt/sources.list.d/; then
        echo "Adding the dotnet/backports PPA"
        command -v add-apt-repository >/dev/null 2>&1 \
            || { $sudo apt-get update && $sudo apt-get install -y software-properties-common; }
        $sudo add-apt-repository -y ppa:dotnet/backports
    fi
else
    echo "Not Ubuntu, so the dotnet/backports PPA wasn't added; dotnet-sdk-11.0 may not install." >&2
fi

# Microsoft's repository, for powershell. Its packages-microsoft-prod.deb holds
# the signing key and the source entry. Since 24.04 it carries no .NET for
# Ubuntu, so it doesn't compete with the .NET packages above.
if ! installed packages-microsoft-prod; then
    echo "Adding Microsoft's repository for $ID $VERSION_ID"
    tmp=$(mktemp -d)
    curl -fsSL -o "$tmp/packages-microsoft-prod.deb" \
        "https://packages.microsoft.com/config/$ID/$VERSION_ID/packages-microsoft-prod.deb"
    $sudo dpkg -i "$tmp/packages-microsoft-prod.deb"
    rm -rf "$tmp"
fi

# mise's repository, through extrepo, Debian's curated list of outside
# repositories with their keys (as mise's install docs say for Debian 11+ and
# Ubuntu 22.04+).
if [ ! -e /etc/apt/sources.list.d/extrepo_mise.sources ]; then
    echo "Adding mise's repository with extrepo"
    installed extrepo || { $sudo apt-get update && $sudo apt-get install -y extrepo; }
    $sudo extrepo enable mise
fi

missing=
for pkg in $(sed 's/#.*//' "$dotfiles/apt/packages.txt"); do
    installed "$pkg" || missing="$missing $pkg"
done

if [ -z "$missing" ]; then
    echo "Every package in apt/packages.txt is already installed."
    exit 0
fi

echo "Installing:$missing"
$sudo apt-get update
# shellcheck disable=SC2086 # one word per package
$sudo apt-get install -y $missing
