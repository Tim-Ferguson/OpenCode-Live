#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./build.sh
swiftc Panel/VoiceActivity.swift Tests/VoiceActivityTests.swift -o build/activity-tests
build/activity-tests
swiftc Panel/VoiceActivity.swift Panel/VoiceCapture.swift Tests/VoiceCaptureTests.swift -o build/voice-tests
build/voice-tests
cp 'build/OpenCode Live.app/Contents/MacOS/LiveSpeech' build/LiveSpeech
swiftc -D PANEL_TESTS Panel.swift Panel/*.swift Tests/VoiceFlowTests.swift -o build/flow-tests
build/flow-tests
