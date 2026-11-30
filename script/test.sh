#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -quiet -scheme ArrrSync -derivedDataPath .build -destination "platform=macOS,arch=$(uname -m)" build-for-testing
xcrun xctest .build/Build/Products/Debug/ArrrSyncTests.xctest
