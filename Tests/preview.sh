#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
source Tools/sdk.sh
mkdir -p dist
xcrun swiftc -sdk "$sdk" -swift-version 5 -D PREVIEW Sources/{Player,Artwork,Card,Safari,Home,Collections,TrackCache,CatalogSearch}.swift Tests/PickerTests.swift Tests/render.swift -o dist/render
dist/render
