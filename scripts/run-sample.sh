#!/bin/bash
# Builds the app and opens it on a fresh temporary copy of SamplePictures/ instead of ~/Pictures,
# so favorites and rejects can be tried without touching real photos or the files in the repo.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh

# A new temporary folder each run, so a sample window that's still open keeps its files.
COPY="$(mktemp -d)/Pictures"
scripts/make-sample-copy.sh "$COPY"

# -n starts a separate instance, even when Cullich is already open on ~/Pictures.
open -n build/Cullich.app --env CULLICH_PICTURES="$COPY"
echo "Opened Cullich on $COPY"
