#!/bin/bash
# Builds the app and runs it on a fresh temporary copy of SamplePictures/ instead of ~/Pictures,
# so favorites and rejects can be tried without touching real photos or the files in the repo.
#
# It runs the bare debug binary, not build/Cullich.app: without a bundle identifier it keeps its
# settings in a separate `Cullich` defaults domain (the real app uses `local.cullich`), and its
# generic Dock icon tells it apart from the real app's orange one.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build
BIN="$(swift build --show-bin-path)/Cullich"

# A new temporary folder each run, so a sample window that's still open keeps its files.
COPY="$(mktemp -d)/Pictures"
scripts/make-sample-copy.sh "$COPY"

# Started in the background and detached from this terminal, so the script returns right away
# and closing the terminal doesn't quit the app.
CULLICH_PICTURES="$COPY" nohup "$BIN" >/dev/null 2>&1 &
echo "Opened Cullich on $COPY"
