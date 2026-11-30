#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
xcodebuild -quiet -project ArrrSync.xcodeproj -scheme ArrrSync -configuration Debug -derivedDataPath .build build
app="$PWD/.build/Build/Products/Debug/ArrrSync.app"
open "$app"
if [[ ${1:-} == --verify ]]; then sleep 1; pgrep -x ArrrSync >/dev/null; fi
