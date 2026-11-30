---
name: run-app
description: Launch Cullich on a copy of the sample photos, take screenshots of its window and stop it again. Use to see a UI change working, or when asked to run or screenshot the app.
---

# Run the app and look at it

Jan keeps working while you test: other windows usually cover the app, and his own Cullich (`/Applications/Cullich.app`) is often open on his real `~/Pictures`. Never quit, drive or screenshot his instance, and never point the app at `~/Pictures`.

1. Copy the sample photos to the scratchpad, fresh for each test, since marking moves and tags files:
   ```bash
   SCRATCH=<the scratchpad directory from your system prompt>
   rm -rf "$SCRATCH/Pictures" && cp -R SamplePictures "$SCRATCH/Pictures"
   ```
   For a folder bigger than one screen, copy `$TMPDIR/*/Pictures/2024/big-shoot` from an earlier `scripts/run-sample.sh` run, or ask Jan to run it.
2. Build and start the debug binary in the background, and note its pid:
   ```bash
   swift build && CULLICH_PICTURES="$SCRATCH/Pictures" "$(swift build --show-bin-path)/Cullich" >/dev/null 2>&1 &
   ```
   Use the debug binary, not `scripts/run-sample.sh`: the app bundle writes its preferences to Jan's real `local.cullich` domain, while the bare binary writes to a separate `Cullich` domain.
3. Wait about 3 seconds, then screenshot just its window, covered or not, and look at the PNG with Read:
   ```bash
   swift scripts/screenshot-window.swift <pid> "$SCRATCH/shot.png"
   ```
4. Stop it with `kill <pid>`, and delete the debug preferences with `defaults delete Cullich`.

## Driving it

You can't press keys, click, pinch or drag: the terminal has Screen Recording permission but not Accessibility, so `osascript`/System Events and `screencapture -l` don't work.

To get the app into a state, add temporary hooks marked `// TEMP-DEBUG` to `AppModel`: environment variables that pick a folder, the view mode, a selection, the window size, `NSApp.appearance`, or call actions such as `toggleFavorite()` or `undo()`. Remove every `TEMP-DEBUG` line before committing.

Still untestable: real key presses, trackpad gestures, drag and drop, and Cmd+C (it would overwrite Jan's clipboard). Say so instead of claiming they work.
