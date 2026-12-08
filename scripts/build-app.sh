#!/bin/bash
# Builds a release binary and wraps it in build/Cullich.app (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Cullich"

APP="build/Cullich.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Cullich"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Icon Composer file → Assets.car (Liquid Glass icon) + AppIcon.icns (fallback).
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 26.0 --app-icon AppIcon \
    --output-partial-info-plist /dev/null --output-format human-readable-text --errors --warnings

# "-" = ad-hoc signature: no developer account needed, enough to run locally.
codesign --force --sign - "$APP"
echo "Built $APP"
