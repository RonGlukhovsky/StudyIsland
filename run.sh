#!/bin/bash
# Development: build a Debug copy and run it (the installed app is stopped first).
# To install for everyday use, run ./scripts/install.sh instead.
set -euo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null && xcodegen generate --quiet
xcodebuild -project StudyIsland.xcodeproj -scheme StudyIsland -configuration Debug \
  -derivedDataPath build -quiet build
killall StudyIsland 2>/dev/null || true
open build/Build/Products/Debug/StudyIsland.app
echo "StudyIsland (Debug) is running. Stop it with:  killall StudyIsland"
