# Cullich

A small native macOS app for culling photos. It browses the shoots in `~/Pictures`, groups each RAW+JPG pair into one photo, and lets Jan mark favorites and rejects, then copy or drag the good ones elsewhere. It's not an editor and not a catalog. **All state lives in the filesystem**, so Finder sees the same thing the app does.

Built for one user, Jan, on their own Mac. **Keep it as simple as possible.** Build only what's asked, and choose the simplest solution that works.

## Photos folder

- The app shows **only `~/Pictures`**.
- Skip packages (`URLResourceKey.isPackageKey`, e.g. `Photos Library.photoslibrary`), hidden files and `_rejected/` folders. Packages are neither shown nor scanned.

## Filesystem model

- **Photo = group of files**: the files in one folder with the same base name, matched case-insensitively (`DSCF1234.JPG` + `DSCF1234.RAF`). Preview formats are `jpg`, `jpeg`, `heic` and `heif`; RAW formats are listed in `PhotoFormats.raw`. Everything else is ignored.
- **Favorite = the Finder tag `Favorite`** on every file of the group, read and written with `URLResourceValues.tagNames`. Add or remove only `Favorite`; always keep the file's other tags.
- **Reject = move** every file of the group into `<folder>/_rejected/`, creating it if needed. Rejecting also removes the Favorite tag. Un-rejecting moves the files back. On a name collision, add a suffix (`DSCF1234 (2).JPG`); **never overwrite**. Jan empties `_rejected/` in Finder.
- App settings go in `UserDefaults` only. **Nothing app-specific is ever written into photo folders.**

## Hard safety rules

1. **Never delete files.** No `removeItem` on anything in `~/Pictures`, ever.
2. **Never modify image file contents.** The only changes to photo files are the `Favorite` tag and moves in or out of `_rejected/`.
3. A group always moves together. If a move fails halfway, move the already-moved files back and show an error.
4. Favorite and reject can be undone with Cmd+Z.
5. File operations (tagging, moving) live in one small, unit-tested file in `CullichCore`: `FileOperations.swift`.

## Tech stack and project layout

- Swift 6, SwiftUI first, AppKit only where SwiftUI can't do it. The machine runs macOS 27, Xcode 27.2 and Swift 6.4; the target is macOS 26+, with no backwards compatibility.
- Swift Package Manager, **no `.xcodeproj`**. Everything builds from the terminal. No third-party dependencies. Not sandboxed (macOS asks once for access to `~/Pictures`).

```
cullich/
  Package.swift
  Sources/
    CullichCore/      # scanning, grouping, dates, tags, moves; no UI, unit-tested
    CullichUI/        # SwiftUI views and the app model; a library, because Xcode previews don't work in an executable target
    Cullich/          # the app's `@main` entry point only
  Tests/
    CullichCoreTests/
  scripts/
    check.sh          # safety scan, build, tests, format lint; also the Claude Code Stop hook (`--hook`)
    pre-commit.sh     # git pre-commit hook: swift format the staged .swift files
    screenshot-window.swift  # PNG of one app window by pid, for Claude's UI checks (skill `run-app`)
    build-app.sh      # release build → build/Cullich.app (Info.plist, icon via `actool`, ad-hoc signed)
    run-sample.sh     # build, then run the bare debug binary on a temporary copy of SamplePictures/
    make-sample-copy.sh  # that copy, plus 2024/big-shoot; also used by the Xcode Cullich scheme
    install.sh        # build, then copy the app to /Applications
  Resources/
    Info.plist
    AppIcon.icon      # Icon Composer file; edit it in Icon Composer
  SamplePictures/     # test photos (Jan's own JPGs, CC0 RAWs), see CREDITS.md
  docs/screenshot.png # used by README.md
  .claude/            # settings.json (hooks), hooks/format-swift.sh, skills/run-app
```

## Development workflow

- `swift build`, `swift test`, then `scripts/build-app.sh && open build/Cullich.app`.
- `scripts/check.sh` runs a safety scan (no deleting or writing files in `Sources/`; moves and tags only in `FileOperations.swift`), the build, the tests and `swift format lint`. It is also Claude Code's Stop hook, run whenever the tree has uncommitted changes. A PostToolUse hook formats each edited `.swift` file. Formatting is `swift format` from the toolchain, configured in `.swift-format`; format everything with `swift format -i -r Sources Tests`.
- Xcode: `xed .` opens the package. The shared Cullich scheme (`.swiftpm/xcode/xcshareddata/xcschemes/Cullich.xcscheme`, the only tracked file in `.swiftpm/`) runs the app on a fresh sample copy in `/private/tmp/cullich-xcode/Pictures`; untick `CULLICH_PICTURES` under Edit Scheme → Run → Arguments to run it on `~/Pictures`. `ThumbnailPreviews.swift` has SwiftUI previews of the grid cells.
- `SamplePictures/` is laid out like `~/Pictures`. `scripts/run-sample.sh` opens the app on a fresh temporary copy of it (via `CULLICH_PICTURES`, for development only) with `2024/big-shoot` added; use it to try marking and scrolling. Tests may read `SamplePictures/` but never change it. A sample run keeps its settings in a separate `Cullich` defaults domain, apart from the real app's `local.cullich`.
- `CullichCore`'s unit tests must cover: grouping (case differences, RAW-only, JPG-only, names with dots); merging a folder with its `_rejected/`; date order and tiebreaks; adding and removing the tag while keeping other tags; reject and un-reject, name collisions, rollback on failure. Tests generate JPEGs with `CGImageDestination` in temporary folders and use stand-in files for RAWs.
- Real photos in `~/Pictures` may be read (scanning, dates, thumbnails, speed), but **never tag, move or reject anything in `~/Pictures` during development.**
- Comment only where the code would mislead without one. Don't describe what the code does or how a workaround came about.
- If something can't be done cleanly the standard way, say so instead of building a workaround.
- Before saying something works: build it, run the tests, and launch the app.
- One commit per change, once it's built, tested and launched.

## Performance decisions

Measured in Nov 2026; don't undo these without measuring again.
- ImageIO for everything image-related, except RAWs in the single-photo view, which are rendered with `CIRAWFilter` (falling back to ImageIO).
- Grid and filmstrip thumbnails of RAWs use the camera's embedded preview: about 30 ms per thumbnail, against about 150 ms to render (26 MP RAF).
- Decode at thumbnail or screen size. The single-photo view preloads 3 photos either side at screen size; only the current photo is decoded at full resolution (after 300 ms), for zooming.
- `LazyVGrid` stays: the biggest folder (421 photos) scrolls fine.
- All decoding and file work happens off the main thread.
