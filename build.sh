#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="build/OpenCode Live.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
swift build -c release --product LiveSpeech
cp .build/release/LiveSpeech "$app/Contents/MacOS/"
swiftc -swift-version 5 -O -parse-as-library Panel.swift Panel/*.swift -o "$app/Contents/MacOS/LivePanel"
codesign --force --sign - "$app/Contents/MacOS/LiveSpeech"
codesign --force --sign - "$app"
codesign --verify --deep "$app"
