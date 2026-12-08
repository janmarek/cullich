---
name: run-app
description: Launch Cullich on a copy of the sample photos, take screenshots of its window and stop it again. Use to see a UI change working, or when asked to run or screenshot the app.
---

# Run the app and look at it

Jan keeps working while you test: other windows usually cover the app, and Jan's own Cullich (`/Applications/Cullich.app`) is often open on their real `~/Pictures`. Never quit, drive or screenshot that instance, and never point the app at `~/Pictures`.

1. Copy the sample photos to the scratchpad, fresh for each test, since marking moves and tags files:
   ```bash
   SCRATCH=<the scratchpad directory from your system prompt>
   rm -rf "$SCRATCH/Pictures" && scripts/make-sample-copy.sh "$SCRATCH/Pictures"
   ```
   The copy includes `2024/big-shoot`, 40 photos, for anything that needs a folder bigger than one screen.
2. Build and start the debug binary in the background, and note its pid:
   ```bash
   swift build && CULLICH_PICTURES="$SCRATCH/Pictures" CULLICH_NO_ACTIVATE=1 "$(swift build --show-bin-path)/Cullich" >/dev/null 2>&1 &
   ```
   `CULLICH_NO_ACTIVATE` keeps the window from jumping in front of Jan's work.
   Start it yourself rather than with `scripts/run-sample.sh`, so you know its pid and it uses your scratchpad copy. The bare binary writes its preferences to a separate `Cullich` domain, not Jan's real `local.cullich`.
3. Wait about 3 seconds, then screenshot just its window, covered or not, and look at the PNG with Read:
   ```bash
   swift scripts/screenshot-window.swift <pid> "$SCRATCH/shot.png"
   ```
4. Stop it with `kill <pid>`, and delete the debug preferences with `defaults delete Cullich`.

## Driving it

You can't press keys, click, pinch or drag: the terminal has Screen Recording permission but not Accessibility, so `osascript`/System Events and `screencapture -l` don't work.

To get the app into a state, add temporary hooks marked `// TEMP-DEBUG` to `AppModel`: environment variables that pick a folder, the view mode, a selection, the window size, `NSApp.appearance`, or call actions such as `toggleFavorite()` or `undo()`. Remove every `TEMP-DEBUG` line before committing.

Still untestable: real key presses, trackpad gestures, drag and drop, and Cmd+C (it would overwrite Jan's clipboard). Say so instead of claiming they work.
