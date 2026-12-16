#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
./build.sh
swiftc Panel/SpeechBoundary.swift Tests/SpeechBoundaryTests.swift -o build/boundary-tests
build/boundary-tests
swiftc Panel/VoiceActivity.swift Tests/VoiceActivityTests.swift -o build/activity-tests
build/activity-tests
swiftc Panel/VoiceActivity.swift Panel/VoiceCapture.swift Tests/VoiceCaptureTests.swift -o build/voice-tests
build/voice-tests
cp 'build/OpenCode Live.app/Contents/MacOS/LiveSpeech' build/LiveSpeech
swiftc -D PANEL_TESTS Panel.swift Panel/*.swift Tests/VoiceFlowTests.swift -o build/flow-tests
build/flow-tests
swiftc Panel/PrivacyAccess.swift Tests/PrivacyAccessTests.swift -o build/privacy-tests
build/privacy-tests
swiftc Panel/Privacy*.swift Tests/PrivacyWindowTests.swift -o build/privacy-window-tests
build/privacy-window-tests
swiftc Helper/main.swift Panel/Privacy*.swift -o build/helper-test
build/helper-test status
if command -v bun >/dev/null; then
    bun test Tests/permission-tools.test.ts
else
    echo "Skipping desktop plugin checks. Install Bun to run them."
fi
