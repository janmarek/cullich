# Cullich

A small native macOS app for **culling photos**. Browse the shoots in `~/Pictures`, flick through them fast, mark favorites and rejects, then copy or drag the good ones wherever they need to go.

![Cullich's single-photo view with the filmstrip](docs/screenshot.png)

It's not an editor and not a catalog. **All state lives in the filesystem**, so Finder sees exactly what the app does:

- **Favorite** = the Finder tag `Favorite` (Spotlight can find it too). The file's other tags are kept.
- **Reject** = the files are moved into a `_rejected/` folder next to them. Nothing is ever deleted; you empty `_rejected/` yourself in Finder.

## Why

Cameras that shoot RAW+JPG produce two files per photo (`DSCF1234.JPG` + `DSCF1234.RAF`). Finder shows them as two items and sorts them unreliably. Cullich groups them into one photo, sorts by capture time and keeps the grid stable while you work.

## Features

- Sidebar with the folder tree of `~/Pictures` (year folders newest first).
- Grid, compact grid and single-photo views, with a thumbnail size slider and optional grouping by day.
- JPG, HEIC and RAW (`RAF`, `CR2`, `CR3`, `NEF`, `ARW`, `DNG`, …) grouped by base name, with a type badge (`JPG+RAF`).
- In the single-photo view, RAWs are really rendered with Core Image, not shown via the camera's embedded preview (the grid uses the embedded preview, for speed). Press `R` to see the RAW instead of the JPG.
- Open in Editor (Cmd+E): opens the RAW, or the JPG if there's none, in its default app (e.g. Pixelmator Pro).
- Single-photo view at Cover (whole window) or Fit size on a blurred backdrop in the photo's colours, with a filmstrip, zoom up to 400 % (slider, pinch or `Z`), an EXIF info overlay, two-finger swipes between photos and ±5 photos preloaded.
- Filters: All / Favorites / Unmarked / Rejected.
- Undo and redo for every mark.
- Copy (Cmd+C) or drag photos to Finder, Messages, Mail, Slack and other apps.
- Liquid Glass UI; follows the system light or dark appearance.

## Keyboard

| Key | Action |
|---|---|
| ← → (↑ ↓ in the grid) | Move between photos |
| Space / Enter / Esc | Open the single-photo view / back to the grid |
| `P` or `.` | Toggle favorite |
| `X` | Toggle reject |
| `U` | Unmark |
| `R` | Show the RAW instead of the JPG |
| `Z` / `I` / `T` | Zoom (100 % ↔ Fit or Cover) / info / filmstrip |
| Cmd+C | Copy the selected photos |
| Cmd+E | Open in the default app (RAW, or the JPG) |
| Cmd+Z / Cmd+Shift+Z | Undo / redo |
| Cmd+↑ | Parent folder |
| Cmd+R | Reload the current folder |
| Shift+Cmd+R | Show in Finder |

## Requirements

- macOS 26 or later
- Xcode with Swift 6.2 or later (only to build it)

## Build and run

No Xcode project and no dependencies, just Swift Package Manager:

```sh
swift build                                 # debug build
swift test                                  # unit tests for CullichCore
scripts/build-app.sh && open build/Cullich.app
scripts/install.sh                          # build and copy to /Applications
```

The app isn't sandboxed. macOS asks once for access to `~/Pictures`.

### Trying it safely

```sh
scripts/run-sample.sh
```

This opens the app on a fresh temporary copy of `SamplePictures/` instead of `~/Pictures`, so you can favorite and reject freely. It runs the bare debug binary rather than the app bundle, so its Dock icon is the generic one instead of the orange hat, and it keeps its own settings. The sample JPGs are the author's own photos (not CC0) and the RAWs are CC0; see [SamplePictures/CREDITS.md](SamplePictures/CREDITS.md).

## Project layout

```
Sources/CullichCore/   scanning, grouping, capture dates, tags and moves (no UI, unit-tested)
Sources/CullichUI/     the SwiftUI views and app model (a library, so Xcode previews work)
Sources/Cullich/       the app's entry point (`@main`)
Tests/                 unit tests
scripts/               build, install, sample run and icon scripts
Resources/             Info.plist and app icon
SamplePictures/        test photos
```

All file operations (tagging and moving) live in `Sources/CullichCore/FileOperations.swift`. A photo's files always move together, and a move that fails halfway is rolled back. Nothing is ever overwritten: name collisions get a suffix like `DSCF1234 (2).JPG`.
