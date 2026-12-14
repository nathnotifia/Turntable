#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="dist/Turntable.app"
res="$app/Contents/Resources"
source Tools/sdk.sh
mkdir -p "$res" "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/"
xcrun swiftc -sdk "$sdk" -swift-version 5 Sources/Artwork.swift Tools/Icon.swift -o dist/render-icon
dist/render-icon
cp dist/AppIcon.icns Resources/player.js Resources/catalog.js "$res/"
osacompile -o "$res/Safari.scpt" Resources/Safari.applescript
xcrun swiftc -sdk "$sdk" -swift-version 5 -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$app/Contents/MacOS/Turntable"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/Turntable" --test
