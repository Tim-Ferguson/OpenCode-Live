#!/bin/sh
set -eu
cd "$(dirname "$0")"
base="$HOME/.config/opencode"
mkdir -p "$base/plugins" "$base/agents" "$base/live"
swiftc Helper/main.swift Panel/Privacy*.swift -o "$base/live/mac-live"
cp live.ts "$base/plugins/live.ts"
cp desktop.md "$base/agents/desktop.md"
"$base/live/mac-live" status
