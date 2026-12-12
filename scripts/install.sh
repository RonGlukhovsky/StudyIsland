#!/bin/bash
# Build StudyIsland (Release), install it to /Applications and start it.
# Run again after pulling changes to update.      Usage:  ./scripts/install.sh
# The app turns on "start at login" the first time (switch it off in ⛱ → "הפעל עם הדלקת המחשב").
set -euo pipefail
cd "$(dirname "$0")/.."

command -v xcodegen >/dev/null && xcodegen generate --quiet
xcodebuild -project StudyIsland.xcodeproj -scheme StudyIsland -configuration Release \
  -derivedDataPath build -quiet build

killall StudyIsland 2>/dev/null || true
sleep 0.5
rm -rf /Applications/StudyIsland.app
ditto build/Build/Products/Release/StudyIsland.app /Applications/StudyIsland.app
open /Applications/StudyIsland.app
echo "StudyIsland installed in /Applications and running."
