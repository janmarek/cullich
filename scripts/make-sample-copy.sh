#!/bin/bash
# Copies SamplePictures/ to <dest> and adds 2024/big-shoot (40 photos), for trying the app without
# touching ~/Pictures or the files in the repo. Used by run-sample.sh and the Xcode Cullich scheme.
#
#   scripts/make-sample-copy.sh <dest>     <dest> must not exist yet
set -euo pipefail
cd "$(dirname "$0")/.."

COPY="${1:?usage: make-sample-copy.sh <dest>}"
if [ -e "$COPY" ]; then
    echo "$COPY already exists" >&2
    exit 1
fi
mkdir -p "$(dirname "$COPY")"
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
    if ((i % 15 == 0)); then
        cp -c "$CANAL" "$BIG/$name.CR2"
    elif ((i % 8 == 0)); then
        cp -c "$KITCHEN.JPG" "$BIG/$name.JPG"
        cp -c "$KITCHEN.RAF" "$BIG/$name.RAF"
    else
        cp -c "${JPGS[i % ${#JPGS[@]}]}" "$BIG/$name.JPG"
    fi
done
