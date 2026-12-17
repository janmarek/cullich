# Cullich

A small native macOS app for **culling photos**: browse folders of shoots in `~/Pictures`, flick through the photos fast, mark favorites and rejects, then copy or drag the good ones wherever they need to go. It's not an editor and not a catalog. **All state lives in the filesystem**, so Finder sees the same thing the app does.

Built for one user (Jan), on their own Mac. **Keep it as simple as possible.** Build only what's in this file, choose the simplest solution that works, and put anything extra under "Later ideas" instead of building it.

## The problem it solves

The camera shoots RAW+JPG, so every photo is two files: `DSCF1234.JPG` + `DSCF1234.RAF` (Fujifilm, current), or `IMG_1234.JPG` + `IMG_1234.CR2` (Canon, older). Finder shows them as two items, sorts them unreliably, and loses its layout when you resize the window. Lightroom handled this well, but it costs a subscription.

## Photos folder

- The app shows **only `~/Pictures`**. There are no other roots, no external drives and no "Open folder" dialog in v1.
- What's in `~/Pictures` today (Nov 2026): about 13,000 photos in about 16,000 files (jpg about 11k, raf 2.1k, jpeg 1.6k, cr2 950, heic 590, a few mov/mp4/png). They're organised as **year folders → event folders** (`2025/5-viden`, `2022/22-05-berlin`), plus a few other folders (`analog 2021`, `lumia`, `saal`, `Desktop`) and a few loose photos at the root. Most photos sit 2 levels deep, and some go 3 levels deep.
- **Skip packages.** `Photos Library.photoslibrary` lives here and must be neither shown nor scanned. Skip anything where `URLResourceKey.isPackageKey` is true. Also skip hidden files and `_rejected/` folders.

## Core concepts

### Photo = group of files
- Group files in the same folder by **base name, matched case-insensitively**. One group = one photo in the UI.
  - Preview formats: `jpg`, `jpeg`, `heic`, `heif`. HEIC behaves exactly like JPG.
  - RAW formats of all well-known brands: `raf`, `cr2`, `cr3`, `nef`, `arw`, `orf`, `rw2`, `dng`, `pef` and more (the full list is `PhotoFormats.raw`). Jan's cameras use `raf` and `cr2`.
  - Everything else is ignored.
- A group is **JPG**, **RAW** or **JPG+RAW**. Show this as a small badge with the real extension (`JPG`, `RAF`, `JPG+RAF`, `HEIC`).

### Favorite = Finder tag `Favorite`
- Favoriting adds the Finder tag `Favorite` to **every file in the group**, and unfavoriting removes it. Finder shows the tag, and Spotlight can find it.
- Read and write tags with `URLResourceValues.tagNames`. That's enough; a tag colour isn't needed (Jan can give the tag a colour in Finder settings if wanted).
- **Always keep the file's other tags.** Add or remove only `Favorite`.

### Reject = move to `_rejected/`
- Rejecting **immediately moves every file in the group** into `<folder>/_rejected/`, creating the folder if needed. Rejecting also removes the Favorite tag.
- The app shows the folder's photos and its `_rejected/` photos **together in one sorted list**. Rejected photos stay in place, dimmed with a reject badge, so the grid doesn't jump. The single-photo view shows a rejected photo like any other (its reject button is filled; the filmstrip dims it like the grid).
- Un-rejecting moves the files back.
- If a name collides, add a suffix (`DSCF1234 (2).JPG`). **Never overwrite.**
- Jan empties `_rejected/` manually in Finder.

### App-local state
- Use `UserDefaults` for the last selected folder and photo, thumbnail size, filmstrip size, grid or compact mode, filter, date grouping, Fit or Cover, and whether the info overlay and the filmstrip are shown.
- **Nothing app-specific is written into photo folders.**

## Hard safety rules

1. **Never delete files.** No `removeItem` on anything in `~/Pictures`, ever.
2. **Never modify image file contents.** The only changes to photo files are the `Favorite` tag and moves in or out of `_rejected/`.
3. A group always moves together. If a move fails halfway, move the already-moved files back and show an error.
4. Favorite and reject can be undone with Cmd+Z.
5. File operations (tagging, moving) live in one small, unit-tested file in `CullichCore`.

## User interface

Native, modern macOS:
- Use **Liquid Glass** for floating chrome: the standard toolbar, the footer, the filmstrip and the info overlay (`.glassEffect()`, `.buttonStyle(.glass)`). Never put photos behind glass, except in the single-photo view (Cover size, zoom, and the blurred backdrop).
- **Appearance follows the system** (light or dark). Use semantic system colours only.

### Folder view (default)
A folder has three **view modes**: **Grid**, **Compact** (switched with a button in the toolbar) and **Photo** (the single-photo view below, opened from the grid and left with its back button).

- `NavigationSplitView`:
  - **Sidebar**: the folder tree of `~/Pictures`. At the root, year folders come **newest first**, then the other folders A–Z. Inside a folder, children are sorted A–Z naturally (`1-1`, `4-velikonoce-svetr`, `5-viden`). Selecting a folder shows its photos.
  - **Main area**: a grid of thumbnails. Each shows its file name (base name, truncated in the middle), its type badge, a favorite **heart** when tagged (gray like the name, not red), and dimming plus a badge when rejected. The row sits under the photo, never on top of it.
    - **Compact** mode: square crops, tightly packed, no name row; only the heart or reject mark, small and white in the corner over the photo (like Photos).
    - A folder's subfolders (never `_rejected/`) show as tiles **before** its photos, like Finder; double-click one to open it. If a folder has no photos of its own (e.g. a year folder), it shows only the tiles.
  - **Footer (glass)**: counts on the left (`480 photos · 32 ♥ · 51 rejected`) and a **thumbnail size slider** on the right. Pinching the grid on the trackpad and ⌘+ / ⌘− do the same.
- **Toolbar** (labels are icons with tooltips), laid out the same in every view mode: on the right **one view pill**: the shared filter, then the current mode's options (Grid and Compact: Compact and group by day; Photo: Fit or Cover); after it **an actions pill** with Favorite, Reject and Share (the native share menu, with the displayed files of the selection). (Liquid Glass has no separator inside a pill.)
  - Favorite (`heart`) and Reject (`x.square`) buttons, like Photos, in every view mode: they act like `P` and `X` on the selection, and their icon is filled (`heart.fill`, `x.square.fill`) when every selected photo has that mark, so clicking removes it.
  - Compact button, like Photos' square crops button: switches between Grid and Compact. Not highlighted; its arrows show the current look (`rectangle.arrowtriangle.2.outward` in Grid, `…inward` in Compact).
  - Filter: one icon that opens a popover with an arrow, like Share's (while a filter is on, white lines in a filled accent circle): menu-like rows *All Photos* / *Favorites* / *Unmarked* / *Rejected* with the marks' icons (heart, `x.square`) and a checkmark, no title; also in Photo mode. *All* shows rejected photos dimmed. When a marked photo stops matching the filter, it disappears and the next photo is selected.
  - Group by day toggle. Day sections have headers like "Saturday 14 November 2026 · 212 photos".
  - Show RAW (`R`, in the View menu, not in the toolbar), also in Photo mode. It applies everywhere (grid, filmstrip, photo, copy, drag) until switched off; not persisted. The photo view's subtitle shows `RAF shown` while the RAW is shown.
- Picking another folder in the sidebar while in Photo mode stays in Photo mode (sidebar and toolbar stay as they are) and shows that folder's first photo; a folder without photos of its own goes back to the grid.
- **Selection**: click, Cmd+click, Shift+click, Cmd+A. Favorite, reject, copy and drag act on the whole selection. Opening a folder selects its first photo once the photos are sorted by date, and Cmd+click never removes the last selected photo, so a folder with photos always has one selected. (At launch, the last selected photo is restored.)
- Resizing the window or thumbnails **never** changes the order and keeps the selected photo in view.

### Single-photo view
The *Photo* view mode. Open it with Space, Enter or double-click. It's meant for full screen (Cmd+Ctrl+F) and works in a window too. It shows the current photo. Opening it selects just that photo; Cmd+click and Shift+click in the filmstrip select more (all highlighted), and marking, copy and dragging from the filmstrip act on the whole selection.
- Behind the photo, the whole window shows a **heavily blurred copy of it**, toned towards the window background colour (darker in dark mode, lighter in light mode), so the surroundings share the photo's colours instead of contrasting with it. The sidebar hides when it opens (the sidebar button still shows it). Toolbar: on the left, after the sidebar button, a back button (`<`, its own glass pill, back to the grid like Esc) and the title pill; on the right the view pill (the shared filter, then the Fit/Cover button (see Size); Info and Filmstrip are only in the View menu) and the actions pill with Favorite, Reject and Share. No full-screen button: the green window button is enough. Toolbar labels are icons only, with no Icon/Text customisation menu. The title is the photo's name with `123 / 480` as the subtitle, plus the type badge (`JPG+RAF`); it sits on one line in a glass pill on the left of the toolbar (the same height as the other pills), since plain text can't be read over a Cover photo.
- **Filmstrip along the bottom (glass)**, floating at the bottom of the window. A fitted photo sits between the toolbar and the filmstrip, never under them: a row of square thumbnails (96 pt by default) with the selected ones highlighted and the current one kept centred as you move (arrows, swipes). Click to jump: a thumbnail that is fully in view stays where it is, one cut off at the edge is centred; Cmd+click and Shift+click select more. Drag the top edge of the bar to make the thumbnails bigger or smaller (48–240 pt, remembered). `T` hides or shows it.
- **Swipe**: a two-finger swipe left or right on the trackpad (over a photo that isn't zoomed) goes to the next or previous photo, one photo per swipe.
- **Size**: a photo that isn't zoomed is shown at **Cover** size (the whole photo in the whole window, under the glass toolbar and filmstrip; the default) or **Fit** size (the whole photo between the toolbar and the filmstrip). The Fit/Cover button in the toolbar switches between them, like the grid's Compact button and with the same icons (`…outward` in Fit, `…inward` in Cover); while zoomed, it goes back to the Fit or Cover size. Fit or Cover is remembered (`UserDefaults`); the zoom resets on every photo.
- **Zoom**: pinching on the trackpad (around the fingers), Zoom In / Zoom Out (⌘+ / ⌘−, steps of ×1.25 around the middle, up to 400%) or `Z` (100%, where the mouse is; at 100% = back to Fit or Cover) zooms in; while zoomed, neither Fit nor Cover is selected. Picking Fit or Cover, or zooming back down to it, ends the zoom. Pan with a two-finger scroll or a drag; every edge of the photo can be panned into clear view. While zoomed, the level (`137%`) shows in a small glass bubble in the bottom-right corner, above the filmstrip. A zoomed photo fills the whole window, running under the glass toolbar (which has no background in this view) and the filmstrip.
- **View menu**: the Filter submenu and Show RAW (`R`); a *Folder View* section (Compact, Group by Day; disabled in Photo mode); Zoom In (⌘+) and Zoom Out (⌘−), which change the thumbnail size in the grid (steps of ×1.25) and zoom the photo in Photo mode; then a *Photo View* section (disabled in the grid) with a Size submenu (Fit, Cover, then Actual Size (`Z`)), Show Info (`I`) and Show Filmstrip (`T`). These menu items are what handle `Z`, `I`, `T` and `R`.
- **Info overlay** (`I`): file names, capture date and time, camera, shutter speed, aperture, ISO and focal length.
- Space or Esc goes back to the grid (or compact grid) with the current photo selected.

### Keyboard

| Key | Action |
|---|---|
| ← → (↑ ↓ in the grid) | move between photos |
| Space / Enter / Esc | open the single-photo view / back to the grid |
| `P` or `.` | **toggle** favorite (`.` matches Apple Photos) |
| `X` | **toggle** reject (moves to `_rejected/`; pressing again moves back) |
| `U` | unmark (no favorite, not rejected) |
| `R` | show the RAW instead of the JPG for a JPG+RAW photo, and back |
| `Z` / `I` / `T` | zoom (100% ↔ Fit or Cover) / info / filmstrip |
| Cmd++ / Cmd+− | zoom in / out (thumbnail size in the grid) |
| Cmd+C | copy the selected photos |
| Cmd+E | open in editor (see below) |
| Cmd+Z / Cmd+Shift+Z | undo / redo |
| Cmd+↑ | go to the parent folder, like Finder (stops at `~/Pictures`) |
| Shift+Cmd+R | show the selected photos (all their files) in Finder, or the folder when nothing is selected |

- No auto-advance: marking never moves to another photo (press `P` then →).

### Copy & drag
- **Show in Finder**: Shift+Cmd+R, or right-click a photo (grid, filmstrip, single photo) or a sidebar folder.
- **Open in Editor**: Cmd+E, or right-click a photo (grid, filmstrip, single photo). Opens the RAW (or the JPG when there's no RAW) in the app macOS associates with that file type, whatever `R` shows. Jan sets Pixelmator Pro as the default app for RAWs in Finder (Get Info → Open with → Change All).
- **Cmd+C** puts the selected photos on the pasteboard as **file URLs** (`NSPasteboard.writeObjects([NSURL])`), so pasting works in Finder, Messages, Mail and Slack.
- **Drag** from the grid, the filmstrip or the single-photo view to Finder and other apps, including several photos at once.
- Both take the **displayed file**: the JPG by default, or the RAW when `R` is switched on.

## Display

- **Show the JPG** (or HEIC) by default. RAW-only photos show the RAW.
- In the **single-photo view**, RAWs are **really rendered** with `CIRAWFilter` at default settings (scaled inside the filter to the displayed size). The camera's embedded preview has the camera's picture style (film simulation) baked in, so it looks just like the JPG. If Core Image can't render a RAW, fall back to ImageIO.
- **Grid, compact grid and filmstrip** thumbnails of RAWs use the camera's **embedded preview** (ImageIO), because rendering is too slow for a grid.
  - Speed check (Nov 2026, 26 MP RAF): rendering ≈ 150 ms per thumbnail and ≈ 270 ms at screen size (hidden by the ±3 preload); the embedded preview ≈ 25–40 ms per thumbnail.
- Respect EXIF orientation (`kCGImageSourceCreateThumbnailWithTransform`).

## Ordering by capture time

Sort by when the photo was taken. For each group, read the JPG first, then the RAW:
1. EXIF `DateTimeOriginal` + `SubsecTimeOriginal`
2. EXIF `DateTimeDigitized`
3. The file's creation date

Ties: natural sort of the file name (`DSCF9` before `DSCF10`).

Read metadata with `CGImageSourceCopyPropertiesAtIndex`, which reads only the header. Do it in parallel off the main thread. The grid can show up sorted by name first and re-sort **once** when all dates are read, so it never shuffles photo by photo.

## Performance

Use ImageIO for everything image-related, except rendering RAWs (`CIRAWFilter`). Thumbnails come from `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceThumbnailMaxPixelSize`, sized to what's displayed.
- **Single-photo view**: decode at screen size, never full resolution. Keep **3 previous and 3 next** photos preloaded. When a photo is preloaded, → must show it instantly.
- Cache with `NSCache`, one for thumbnails and one for screen-size images.
- All decoding and file work happens off the main thread. The UI never freezes.
- Start with SwiftUI `LazyVGrid`. Switch to an AppKit `NSCollectionView` only if scrolling a 1,000+ photo folder is visibly slow.
  - Speed check (Nov 2026): the biggest folder has 550 files (421 photos). Folder tree 150 ms, listing < 30 ms, all EXIF dates ≈ 110 ms. A 26 MP Fuji JPG takes ≈ 100–120 ms to thumbnail (subsampling doesn't help) and ≈ 190–280 ms at screen size, hidden by the ±3 preload. `LazyVGrid` stays.
- Square crops (compact grid, filmstrip) decode thumbnails 1.5× the cell size, so 3:2 photos aren't upscaled.
- No folder watching. If files changed in Finder, Cmd+R reloads the current folder.

## Tech stack and project layout

- Swift 6, SwiftUI first, with AppKit only where SwiftUI can't do it (pasteboard, maybe zoom or key handling). The machine runs **macOS 27, Xcode 27.2 and Swift 6.4**: target macOS 26+, with no backwards compatibility.
- **Swift Package Manager, no `.xcodeproj`**. Everything builds from the terminal.
- No third-party dependencies.

```
cullich/
  Package.swift
  Sources/
    CullichCore/      # scanning, grouping, dates, tags, moves — no UI, unit-tested
    CullichUI/        # SwiftUI views and the app model; a library, because Xcode previews don't work in an executable target
    Cullich/          # the app's `@main` entry point only
  Tests/
    CullichCoreTests/
  scripts/
    check.sh          # safety scan, build, tests, format lint; also the Claude Code Stop hook (`--hook`)
    pre-commit.sh     # git pre-commit hook: swift format the staged .swift files
    screenshot-window.swift  # PNG of one app window by pid, for Claude's UI checks (skill `run-app`)
    build-app.sh      # swift build -c release → build/Cullich.app (Info.plist, icon via `actool`, ad-hoc sign `codesign -s -`)
    run-sample.sh     # build, then run the bare debug binary on a temporary copy of SamplePictures/
    make-sample-copy.sh  # that copy, plus 2024/big-shoot; also used by the Xcode Cullich scheme
    install.sh        # build, then copy the app to /Applications
  Resources/
    Info.plist
    AppIcon.icon      # Icon Composer file (orange gradient, white knitted kulich hat); edit it in Icon Composer
  SamplePictures/     # test photos (Jan's own JPGs, CC0 RAWs), see CREDITS.md
```

- Not sandboxed. macOS asks once for access to `~/Pictures`, and that's fine.

## Development workflow

- `swift build`, `swift test`, then `scripts/build-app.sh && open build/Cullich.app`.
- `scripts/check.sh` runs a safety scan (no deleting or writing files in `Sources/`, moves and tags only in `FileOperations.swift`), the build, the tests and `swift format lint`. Claude Code's Stop hook runs it whenever the tree has uncommitted changes, and a PostToolUse hook formats each edited `.swift` file (`.claude/settings.json`). Formatting is `swift format` from the toolchain, configured in `.swift-format` (4 spaces, 120 columns); format everything with `swift format -i -r Sources Tests`.- Xcode: `xed .` opens the package (no `.xcodeproj` needed). The shared Cullich scheme (`.swiftpm/xcode/xcshareddata/xcschemes/Cullich.xcscheme`, the only tracked file in `.swiftpm/`) runs the app on a fresh sample copy in `/private/tmp/cullich-xcode/Pictures`; untick `CULLICH_PICTURES` under Edit Scheme → Run → Arguments to run it on `~/Pictures`. `Sources/CullichUI/ThumbnailPreviews.swift` has a SwiftUI preview of every kind of grid cell, built from `SamplePictures/` with marks set in memory only (Editor → Canvas, ⌥⌘↩).
- Unit-test `CullichCore`:
  - grouping (case differences, RAW-only, JPG-only, names with dots)
  - merging the folder with `_rejected/`
  - date order and tiebreaks
  - adding and removing the tag while **keeping other tags**
  - reject and un-reject, name collisions, rollback on failure
- Generate test JPEGs with `CGImageDestination` in temporary folders. Use stand-in files for RAWs; grouping doesn't need real RAW data.
- Real photos in `~/Pictures` may be used **read-only** (scanning, dates, thumbnails, speed). **Never tag, move or reject anything in `~/Pictures` during development.**
- `SamplePictures/` holds a few test photos laid out like `~/Pictures` (Jan's own landscape JPGs, scaled down to 2400 px, and CC0 RAWs; see its `CREDITS.md`), including a folder with both photos and a subfolder, a real JPG+RAF pair and a RAW-only CR2. `scripts/run-sample.sh` opens the app on a fresh temporary copy of it (via the `CULLICH_PICTURES` environment variable, for development only) and generates `2024/big-shoot` (40 photos, from APFS clones) in that copy; use that to try marking and scrolling. Tests may read `SamplePictures/` but never change it. A sample run is the bare debug binary, not the app bundle: its generic Dock icon can't be mistaken for the real app, and its settings go to a separate `Cullich` defaults domain instead of the real app's `local.cullich`.
- Before saying something works: build it, run the tests, and launch the app.
- Keep the code plain and readable. Add comments sparingly.
- Initialise a git repository at the start. Make one commit per milestone, as soon as it's built, tested and launched. Fixes to a milestone that isn't committed yet go into that milestone's commit.

## Milestones

1. ✅ **Browse**: package and app bundle, the sidebar tree of `~/Pictures`, grouping, a grid with badges sorted by capture date, the size slider, day grouping.
2. ✅ **Single-photo view**: display, arrows, preloading ±5, the filmstrip, zoom, info, full screen.
3. ✅ **Marking**: favorite (`P` / `.`), reject (`X`), `U`, filters, counts, undo, multi-selection, view modes (grid / compact / photo).
4. ✅ **Copy & drag**, and the `R` toggle.
5. ✅ **Polish**: the Liquid Glass pass and a speed check on the biggest folders.

## Later ideas (don't build until asked)

- External drives and SD cards (tags behave differently on exFAT), plus an "Open folder…" dialog.
- Copying all files of a group (JPG + RAW) with Option+Cmd+C or Option-drag.
- Live folder watching instead of Cmd+R.
- Compare view for burst sequences, and burst stacking.
- Hints for closed eyes and blur using Apple Vision.
- Star ratings.
