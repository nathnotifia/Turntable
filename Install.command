#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
    echo 'Install Apple Command Line Tools, then run this installer again.'
    xcode-select --install
    exit 1
fi
target="$HOME/Applications/Turntable.app"
if [[ -e "$target" || -L "$target" ]]; then
    echo "Turntable already exists in $HOME/Applications."
    echo "Quit it and move the old copy to a backup folder, then run this again."
    exit 1
fi
bash build.sh
mkdir -p "$HOME/Applications"
ditto dist/Turntable.app "$target"
codesign --verify --deep --strict "$target"
echo "Installed in $target"
echo "Keep YouTube Music open in Safari. Look for the record in your menu bar."
open "$target"
