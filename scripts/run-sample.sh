#!/bin/bash
# Builds the app and opens it on a fresh temporary copy of SamplePictures/ instead of ~/Pictures,
# so favorites and rejects can be tried without touching real photos or the files in the repo.
set -euo pipefail
cd "$(dirname "$0")/.."

scripts/build-app.sh

# A new temporary folder each run, so a sample window that's still open keeps its files.
COPY="$(mktemp -d)/Pictures"
cp -R SamplePictures "$COPY"

# A folder too big for one screen, made from the samples above.
# `cp -c` makes APFS clones: instant, and they take no extra disk space.
JPGS=("$COPY"/2016/*/*.JPG "$COPY"/2017/*/*.JPG "$COPY"/2017/*/*/*.JPG "$COPY"/2018/*/*.JPG "$COPY"/lighthouse.jpg)
KITCHEN="$COPY/2019/04-kitchen/DSCF6490"
CANAL="$COPY/2008/canal/IMG_1707.CR2"

# 2024/big-shoot: 40 photos (mostly JPG, every 8th a JPG+RAF pair, every 15th a CR2 only).
# Copies keep their source's capture date, so the folder spans several days for "Group by day".
BIG="$COPY/2024/big-shoot"
mkdir -p "$BIG"
for i in $(seq 1 40); do
    name=$(printf "DSCF%04d" "$i")
    if (( i % 15 == 0 )); then
        cp -c "$CANAL" "$BIG/$name.CR2"
    elif (( i % 8 == 0 )); then
        cp -c "$KITCHEN.JPG" "$BIG/$name.JPG"
        cp -c "$KITCHEN.RAF" "$BIG/$name.RAF"
    else
        cp -c "${JPGS[i % ${#JPGS[@]}]}" "$BIG/$name.JPG"
    fi
done

# -n starts a separate instance, even when Cullich is already open on ~/Pictures.
open -n build/Cullich.app --env CULLICH_PICTURES="$COPY"
echo "Opened Cullich on $COPY"
