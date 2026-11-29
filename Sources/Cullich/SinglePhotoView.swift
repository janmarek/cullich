import AppKit  // NSEvent, for two-finger scrolling
import CullichCore
import SwiftUI

/// One photo filling the window, with the filmstrip along the bottom and the optional info overlay.
/// It replaces the whole folder browser (sidebar included) and has a toolbar of its own.
struct SinglePhotoView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var isFocused: Bool
    /// Where the area below the toolbar starts, i.e. the toolbar's height.
    @State private var toolbarHeight: CGFloat = 0

    var body: some View {
        @Bindable var model = model
        // The filmstrip floats over the bottom of the canvas. A fitted photo stays above it;
        // a zoomed one runs underneath it (and under the toolbar).
        ZStack(alignment: .bottom) {
            if let photo = model.selectedPhoto {
                PhotoCanvas(photo: photo, url: model.displayURL(for: photo), zoomPercent: $model.zoomPercent,
                            topInset: toolbarHeight,
                            bottomInset: model.showsFilmstrip ? FilmstripView.barHeight : 0)
                    .contextMenu {
                        Button("Show in Finder") { model.showInFinder([photo]) }
                    }
            }
            if model.showsFilmstrip { FilmstripView() }
        }
        // The ZStack itself stays below the toolbar (only the canvas reaches under it), so its top
        // in window coordinates is the toolbar's height.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toolbarHeight = $0 }
        .overlay(alignment: .topLeading) {
            if model.showsInfo, let photo = model.selectedPhoto { InfoOverlay(photo: photo) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(model.selectedPhoto?.baseName ?? "")
        .navigationSubtitle(subtitle)
        .toolbar { SinglePhotoToolbar(model: model) }
        // No toolbar backing: a zoomed photo shows under the glass buttons.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onAppear { isFocused = true }
        .onKeyPress(action: handleKey)
        .onChange(of: model.selectedPhotoID, initial: true) {
            model.zoomPercent = nil
            preload()
        }
        .onChange(of: model.showsRaw) { preload() }
    }

    private func preload() {
        if let index = model.selectedIndex {
            ScreenImageStore.shared.preload(around: index, in: model.visiblePhotos.map { model.displayURL(for: $0) })
        }
    }

    /// "123 / 480", the photo's mark, its type ("JPG+RAF"), and "RAF shown" while R shows the RAW of a pair.
    private var subtitle: String {
        guard let index = model.selectedIndex, let photo = model.selectedPhoto else { return "" }
        var parts = ["\(index + 1) / \(model.visiblePhotos.count)"]
        switch photo.mark {
        case .favorite: parts.append("♥ Favorite")
        case .rejected: parts.append("Rejected")
        case .unmarked: break
        }
        parts.append(photo.badge)
        if model.showsRaw, let raw = photo.rawURL, photo.previewURL != nil {
            parts.append("\(raw.pathExtension.uppercased()) shown")
        }
        return parts.joined(separator: " · ")
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard !press.modifiers.contains(.command) else { return .ignored }  // leave Cmd+… to the menu
        if model.handleMarkKey(press) { return .handled }
        switch press.key {
        case .leftArrow: model.step(by: -1)
        case .rightArrow: model.step(by: 1)
        case .space, .return, .escape: model.closePhoto()
        default:
            switch press.characters.lowercased() {
            case "z": model.toggleZoom()
            case "i": model.showsInfo.toggle()
            case "t": model.showsFilmstrip.toggle()
            default: return .ignored  // let Cmd+… shortcuts through to the menu
            }
        }
        return .handled
    }
}

/// Toolbar while a photo is open: the shared view-mode items, then zoom, info and filmstrip.
/// Each one mirrors a key, shown in its tooltip. Full screen is left to the green window button (and ⌃⌘F).
struct SinglePhotoToolbar: ToolbarContent {
    @Bindable var model: AppModel

    private var zoomText: String {
        model.zoomPercent.map { "\(Int($0.rounded()))%" } ?? "Fit"
    }

    var body: some ToolbarContent {
        ViewModeToolbar(model: model)
        ToolbarItem {
            // Shows the zoom level; clicking does the same as Z.
            Button { model.toggleZoom() } label: {
                Text(zoomText)
                    .monospacedDigit()
                    .frame(minWidth: 44)
            }
            .help("Zoom: pinch on the trackpad, or press Z for 100%")
        }
        ToolbarItemGroup {
            // A Toggle with the button style looks like a button that stays highlighted while on.
            Toggle("Info", systemImage: "info.circle", isOn: $model.showsInfo)
                .help("Show info (I)")
            Toggle("Filmstrip", systemImage: "film", isOn: $model.showsFilmstrip)
                .help("Show filmstrip (T)")
        }
    }
}

/// The photo itself: fitted to the area, or zoomed (pinch, or Z for 100%) and panned with a drag
/// or a two-finger scroll.
///
/// The canvas covers the whole window, under the glass toolbar and filmstrip too. The "fit area" is
/// the part between them: where a fitted photo sits, and how far a zoomed photo can be panned (so
/// each edge can be seen in the clear). Only a zoomed photo shows under the toolbar and filmstrip.
private struct PhotoCanvas: View {
    let photo: PhotoGroup
    /// The file to show (the JPG, or the RAW with R).
    let url: URL
    /// nil = fitted; otherwise 100 = one image pixel per screen pixel.
    @Binding var zoomPercent: Double?
    /// Height of the toolbar the canvas reaches under.
    let topInset: CGFloat
    /// Height of the filmstrip floating over the bottom of the canvas (0 when hidden).
    let bottomInset: CGFloat

    static let maxZoomPercent: Double = 400
    static let backdrop = Color(white: 0.12)

    @Environment(\.displayScale) private var displayScale
    /// The screen-size image, tagged with its URL so a slow load never shows on the wrong photo.
    @State private var loaded: (url: URL, image: CGImage)?
    /// The full-resolution image for zooming. Decoded shortly after landing on a photo (not while
    /// flicking through), so zooming is usually instant. Only the current photo's is kept.
    @State private var full: (url: URL, image: CGImage)?
    @State private var viewSize: CGSize = .zero
    @State private var mouse: CGPoint?
    /// Top-left corner of the zoomed image in view coordinates.
    @State private var origin: CGPoint = .zero
    @State private var dragStart: CGPoint?
    /// Zoom level and origin when the current pinch began.
    @State private var pinchStart: (percent: Double, origin: CGPoint)?
    /// Where Z was pressed, if the full image wasn't ready yet.
    @State private var pendingAnchor: CGPoint?
    /// The AppKit scroll-wheel monitor (SwiftUI has no scroll-wheel event for plain views).
    @State private var scrollMonitor: Any?

    private var fitRect: CGRect {
        CGRect(x: 0, y: topInset, width: viewSize.width, height: max(viewSize.height - topInset - bottomInset, 1))
    }

    private var screenImage: CGImage? {
        if let hit = ScreenImageStore.shared.cached(url) { return hit }
        if let loaded, loaded.url == url { return loaded.image }
        return nil
    }

    private var fullImage: CGImage? {
        guard let full, full.url == url else { return nil }
        return full.image
    }

    var body: some View {
        // GeometryReader always takes exactly the space it's offered, whatever its content does.
        // (Sizing the image from its own measured size would let it grow but never shrink, pushing
        // the filmstrip out of the window after a resize.)
        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                if let percent = zoomPercent, let image = fullImage {
                    let size = zoomedSize(image, percent: percent)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: size.width, height: size.height)
                        .offset(x: origin.x, y: origin.y)
                } else if let image = screenImage ?? FilmstripView.cachedThumbnail(for: url, scale: displayScale) {
                    // While the screen-size image decodes, the small filmstrip thumbnail stands in.
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: fitRect.width, height: fitRect.height)
                        // Only while fitted: when zoomed, dragging pans instead.
                        .draggable(url)
                        .offset(y: fitRect.minY)
                }
                if zoomPercent != nil && fullImage == nil {
                    ProgressView().frame(width: fitRect.width, height: fitRect.height).offset(y: fitRect.minY)
                }
            }
            .opacity(photo.isRejected ? 0.35 : 1)
        }
        .clipped()
        // Photos are judged best on a neutral dark gray, whatever the system appearance.
        // (No semantic system colour stays dark in light mode.) Fitted: only behind the fit area.
        // Zoomed: everywhere, under the toolbar and filmstrip too.
        .background(alignment: .top) {
            let area = zoomPercent == nil ? fitRect : CGRect(origin: .zero, size: viewSize)
            Self.backdrop
                .frame(height: area.height)
                .offset(y: area.minY)
        }
        .contentShape(.rect)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewSize = $0 }
        .ignoresSafeArea(.container, edges: .top)  // reach up under the toolbar
        .onContinuousHover { phase in
            if case .active(let point) = phase { mouse = point } else { mouse = nil }
        }
        .gesture(panGesture)
        .simultaneousGesture(pinchGesture)
        .onAppear {
            // A local monitor sees every scroll event in the app before any view does. Returning
            // nil swallows the event (we panned); returning it lets it through (e.g. to the filmstrip).
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                pan(by: event) ? nil : event
            }
        }
        .onDisappear {
            if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        }
        .task(id: url) { await loadImages() }
        .onChange(of: zoomPercent) { old, new in
            // Pinching places the image itself; this handles Z and the toolbar button.
            guard pinchStart == nil else { return }
            zoom(from: old, to: new, at: mouse ?? CGPoint(x: fitRect.midX, y: fitRect.midY))
        }
        .onChange(of: fitRect) {
            if let percent = zoomPercent, let image = fullImage {
                origin = clamped(origin, size: zoomedSize(image, percent: percent))
            }
        }
    }

    /// Two-finger scroll (or mouse wheel) over a zoomed photo pans it. Returns true if it did.
    private func pan(by event: NSEvent) -> Bool {
        guard let mouse, fitRect.contains(mouse),  // over the photo, not the filmstrip
              let percent = zoomPercent, let image = fullImage
        else { return false }
        // Trackpads report precise deltas in points; mouse wheels report coarse "lines".
        let speed: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
        origin = clamped(CGPoint(x: origin.x + event.scrollingDeltaX * speed,
                                 y: origin.y + event.scrollingDeltaY * speed),
                         size: zoomedSize(image, percent: percent))
        return true
    }

    private func loadImages() async {
        if ScreenImageStore.shared.cached(url) == nil, let image = await ScreenImageStore.shared.image(for: url) {
            loaded = (url, image)
        }
        // Wait a moment, so holding → doesn't decode every full-size photo on the way.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, fullImage == nil else { return }
        let url = url
        guard let image = await Thumbnails.make(url: url, maxPixelSize: nil), !Task.isCancelled else { return }
        full = (url, image)
        if zoomPercent != nil, let anchor = pendingAnchor {
            zoom(from: nil, to: zoomPercent, at: anchor)  // Z was pressed while this was decoding
        }
        pendingAnchor = nil
    }

    /// The image's size on screen at a zoom level.
    private func zoomedSize(_ image: CGImage, percent: Double) -> CGSize {
        let pointsPerPixel = percent / 100 / displayScale
        return CGSize(width: CGFloat(image.width) * pointsPerPixel, height: CGFloat(image.height) * pointsPerPixel)
    }

    /// The zoom level at which the whole photo just fits the fit area.
    private func fitPercent(_ image: CGImage) -> Double {
        let size = zoomedSize(image, percent: 100)
        return min(fitRect.width / max(size.width, 1), fitRect.height / max(size.height, 1)) * 100
    }

    /// Where the photo sits in the view at a zoom level (nil = fitted).
    private func rect(_ image: CGImage, percent: Double?) -> CGRect {
        let size = zoomedSize(image, percent: percent ?? fitPercent(image))
        guard percent != nil else {
            return CGRect(x: fitRect.midX - size.width / 2, y: fitRect.midY - size.height / 2,
                          width: size.width, height: size.height)
        }
        return CGRect(origin: origin, size: size)
    }

    /// Changes the zoom level so the point of the photo under `point` stays under it.
    private func zoom(from old: Double?, to new: Double?, at point: CGPoint) {
        guard let new else { return }
        guard let image = fullImage else {
            pendingAnchor = point  // placed once the full image has decoded
            return
        }
        let before = rect(image, percent: old)
        let relative = CGPoint(x: min(max((point.x - before.minX) / max(before.width, 1), 0), 1),
                               y: min(max((point.y - before.minY) / max(before.height, 1), 0), 1))
        let size = zoomedSize(image, percent: new)
        origin = clamped(CGPoint(x: point.x - relative.x * size.width, y: point.y - relative.y * size.height),
                         size: size)
    }

    /// Keeps the zoomed image covering the fit area (so every edge of the photo can be panned into
    /// clear view); centres it on an axis where it's smaller than the fit area.
    private func clamped(_ point: CGPoint, size: CGSize) -> CGPoint {
        func axis(_ value: CGFloat, image: CGFloat, start: CGFloat, length: CGFloat) -> CGFloat {
            image <= length ? start + (length - image) / 2 : min(max(value, start + length - image), start)
        }
        return CGPoint(x: axis(point.x, image: size.width, start: fitRect.minX, length: fitRect.width),
                       y: axis(point.y, image: size.height, start: fitRect.minY, length: fitRect.height))
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard let image = fullImage else { return }  // still decoding; takes a fraction of a second
                let start = pinchStart ?? (zoomPercent ?? fitPercent(image), rect(image, percent: zoomPercent).origin)
                pinchStart = start
                let percent = min(start.percent * value.magnification, Self.maxZoomPercent)
                if percent <= fitPercent(image) {
                    zoomPercent = nil  // pinched back to (or past) fitting
                    return
                }
                // Keep the point of the photo between the fingers in place.
                let startSize = zoomedSize(image, percent: start.percent)
                let size = zoomedSize(image, percent: percent)
                let anchor = value.startLocation
                let relative = CGPoint(x: (anchor.x - start.origin.x) / startSize.width,
                                       y: (anchor.y - start.origin.y) / startSize.height)
                origin = clamped(CGPoint(x: anchor.x - relative.x * size.width,
                                         y: anchor.y - relative.y * size.height), size: size)
                zoomPercent = percent
            }
            .onEnded { _ in pinchStart = nil }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { drag in
                guard let percent = zoomPercent, let image = fullImage else { return }
                let start = dragStart ?? origin
                dragStart = start
                origin = clamped(CGPoint(x: start.x + drag.translation.width, y: start.y + drag.translation.height),
                                 size: zoomedSize(image, percent: percent))
            }
            .onEnded { _ in dragStart = nil }
    }
}

/// File names, capture time, camera settings and position, on glass in the top-left corner.
private struct InfoOverlay: View {
    let photo: PhotoGroup
    @Environment(AppModel.self) private var model
    @State private var info: (id: String, info: PhotoInfo)?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM yyyy, HH:mm:ss"
        return formatter
    }()

    var body: some View {
        let current = info?.id == photo.id ? info?.info : nil
        VStack(alignment: .leading, spacing: 4) {
            ForEach(photo.files, id: \.self) { file in
                Text(file.lastPathComponent).font(.headline)
            }
            if let date = photo.captureDate ?? photo.creationDate {
                Text(Self.dateFormatter.string(from: date))
            }
            if let current {
                if let camera = current.camera { Text(camera) }
                let settings = [current.shutterText, current.apertureText, current.isoText, current.focalLengthText]
                    .compactMap { $0 }
                if !settings.isEmpty { Text(settings.joined(separator: "  ·  ")) }
            }
            if let index = model.selectedIndex {
                Text("\(index + 1) / \(model.visiblePhotos.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(12)
        .glassEffect(.regular, in: .rect(cornerRadius: 14))
        .padding(12)
        .task(id: photo.id) {
            let result = await PhotoInfo.read(photo)
            info = (photo.id, result)
        }
    }
}

/// A row of thumbnails along the bottom; the current photo is highlighted and kept centred.
struct FilmstripView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale

    static let cellSize: CGFloat = 64
    /// The whole bar including its outer padding; the photo view keeps a fitted photo above it.
    static let barHeight: CGFloat = cellSize + 12 + 20

    /// 1.5×: the cells are square crops, so the photo's short side must cover them (see the grid).
    static func pixelSize(scale: CGFloat) -> Int {
        ThumbnailStore.pixelSize(forPoints: cellSize * 1.5, scale: scale)
    }

    /// Used as a stand-in while the big image loads.
    @MainActor
    static func cachedThumbnail(for url: URL, scale: CGFloat) -> CGImage? {
        ThumbnailStore.shared.cached(url, pixelSize: pixelSize(scale: scale))
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 4) {
                    ForEach(model.visiblePhotos) { photo in
                        let url = model.displayURL(for: photo)
                        FilmstripCell(photo: photo, url: url, pixelSize: Self.pixelSize(scale: displayScale),
                                      isCurrent: photo.id == model.selectedPhotoID)
                            .id(photo.id)
                            .draggable(url)
                            .contextMenu {
                                Button("Show in Finder") { model.showInFinder([photo]) }
                            }
                            .onTapGesture { model.select(photo.id) }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.never)
            // minWidth 0: never wider than the window, however many photos there are; scroll instead.
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: Self.cellSize + 12)
            .onAppear { proxy.scrollTo(model.selectedPhotoID, anchor: .center) }
            .onChange(of: model.selectedPhotoID) {
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(model.selectedPhotoID, anchor: .center) }
            }
        }
        // Clip the scrolling thumbnails to the glass shape, or they poke out of its rounded corners.
        .clipShape(.rect(cornerRadius: 16))
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .padding(10)
    }
}

private struct FilmstripCell: View {
    let photo: PhotoGroup
    let url: URL
    let pixelSize: Int
    let isCurrent: Bool
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let shown = ThumbnailStore.shared.cached(url, pixelSize: pixelSize) ?? image {
                Image(decorative: shown, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: FilmstripView.cellSize, height: FilmstripView.cellSize)
        .clipShape(.rect(cornerRadius: 6))
        .opacity(photo.isRejected ? 0.35 : 1)
        .overlay(alignment: .bottomLeading) {
            MarkIcon(photo: photo, onPhoto: true)
                .font(.system(size: 10, weight: .semibold))
                .padding(4)
        }
        .overlay {
            if isCurrent {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 3)
            }
        }
        .contentShape(.rect)
        .task(id: url) {
            image = await ThumbnailStore.shared.thumbnail(for: url, pixelSize: pixelSize)
        }
    }
}
