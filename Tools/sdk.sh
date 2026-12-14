#!/bin/bash
# Prefer the tested SDK if the active toolchain includes several versions.
# Some standalone 27.x tools lack the SwiftUI macro plugin.
if [[ -n "${TURNTABLE_SDK:-}" ]]; then
    sdk="$TURNTABLE_SDK"
else
    sdk="$(xcrun --sdk macosx --show-sdk-path)"
    sdk26="$(dirname "$sdk")/MacOSX26.sdk"
    if [[ -d "$sdk26" ]]; then sdk="$sdk26"; fi
fi
echo "Building with $sdk"
