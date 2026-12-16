import AppKit  // NSEvent.modifierFlags
import CullichCore
import SwiftUI

/// The thumbnail grid of the selected folder, optionally split into day sections.
/// Two looks: `.grid` (whole photos with a name row underneath) and `.compact` (square crops, tight).
struct PhotoGridView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    @FocusState private var isFocused: Bool
    @State private var width: CGFloat = 0
    /// The thumbnail size when the current pinch began.
    @State private var pinchStartSize: Double?

    private var isCompact: Bool { model.viewMode == .compact }
    private var spacing: CGFloat { isCompact ? 2 : 8 }
    private var padding: CGFloat { isCompact ? 2 : 16 }

    /// We pick the column count ourselves (instead of GridItem.adaptive) so arrow keys know the row length.
    private var columns: Int {
        let available = width - 2 * padding
        return max(1, Int((available + spacing) / (model.thumbnailSize + spacing)))
    }

    private var cellWidth: CGFloat {
        let available = width - 2 * padding - spacing * CGFloat(columns - 1)
        return max(available / CGFloat(columns), 1)
    }

    /// Square crops need the photo's short side to cover the cell, so a 3:2 photo is decoded
    /// 1.5× bigger; otherwise it would be stretched up and look soft.
    private var thumbnailPixelSize: Int {
        ThumbnailStore.pixelSize(forPoints: cellWidth * (isCompact ? 1.5 : 1), scale: displayScale)
    }

    var body: some View {
        // ScrollViewReader gives us `proxy.scrollTo(id)` for keeping the selection in view.
        ScrollViewReader { proxy in
            ScrollView {
                // Subfolders first (like Finder), then the photos.
                if let folder = model.selectedFolder, !folder.children.isEmpty {
                    FolderTiles(folder: folder)
                        .padding([.horizontal, .top], 16)
                    Divider()
                        .padding(.horizontal, 16)
                }
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: columns),
                    alignment: .leading, spacing: spacing
                ) {
                    ForEach(model.sections) { section in
                        Section {
                            // By value: inside the drag container, a changed photo with the same id stayed stale.
                            ForEach(section.photos, id: \.self) { photo in
                                let url = model.displayURL(for: photo)
                                ThumbnailCell(
                                    photo: photo,
                                    url: url,
                                    pixelSize: thumbnailPixelSize,
                                    isSelected: model.selectedIDs.contains(photo.id),
                                    isCompact: isCompact
                                )
                                .id(photo.id)
                                // Drag to Finder or other apps; with several selected, they all go.
                                .draggable(containerItemID: url)
                                .contextMenu {
                                    Button("Open in Editor") { model.openInEditor(model.contextTargets(photo)) }
                                    Button("Show in Finder") { model.showInFinder(model.contextTargets(photo)) }
                                }
                                .onTapGesture {
                                    // SwiftUI taps don't carry modifier keys; AppKit knows which are held.
                                    let flags = NSEvent.modifierFlags
                                    model.click(
                                        photo.id,
                                        kind: flags.contains(.command)
                                            ? .toggle
                                            : flags.contains(.shift) ? .range : .plain)
                                    isFocused = true
                                }
                                // `simultaneous` so the single click above still selects instantly
                                // instead of waiting to see whether a second click follows.
                                .simultaneousGesture(
                                    TapGesture(count: 2).onEnded {
                                        model.select(photo.id)
                                        model.openPhoto()
                                    })
                            }
                        } header: {
                            if let title = section.title {
                                Text(title)
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.top, 12)
                                    .padding(.horizontal, isCompact ? 8 : 0)
                            }
                        }
                    }
                }
                .padding(padding)
                // What a drag carries: the displayed files (JPG, or RAW with R) as file URLs.
                .dragContainer(for: URL.self, itemID: \.self) { urls in urls }
                .dragContainerSelection(model.targetPhotos.map { model.displayURL(for: $0) })
            }
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                width = $0
            }
            // Pinching on the trackpad does the same as the size slider in the footer.
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        let start = pinchStartSize ?? model.thumbnailSize
                        pinchStartSize = start
                        let range = AppModel.thumbnailSizes
                        model.thumbnailSize = min(max(start * value.magnification, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in pinchStartSize = nil }
            )
            // Make the grid take keyboard focus so it receives arrow keys.
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                guard !press.modifiers.contains(.command) else { return .ignored }  // Cmd+↑ = menu
                let direction: GridNavigation.Direction =
                    switch press.key {
                    case .leftArrow: .left
                    case .rightArrow: .right
                    case .upArrow: .up
                    default: .down
                    }
                model.moveSelection(direction, columns: columns)
                return .handled
            }
            .onKeyPress(keys: [.space, .return]) { _ in
                model.openPhoto()
                return .handled
            }
            .onKeyPress { press in model.handleMarkKey(press) ? .handled : .ignored }
            .onAppear {
                isFocused = true
                // Also when coming back from the single-photo view: show the photo you were on.
                scrollToSelection(proxy, anchor: .center)
            }
            // Arrow keys or clicks: scroll only as much as needed.
            .onChange(of: model.selectedPhotoID) { scrollToSelection(proxy, anchor: nil) }
            // Resizing the window/thumbnails or re-sorting: keep the selected photo in view.
            .onChange(of: columns) { scrollToSelection(proxy, anchor: .center) }
            .onChange(of: model.thumbnailSize) { scrollToSelection(proxy, anchor: .center) }
            .onChange(of: model.orderVersion) { scrollToSelection(proxy, anchor: .center) }
            .onChange(of: model.groupByDay) { scrollToSelection(proxy, anchor: .center) }
            .onChange(of: model.viewMode) { scrollToSelection(proxy, anchor: .center) }
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy, anchor: UnitPoint?) {
        guard let id = model.selectedPhotoID else { return }
        proxy.scrollTo(id, anchor: anchor)
    }
}

/// One photo. In the normal grid, the whole photo with a row underneath for the name, marks and
/// type badge (nothing on top of the photo). In compact mode, a square crop with only the marks.
struct ThumbnailCell: View {
    let photo: PhotoGroup
    /// The file to show (the JPG, or the RAW with R).
    let url: URL
    let pixelSize: Int
    let isSelected: Bool
    let isCompact: Bool

    /// The last decoded image. Kept while a bigger one loads, so resizing doesn't flash.
    @State private var image: CGImage?

    var body: some View {
        Group {
            if isCompact { compactBody } else { normalBody }
        }
        .contentShape(.rect)
        .help(photo.files.map(\.lastPathComponent).joined(separator: ", "))
        // `.task(id:)` runs when the cell appears or the id changes, and is cancelled when it scrolls away.
        .task(id: "\(pixelSize)|\(url.path)") {
            image = await ThumbnailStore.shared.thumbnail(for: url, pixelSize: pixelSize)
        }
    }

    private var normalBody: some View {
        VStack(spacing: 4) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay { thumbnail(fill: false) }
            HStack(spacing: 5) {
                Text(photo.baseName)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                MarkIcon(photo: photo)
                Text(photo.badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .background(.quaternary, in: .rect(cornerRadius: 3))
                    .fixedSize()  // the name truncates first, the badge never does
            }
            .font(.callout)  // the name and the mark; the badge keeps its own small font
            .lineLimit(1)
        }
        .padding(6)
        .background(isSelected ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 8))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 2)
            }
        }
    }

    private var compactBody: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { thumbnail(fill: true) }
            .clipped()
            // Like Photos: a small white mark in the corner, with a shadow so it reads on any photo.
            .overlay(alignment: .bottomLeading) {
                MarkIcon(photo: photo, onPhoto: true)
                    .font(.system(size: 15, weight: .semibold))
                    .padding(8)
            }
            .overlay {
                if isSelected {
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 3)
                }
            }
    }

    @ViewBuilder
    private func thumbnail(fill: Bool) -> some View {
        // Check the cache synchronously too, so recycled cells show their image on the first frame.
        if let shown = ThumbnailStore.shared.cached(url, pixelSize: pixelSize) ?? image {
            Image(decorative: shown, scale: 1)
                .resizable()
                .aspectRatio(contentMode: fill ? .fill : .fit)
                .opacity(photo.isRejected ? 0.35 : 1)
        } else {
            Rectangle().fill(.quaternary)
        }
    }
}

/// A heart for favorites (gray like the name row), a red cross for rejected; nothing for unmarked photos.
struct MarkIcon: View {
    let photo: PhotoGroup
    /// Drawn over a photo: white with a shadow instead of coloured.
    var onPhoto = false

    var body: some View {
        switch photo.mark {
        case .favorite:
            Image(systemName: "heart.fill")
                .foregroundStyle(onPhoto ? .white : .secondary)
                .shadow(color: .black.opacity(onPhoto ? 0.5 : 0), radius: 2)
        case .rejected:
            Image(systemName: "xmark.square.fill")
                .foregroundStyle(onPhoto ? .white : .secondary)
                .shadow(color: .black.opacity(onPhoto ? 0.5 : 0), radius: 2)
        case .unmarked:
            EmptyView()
        }
    }
}

/// Shown for folders without photos of their own (e.g. a year folder): its subfolders as tiles.
struct FolderTilesView: View {
    let folder: FolderNode

    var body: some View {
        ScrollView {
            FolderTiles(folder: folder)
                .padding(16)
        }
    }
}

/// A folder's subfolders as tiles, opened with a double-click like Finder (never `_rejected/`: the folder
/// tree leaves it out).
/// Also shown above the photos when a folder has both.
struct FolderTiles: View {
    let folder: FolderNode
    @Environment(AppModel.self) private var model

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
            ForEach(folder.children) { child in
                VStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 52))
                        .foregroundStyle(.tint)
                    Text(child.name)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 110)
                .contentShape(.rect)
                .onTapGesture(count: 2) {
                    model.open(child)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    model.open(child)
                }
            }
        }
    }
}

/// Counts on the left, thumbnail size on the right, on a Liquid Glass bar.
/// It sits below the grid rather than floating over it, so photos never end up behind glass.
struct FooterView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack {
            Text(model.countsText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if model.isReadingDates {
                ProgressView().controlSize(.small)
                    .help("Reading capture dates…")
            }
            Spacer()
            Image(systemName: "square.grid.3x3").foregroundStyle(.secondary)
            Slider(value: $model.thumbnailSize, in: AppModel.thumbnailSizes)
                .frame(width: 160)
            Image(systemName: "square.grid.2x2").foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
