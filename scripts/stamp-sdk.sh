#!/bin/zsh
# Copies a built program and writes the version of the installed macOS SDK in it. SwiftPM writes the oldest supported macOS there instead, and macOS then draws the app in the look of that version.
set -euo pipefail
vtool -set-build-version macos 14.0 "$(xcrun --sdk macosx --show-sdk-version)" -replace -output "$2" "$1" 2>/dev/null
codesign --force --sign - "$2" 2>/dev/null
