import AppKit  // NSEvent, for two-finger scrolling and modifier keys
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
                PhotoCanvas(
                    photo: photo, url: model.displayURL(for: photo),
                    topInset: toolbarHeight,
                    bottomInset: model.showsFilmstrip ? FilmstripView.barHeight(model.filmstripCellSize) : 0
                )
                .contextMenu {
                    Button("Open in Editor") { model.openInEditor(model.contextTargets(photo)) }
                    Button("Show in Finder") { model.showInFinder(model.contextTargets(photo)) }
                }
            }
            if model.showsFilmstrip { FilmstripView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        // The ZStack itself stays below the toolbar (only the canvas reaches under it), so its top
        // in window coordinates is the toolbar's height.
        .onGeometryChange(for: CGFloat.self) {
            $0.frame(in: .global).minY
        } action: {
            toolbarHeight = $0
        }
        .overlay(alignment: .topLeading) {
            if model.showsInfo, let photo = model.selectedPhoto { InfoOverlay(photo: photo) }
        }
        // The window title (Window menu, Mission Control). The toolbar shows it in a bubble instead,
        // since plain text over a Cover photo can't be read.
        .navigationTitle(model.selectedPhoto?.baseName ?? "")
        .toolbar(removing: .title)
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

/// Toolbar while a photo is open: a back button and the photo's name on the left; the shared
/// filter and RAW items, then a pill with zoom, info and filmstrip on the right. Each one mirrors a
/// key, shown in its tooltip. Full screen is left to the green window button (and ⌃⌘F).
struct SinglePhotoToolbar: ToolbarContent {
    @Bindable var model: AppModel
    @State private var showsZoomPanel = false

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button("Back", systemImage: "chevron.left") { model.closePhoto() }
                .help("Back to the grid (Esc)")
        }
        // The photo's name and subtitle on one line of glass, where the window title would be:
        // the same height as the other pills.
        ToolbarItem {
            HStack(spacing: 8) {
                Text(model.selectedPhoto?.baseName ?? "").fontWeight(.semibold)
                Text(subtitle).foregroundStyle(.secondary).monospacedDigit()
            }
            .lineLimit(1)
            .padding(.horizontal, 14)
        }
        ToolbarSpacer(.flexible)
        AppOptionsToolbar(model: model)
        // The second pill: options of the photo view.
        ToolbarItemGroup {
            // Shows the zoom level; clicking opens Fit / Cover and the zoom slider.
            Button {
                showsZoomPanel.toggle()
            } label: {
                // Not a Label: the toolbar would drop the text and show only the icon.
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                    Text(zoomText(model)).monospacedDigit()
                }
                .frame(minWidth: 64)
            }
            .help("Fit, Cover or zoom (pinch on the trackpad, or press Z for 100%)")
            // A popover rather than a menu: menus can't hold a slider.
            .popover(isPresented: $showsZoomPanel, arrowEdge: .bottom) { ZoomPanel(model: model) }
            // A Toggle with the button style looks like a button that stays highlighted while on.
            Toggle("Info", systemImage: "info.circle", isOn: $model.showsInfo)
                .help("Show info (I)")
            Toggle("Filmstrip", systemImage: "film", isOn: $model.showsFilmstrip)
                .help("Show filmstrip (T)")
        }
    }
}

extension SinglePhotoToolbar {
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
}

/// "Fit", "Cover" or "137%".
@MainActor
private func zoomText(_ model: AppModel) -> String {
    if let percent = model.zoomPercent { return "\(Int(percent.rounded()))%" }
    return model.photoFit == .fit ? "Fit" : "Cover"
}

/// The popover under the zoom button. Fit and Cover are the two ways to show a whole photo;
/// moving the slider (or pinching, or Z) zooms in, and then neither of them is selected.
private struct ZoomPanel: View {
    @Bindable var model: AppModel

    /// nil while zoomed, so no segment is highlighted.
    private var fitSelection: Binding<PhotoFit?> {
        Binding(
            get: { model.zoomPercent == nil ? model.photoFit : nil },
            set: {
                if let fit = $0 {
                    model.photoFit = fit
                    model.zoomPercent = nil
                }
            })
    }

    var body: some View {
        // The slider runs from the Fit (or Cover) size up to 400%. Until the full-size photo has
        // decoded (a fraction of a second) its size isn't known, so the slider waits.
        let start = min(model.fitPercent ?? 100, PhotoCanvas.maxZoomPercent - 1)
        VStack(spacing: 12) {
            Picker("Size", selection: fitSelection) {
                Text("Fit").tag(PhotoFit?.some(.fit))
                Text("Cover").tag(PhotoFit?.some(.cover))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Fit: between the toolbar and the filmstrip. Cover: the whole window.")
            HStack {
                Image(systemName: "minus.magnifyingglass")
                Slider(
                    value: Binding(
                        get: { model.zoomPercent ?? start },
                        set: { model.setZoomFromSlider($0) }),
                    in: start...PhotoCanvas.maxZoomPercent)
                Image(systemName: "plus.magnifyingglass")
            }
            .foregroundStyle(.secondary)
            .disabled(model.fitPercent == nil)
            Text(zoomText(model)).monospacedDigit()
        }
        .padding()
        .frame(width: 260)
    }
}

/// The photo itself: at Fit or Cover size, or zoomed (pinch, the slider, or Z for 100%) and
/// panned with a drag or a two-finger scroll.
///
/// The canvas covers the whole window, under the glass toolbar and filmstrip too. The "fit area" is
/// the part between them: where a photo sits at Fit size, and how far a zoomed photo can be panned
/// (so each edge can be seen in the clear). At Cover size the photo uses the whole window.
/// Behind the photo is a blurred copy of it, so the surroundings share its colours.
private struct PhotoCanvas: View {
    let photo: PhotoGroup
    /// The file to show (the JPG, or the RAW with R).
    let url: URL
    /// Height of the toolbar the canvas reaches under.
    let topInset: CGFloat
    /// Height of the filmstrip floating over the bottom of the canvas (0 when hidden).
    let bottomInset: CGFloat

    static let maxZoomPercent: Double = 400

    @Environment(AppModel.self) private var model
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
    /// Where the zoom was anchored, if the full image wasn't ready yet.
    @State private var pendingAnchor: CGPoint?
    /// The AppKit scroll-wheel monitor (SwiftUI has no scroll-wheel event for plain views).
    @State private var scrollMonitor: Any?
    /// How far the fingers have moved sideways in the current two-finger swipe, and whether that
    /// swipe already moved to another photo (one photo per swipe).
    @State private var swipeDistance: CGFloat = 0
    @State private var swipeDone = false

    /// How far (in points) a swipe goes before it moves to another photo.
    private static let swipeThreshold: CGFloat = 40

    /// nil = at Fit or Cover size; otherwise 100 = one image pixel per screen pixel.
    private var zoomPercent: Double? { model.zoomPercent }

    /// The clear area between the toolbar and the filmstrip.
    private var fitRect: CGRect {
        CGRect(x: 0, y: topInset, width: viewSize.width, height: max(viewSize.height - topInset - bottomInset, 1))
    }

    /// Where a photo that isn't zoomed sits: the fit area (Fit) or the whole window (Cover).
    private var baseRect: CGRect {
        model.photoFit == .cover ? CGRect(origin: .zero, size: viewSize) : fitRect
    }

    private var screenImage: CGImage? {
        if let hit = ScreenImageStore.shared.cached(url) { return hit }
        if let loaded, CacheKey.of(loaded.url) == CacheKey.of(url) { return loaded.image }
        return nil
    }

    private var fullImage: CGImage? {
        guard let full, CacheKey.of(full.url) == CacheKey.of(url) else { return nil }
        return full.image
    }

    /// For the zoom slider; nil until the full image (and so the photo's real size) is known.
    private var currentFitPercent: Double? {
        fullImage.map { fitPercent($0) }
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
                } else if let image = screenImage
                    ?? FilmstripView.cachedThumbnail(for: url, cellSize: model.filmstripCellSize, scale: displayScale)
                {
                    // While the screen-size image decodes, the small filmstrip thumbnail stands in.
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .frame(width: baseRect.width, height: baseRect.height)
                        // Only between the toolbar and the filmstrip, so dragging the toolbar
                        // moves just the window.
                        .contentShape(
                            .interaction,
                            Path(
                                rect(image, percent: nil).intersection(fitRect)
                                    .offsetBy(dx: -baseRect.minX, dy: -baseRect.minY))
                        )
                        // Only while not zoomed: when zoomed, dragging pans instead.
                        .draggable(url)
                        .offset(y: baseRect.minY)
                }
                if zoomPercent != nil && fullImage == nil {
                    ProgressView().frame(width: fitRect.width, height: fitRect.height).offset(y: fitRect.minY)
                }
            }
        }
        .clipped()
        .background {
            BlurredBackdrop(
                image: FilmstripView.cachedThumbnail(for: url, cellSize: model.filmstripCellSize, scale: displayScale)
                    ?? screenImage)
        }
        // A rejected photo shows like any other, so it can be judged again; the title says
        // "Rejected", and the grid and filmstrip dim it.
        .contentShape(.rect)
        .onGeometryChange(for: CGSize.self) {
            $0.size
        } action: {
            viewSize = $0
        }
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
                pan(by: event) || swipe(by: event) ? nil : event
            }
        }
        .onDisappear {
            if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
        }
        .task(id: url) { await loadImages() }
        .onChange(of: currentFitPercent, initial: true) { model.fitPercent = currentFitPercent }
        .onChange(of: zoomPercent) { old, new in
            // Pinching places the image itself; this handles Z and the slider.
            guard pinchStart == nil else { return }
            let centre = CGPoint(x: fitRect.midX, y: fitRect.midY)
            zoom(from: old, to: new, at: model.zoomsAroundCentre ? centre : mouse ?? centre)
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
        origin = clamped(
            CGPoint(
                x: origin.x + event.scrollingDeltaX * speed,
                y: origin.y + event.scrollingDeltaY * speed),
            size: zoomedSize(image, percent: percent))
        return true
    }

    /// A two-finger swipe over a photo that isn't zoomed: fingers to the left = the next photo, to
    /// the right = the previous one, like Photos. Returns true if the event was part of a swipe.
    private func swipe(by event: NSEvent) -> Bool {
        guard zoomPercent == nil, let mouse, fitRect.contains(mouse),  // not over the filmstrip
            event.hasPreciseScrollingDeltas  // a trackpad (or Magic Mouse), not a scroll wheel
        else { return false }
        // The trackpad keeps sending "momentum" events after the fingers lift: swallow them, so one
        // swipe moves one photo.
        if !event.momentumPhase.isEmpty { return true }
        switch event.phase {
        case .began:
            swipeDistance = 0
            swipeDone = false
        case .changed:
            // Mostly vertical scrolling isn't a swipe.
            guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return true }
            // With natural scrolling the deltas follow the fingers; without it they're reversed.
            let fingers = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            swipeDistance += fingers
            if !swipeDone && abs(swipeDistance) > Self.swipeThreshold {
                swipeDone = true
                model.step(by: swipeDistance < 0 ? 1 : -1)
            }
        default:
            break
        }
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

    /// The zoom level at which the whole photo just fits the Fit (or Cover) area.
    private func fitPercent(_ image: CGImage) -> Double {
        let size = zoomedSize(image, percent: 100)
        return min(baseRect.width / max(size.width, 1), baseRect.height / max(size.height, 1)) * 100
    }

    /// Where the photo sits in the view at a zoom level (nil = at Fit or Cover size).
    private func rect(_ image: CGImage, percent: Double?) -> CGRect {
        let size = zoomedSize(image, percent: percent ?? fitPercent(image))
        guard percent != nil else {
            return CGRect(
                x: baseRect.midX - size.width / 2, y: baseRect.midY - size.height / 2,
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
        let relative = CGPoint(
            x: min(max((point.x - before.minX) / max(before.width, 1), 0), 1),
            y: min(max((point.y - before.minY) / max(before.height, 1), 0), 1))
        let size = zoomedSize(image, percent: new)
        origin = clamped(
            CGPoint(x: point.x - relative.x * size.width, y: point.y - relative.y * size.height),
            size: size)
    }

    /// Keeps the zoomed image covering the fit area (so every edge of the photo can be panned into
    /// clear view). On an axis where it's smaller than that, it's centred like an unzoomed photo
    /// (in the fit area, or in the whole window for Cover), so zooming in from Cover doesn't jump.
    private func clamped(_ point: CGPoint, size: CGSize) -> CGPoint {
        func axis(_ value: CGFloat, image: CGFloat, start: CGFloat, length: CGFloat, centre: CGFloat) -> CGFloat {
            image <= length ? centre - image / 2 : min(max(value, start + length - image), start)
        }
        return CGPoint(
            x: axis(
                point.x, image: size.width, start: fitRect.minX, length: fitRect.width,
                centre: baseRect.midX),
            y: axis(
                point.y, image: size.height, start: fitRect.minY, length: fitRect.height,
                centre: baseRect.midY))
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard let image = fullImage else { return }  // still decoding; takes a fraction of a second
                let start = pinchStart ?? (zoomPercent ?? fitPercent(image), rect(image, percent: zoomPercent).origin)
                pinchStart = start
                let percent = min(start.percent * value.magnification, Self.maxZoomPercent)
                if percent <= fitPercent(image) {
                    model.zoomPercent = nil  // pinched back to (or past) Fit or Cover size
                    return
                }
                // Keep the point of the photo between the fingers in place.
                let startSize = zoomedSize(image, percent: start.percent)
                let size = zoomedSize(image, percent: percent)
                let anchor = value.startLocation
                let relative = CGPoint(
                    x: (anchor.x - start.origin.x) / startSize.width,
                    y: (anchor.y - start.origin.y) / startSize.height)
                origin = clamped(
                    CGPoint(
                        x: anchor.x - relative.x * size.width,
                        y: anchor.y - relative.y * size.height), size: size)
                model.zoomPercent = percent
            }
            .onEnded { _ in pinchStart = nil }
    }

    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { drag in
                guard let percent = zoomPercent, let image = fullImage else { return }
                let start = dragStart ?? origin
                dragStart = start
                origin = clamped(
                    CGPoint(x: start.x + drag.translation.width, y: start.y + drag.translation.height),
                    size: zoomedSize(image, percent: percent))
            }
            .onEnded { _ in dragStart = nil }
    }
}

/// A heavily blurred copy of the photo filling the whole window, toned down towards the window
/// background (darker in dark mode, lighter in light mode), so the space around the photo picks up
/// its colours without competing with it. Blurring the small filmstrip thumbnail is cheap and
/// looks the same as blurring the big image.
private struct BlurredBackdrop: View {
    let image: CGImage?

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 60, opaque: true)  // opaque: no see-through fringe at the edges
                Color(nsColor: .windowBackgroundColor).opacity(0.5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

/// File names, capture time and camera settings, on glass in the top-left corner.
private struct InfoOverlay: View {
    let photo: PhotoGroup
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
                if let camera = current.cameraText { Text(camera) }
                let settings = [current.shutterText, current.apertureText, current.isoText, current.focalLengthText]
                    .compactMap { $0 }
                if !settings.isEmpty { Text(settings.joined(separator: "  ·  ")) }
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

/// A row of thumbnails along the bottom; the selected photos are highlighted and the current one kept
/// centred. Cmd+click and Shift+click select more, like the grid. Dragging its top edge makes the
/// thumbnails bigger or smaller.
struct FilmstripView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    /// The thumbnail size when the current resize drag began.
    @State private var resizeStart: Double?
    @State private var position = ScrollPosition(idType: String.self)
    /// The part of the row that's on screen, in the row's coordinates.
    @State private var visibleRect: CGRect = .zero
    /// The current photo, if a click picked it while its whole thumbnail was in view: it stays put.
    @State private var clickedInViewID: String?

    private static let spacing: CGFloat = 4
    private static let inset: CGFloat = 8

    /// The whole bar including its outer padding; the photo view keeps a fitted photo above it.
    static func barHeight(_ cellSize: CGFloat) -> CGFloat { cellSize + 12 + 20 }

    /// 1.5×: the cells are square crops, so the photo's short side must cover them (see the grid).
    /// Rounded up to steps of 128 px, so resizing doesn't re-decode at every step.
    static func pixelSize(cellSize: CGFloat, scale: CGFloat) -> Int {
        ThumbnailStore.pixelSize(forPoints: cellSize * 1.5, scale: scale)
    }

    /// Used as a stand-in while the big image loads.
    @MainActor
    static func cachedThumbnail(for url: URL, cellSize: CGFloat, scale: CGFloat) -> CGImage? {
        ThumbnailStore.shared.cached(url, pixelSize: pixelSize(cellSize: cellSize, scale: scale))
    }

    var body: some View {
        let cellSize = model.filmstripCellSize
        ScrollView(.horizontal) {
            LazyHStack(spacing: Self.spacing) {
                ForEach(model.visiblePhotos) { photo in
                    let url = model.displayURL(for: photo)
                    FilmstripCell(
                        photo: photo, url: url, size: cellSize,
                        pixelSize: Self.pixelSize(cellSize: cellSize, scale: displayScale),
                        isSelected: model.selectedIDs.contains(photo.id)
                    )
                    .id(photo.id)
                    .draggable(containerItemID: url)
                    .contextMenu {
                        Button("Open in Editor") { model.openInEditor(model.contextTargets(photo)) }
                        Button("Show in Finder") { model.showInFinder(model.contextTargets(photo)) }
                    }
                    .onTapGesture { click(photo) }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, Self.inset)
            .padding(.vertical, 6)
            .dragContainer(for: URL.self, itemID: \.self) { urls in urls }
            .dragContainerSelection(model.targetPhotos.map { model.displayURL(for: $0) })
        }
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGRect.self, of: \.visibleRect) { visibleRect = $1 }
        .scrollIndicators(.never)
        // minWidth 0: never wider than the window, however many photos there are; scroll instead.
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: cellSize + 12)
        .onAppear { scrollToCurrent() }
        .onChange(of: model.selectedPhotoID) {
            let stays = model.selectedPhotoID == clickedInViewID
            clickedInViewID = nil
            if !stays { withAnimation(.easeOut(duration: 0.15)) { scrollToCurrent() } }
        }
        .onChange(of: cellSize) { scrollToCurrent() }
        .onChange(of: model.orderVersion) { scrollToCurrent() }
        // Clip the scrolling thumbnails to the glass shape, or they poke out of its rounded corners.
        .clipShape(.rect(cornerRadius: 16))
        .glassEffect(.regular, in: .rect(cornerRadius: 16))
        .overlay(alignment: .top) { resizeHandle }
        .padding(10)
    }

    private func click(_ photo: PhotoGroup) {
        let flags = NSEvent.modifierFlags
        let before = model.selectedPhotoID
        model.click(photo.id, kind: flags.contains(.command) ? .toggle : flags.contains(.shift) ? .range : .plain)
        if let current = model.selectedPhotoID, current != before, isFullyInView(current) {
            clickedInViewID = current
        }
    }

    /// The cells all have the same width, so a thumbnail's place in the row follows from its index.
    private func isFullyInView(_ id: String) -> Bool {
        guard let index = model.visiblePhotos.firstIndex(where: { $0.id == id }) else { return false }
        let cellSize = model.filmstripCellSize
        let minX = Self.inset + CGFloat(index) * (cellSize + Self.spacing)
        return visibleRect.minX <= minX && minX + cellSize <= visibleRect.maxX
    }

    private func scrollToCurrent() {
        if let id = model.selectedPhotoID { position.scrollTo(id: id, anchor: .center) }
    }

    /// An invisible strip along the top edge of the glass: drag it up or down to resize.
    private var resizeHandle: some View {
        Color.clear
            .frame(height: 12)
            .contentShape(.rect)
            .offset(y: -6)  // centred on the edge, half of it in the gap above the bar
            .pointerStyle(.frameResize(position: .top))
            // Measured in window coordinates: the handle itself moves as the bar grows, so its own
            // coordinates would make the drag jitter.
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = resizeStart ?? model.filmstripCellSize
                        resizeStart = start
                        let range = AppModel.filmstripCellSizes
                        // Dragging up (negative y) makes it bigger.
                        model.filmstripCellSize = min(
                            max(start - drag.translation.height, range.lowerBound),
                            range.upperBound)
                    }
                    .onEnded { _ in resizeStart = nil }
            )
    }
}

private struct FilmstripCell: View {
    let photo: PhotoGroup
    let url: URL
    let size: CGFloat
    let pixelSize: Int
    let isSelected: Bool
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
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: 6))
        .opacity(photo.isRejected ? 0.35 : 1)
        .overlay(alignment: .bottomLeading) {
            MarkIcon(photo: photo, onPhoto: true)
                .font(.system(size: 15, weight: .semibold))
                .padding(7)
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor, lineWidth: 3)
            }
        }
        .contentShape(.rect)
        .task(id: "\(pixelSize)|\(url.path)") {
            image = await ThumbnailStore.shared.thumbnail(for: url, pixelSize: pixelSize)
        }
    }
}
