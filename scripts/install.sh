#!/bin/bash
# Builds Cullich and installs it as /Applications/Cullich.app. Run it again to update.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh

TARGET="/Applications/Cullich.app"
# Quit the installed copy if it's running (not copies started from build/), so it can be replaced.
# Nothing is lost: the app saves its settings as they change.
pkill -f "$TARGET/Contents/MacOS/Cullich" && sleep 1 || true
rm -rf "$TARGET"  # only the previously installed app bundle
ditto build/Cullich.app "$TARGET"
echo "Installed $TARGET"
