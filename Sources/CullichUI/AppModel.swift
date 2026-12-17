import AppKit  // NSPasteboard
import CullichCore
import Foundation
import Observation

/// How a folder is shown. `.photo` is one photo at a time (the single-photo view).
enum ViewMode: String, CaseIterable {
    case grid, compact, photo
}

/// How the single-photo view sizes a photo that isn't zoomed.
enum PhotoFit: String {
    /// The whole photo in the clear area between the toolbar and the filmstrip.
    case fit
    /// The whole photo in the whole window, running under the glass toolbar and filmstrip.
    case cover
}

/// All app state, in one place. `@Observable` makes SwiftUI re-render views that read a property
/// when it changes (like a store with automatic selectors). `@MainActor` = only touched from the UI thread.
@MainActor @Observable
final class AppModel {
    private enum Keys {
        static let folder = "lastFolder"
        static let photo = "lastPhoto"
        static let thumbnailSize = "thumbnailSize"
        static let groupByDay = "groupByDay"
        static let gridMode = "gridMode"
        static let filter = "filter"
        static let photoFit = "photoFit"
        static let filmstripSize = "filmstripSize"
        static let showsInfo = "showsInfo"
        static let showsFilmstrip = "showsFilmstrip"
    }

    private let defaults = UserDefaults.standard

    // MARK: Folders

    private(set) var rootFolder: FolderNode?
    var expandedFolders: Set<URL> = []

    var selectedFolderURL: URL? {
        didSet {
            guard selectedFolderURL != oldValue else { return }
            defaults.set(selectedFolderURL?.path, forKey: Keys.folder)
            loadPhotos()
        }
    }

    var selectedFolder: FolderNode? {
        guard let selectedFolderURL else { return nil }
        return rootFolder?.find(selectedFolderURL)
    }

    // MARK: Photos

    /// Every photo in the folder (including `_rejected/`), sorted.
    private(set) var photos: [PhotoGroup] = [] { didSet { rebuildVisible() } }
    /// `photos` after the filter: what the grid, filmstrip and arrow keys go through.
    private(set) var visiblePhotos: [PhotoGroup] = []
    private(set) var sections: [PhotoSection] = []
    /// True until the folder has been listed (dates may still be loading).
    private(set) var isLoading = false
    /// True while EXIF dates are being read; the grid is in name order until then.
    private(set) var isReadingDates = false
    /// Bumped whenever the order of `photos` changes, so the grid can scroll the selection back into view.
    private(set) var orderVersion = 0

    // MARK: Selection

    /// The current photo: the one arrow keys move from and the single-photo view shows.
    private(set) var selectedPhotoID: String? {
        didSet { defaults.set(selectedPhotoID, forKey: Keys.photo) }
    }
    /// Every selected photo (Cmd+click, Shift+click, Cmd+A). Marking acts on all of them.
    private(set) var selectedIDs: Set<String> = []

    var selectedPhoto: PhotoGroup? { visiblePhotos.first { $0.id == selectedPhotoID } }
    var selectedIndex: Int? { visiblePhotos.firstIndex { $0.id == selectedPhotoID } }

    // MARK: View mode

    var viewMode: ViewMode = .grid {
        didSet {
            guard viewMode != oldValue else { return }
            if viewMode == .photo {
                if selectedPhotoID == nil, let first = visiblePhotos.first { select(first.id) }
                guard let current = selectedPhotoID else {
                    viewMode = oldValue  // nothing to show
                    return
                }
                selectedIDs = [current]  // the single-photo view starts from just the photo it shows
            } else {
                gridMode = viewMode
                zoomPercent = nil
            }
        }
    }
    /// The grid mode to go back to from the single-photo view (persisted).
    private(set) var gridMode: ViewMode {
        didSet { defaults.set(gridMode.rawValue, forKey: Keys.gridMode) }
    }
    var isViewingPhoto: Bool { viewMode == .photo }

    var showsFilmstrip: Bool {
        didSet { defaults.set(showsFilmstrip, forKey: Keys.showsFilmstrip) }
    }
    /// Size of the filmstrip's square thumbnails, changed by dragging its top edge (persisted).
    var filmstripCellSize: Double {
        didSet { defaults.set(filmstripCellSize, forKey: Keys.filmstripSize) }
    }
    static let filmstripCellSizes: ClosedRange<Double> = 48...240
    var showsInfo: Bool {
        didSet { defaults.set(showsInfo, forKey: Keys.showsInfo) }
    }
    /// Fit or Cover, for photos that aren't zoomed (persisted). Choosing one ends any zoom.
    var photoFit: PhotoFit {
        didSet {
            defaults.set(photoFit.rawValue, forKey: Keys.photoFit)
            zoomPercent = nil
        }
    }
    /// Zoom level in percent (100 = one image pixel per screen pixel), or nil when the photo is
    /// sized by `photoFit`. Reset when moving to another photo.
    var zoomPercent: Double?
    /// The zoom level at which the current photo is exactly at `photoFit` size, where zooming out
    /// ends. Set by the photo view once it knows the photo's full size; nil until then.
    var fitPercent: Double?
    /// Whether the last zoom change came from Zoom In or Zoom Out, which zoom around the middle of
    /// the photo; `Z` zooms around the mouse.
    private(set) var zoomsAroundCentre = false

    // MARK: View options (persisted)

    var thumbnailSize: Double {
        didSet { defaults.set(thumbnailSize, forKey: Keys.thumbnailSize) }
    }
    /// The range of the footer slider (and of pinching the grid).
    static let thumbnailSizes: ClosedRange<Double> = 80...480

    var groupByDay: Bool {
        didSet {
            defaults.set(groupByDay, forKey: Keys.groupByDay)
            rebuildVisible()
        }
    }

    var filter: PhotoFilter {
        didSet {
            defaults.set(filter.rawValue, forKey: Keys.filter)
            rebuildVisible()
            orderVersion += 1  // scroll the selection into view
        }
    }

    /// `R`: show (and copy and drag) the RAW instead of the JPG of JPG+RAW photos. Not persisted.
    var showsRaw = false

    // MARK: Marking

    /// Shown in an alert when a file operation fails.
    var errorMessage: String?
    /// Each entry is one action (e.g. rejecting 5 selected photos), stored as the steps that reverse it.
    private var undoStack: [[MarkStep]] = []
    private var redoStack: [[MarkStep]] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    /// File operations run one after another, so pressing X twice quickly can't race with itself.
    private var lastOperation: Task<Void, Never>?

    private var loadTask: Task<Void, Never>?
    /// A photo to select once the folder has loaded (restoring the last session, or after Cmd+R).
    private var pendingPhotoID: String?

    init() {
        let size = defaults.double(forKey: Keys.thumbnailSize)
        thumbnailSize = size > 0 ? size : 180
        let stripSize = defaults.double(forKey: Keys.filmstripSize)
        filmstripCellSize = stripSize > 0 ? stripSize : 96
        groupByDay = defaults.bool(forKey: Keys.groupByDay)
        showsInfo = defaults.bool(forKey: Keys.showsInfo)
        showsFilmstrip = defaults.object(forKey: Keys.showsFilmstrip) as? Bool ?? true
        gridMode = defaults.string(forKey: Keys.gridMode).flatMap(ViewMode.init) ?? .grid
        filter = defaults.string(forKey: Keys.filter).flatMap(PhotoFilter.init) ?? .all
        photoFit = defaults.string(forKey: Keys.photoFit).flatMap(PhotoFit.init) ?? .cover
        viewMode = gridMode
    }

    // MARK: Folder actions

    /// Scans the folder tree and restores the last selected folder and photo.
    func start() async {
        let root = await FolderScanner.folderTree(root: FolderScanner.picturesURL)
        rootFolder = root
        expandedFolders.insert(root.url)

        let savedFolder = defaults.string(forKey: Keys.folder).map { URL(fileURLWithPath: $0) }
        let folder = savedFolder.flatMap { root.find($0)?.url } ?? root.url
        pendingPhotoID = defaults.string(forKey: Keys.photo)
        reveal(folder)
        selectedFolderURL = folder
    }

    /// Cmd+R: re-scan the tree and the current folder, keeping the selection.
    func reload() {
        Task {
            let root = await FolderScanner.folderTree(root: FolderScanner.picturesURL)
            rootFolder = root
            pendingPhotoID = selectedPhotoID
            loadPhotos()
        }
    }

    /// Selects a folder from anywhere (e.g. a subfolder tile), expanding its parents in the sidebar.
    func open(_ folder: FolderNode) {
        reveal(folder.url)
        selectedFolderURL = folder.url
    }

    /// Cmd+↑, like Finder: show the parent folder (but never above ~/Pictures).
    func openParentFolder() {
        guard let root = rootFolder, let current = selectedFolderURL, current != root.url else { return }
        let parent = current.deletingLastPathComponent()
        selectedFolderURL = root.find(parent)?.url ?? root.url
    }

    // MARK: Selection actions

    /// Selects just this photo.
    func select(_ id: String) {
        selectedPhotoID = id
        selectedIDs = [id]
    }

    enum ClickKind { case plain, toggle, range }

    /// A click in the grid or the filmstrip: plain, Cmd (add/remove one) or Shift (range from the
    /// current photo). The last selected photo can't be removed.
    func click(_ id: String, kind: ClickKind) {
        switch kind {
        case .plain:
            select(id)
        case .toggle:
            if !selectedIDs.contains(id) {
                selectedIDs.insert(id)
                selectedPhotoID = id
            } else if selectedIDs.count > 1 {
                selectedIDs.remove(id)
                if selectedPhotoID == id { selectedPhotoID = nearestSelected(to: id) }
            }
        case .range:
            guard let anchor = selectedIndex, let clicked = visiblePhotos.firstIndex(where: { $0.id == id })
            else { return select(id) }
            let range = min(anchor, clicked)...max(anchor, clicked)
            selectedIDs = Set(visiblePhotos[range].map(\.id))  // the current photo stays the anchor
        }
    }

    private func nearestSelected(to id: String) -> String? {
        guard let index = visiblePhotos.firstIndex(where: { $0.id == id }) else { return selectedIDs.first }
        return visiblePhotos.indices
            .filter { selectedIDs.contains(visiblePhotos[$0].id) }
            .min { abs($0 - index) < abs($1 - index) }
            .map { visiblePhotos[$0].id }
    }

    func selectAll() {
        selectedIDs = Set(visiblePhotos.map(\.id))
    }

    func moveSelection(_ direction: GridNavigation.Direction, columns: Int) {
        guard !visiblePhotos.isEmpty else { return }
        guard let current = selectedIndex else { return select(visiblePhotos[0].id) }
        let next = GridNavigation.move(
            direction, from: current,
            sectionSizes: sections.map(\.photos.count), columns: columns)
        select(visiblePhotos[next].id)
    }

    func openPhoto() { viewMode = .photo }
    func closePhoto() { viewMode = gridMode }

    /// ← / → in the single-photo view: the previous or next photo, ignoring day sections.
    func step(by offset: Int) {
        guard let index = selectedIndex else { return }
        let next = min(max(index + offset, 0), visiblePhotos.count - 1)
        select(visiblePhotos[next].id)
    }

    // MARK: Displayed files, copy

    /// The file shown for a photo, and the one Cmd+C and drag use.
    func displayURL(for photo: PhotoGroup) -> URL {
        photo.displayURL(showingRaw: showsRaw)
    }

    /// What copy, drag and marking act on: the selection, in order.
    var targetPhotos: [PhotoGroup] {
        visiblePhotos.filter { selectedIDs.contains($0.id) }
    }

    /// The photos a right-click acts on: the whole selection if the clicked photo is part of it.
    func contextTargets(_ photo: PhotoGroup) -> [PhotoGroup] {
        selectedIDs.contains(photo.id) ? targetPhotos : [photo]
    }

    /// Opens Finder with every file of these photos selected (JPG and RAW).
    func showInFinder(_ photos: [PhotoGroup]) {
        let files = photos.flatMap(\.files)
        guard !files.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    /// ⌘E: opens the photos in the app macOS associates with their files (set it per file type in
    /// Finder's Get Info → Open with → Change All, e.g. Pixelmator Pro for RAF): the RAW when there
    /// is one, otherwise the JPG. Cullich itself never changes the files.
    func openInEditor(_ photos: [PhotoGroup]) {
        for photo in photos { NSWorkspace.shared.open(photo.editURL) }
    }

    /// ⇧⌘R: the selected photos in Finder, or the folder itself when nothing is selected.
    func showSelectionInFinder() {
        if !targetPhotos.isEmpty {
            showInFinder(targetPhotos)
        } else if let folder = selectedFolderURL {
            NSWorkspace.shared.open(folder)
        }
    }

    /// Cmd+C: the displayed files as file URLs, so pasting works in Finder, Messages, Mail and Slack.
    func copySelection() {
        let urls = targetPhotos.map { displayURL(for: $0) as NSURL }
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls)
    }

    // MARK: Zoom

    /// `Z`: 100% around the mouse; at 100% already, back to Fit (or Cover).
    func toggleZoom() {
        zoomsAroundCentre = false
        zoomPercent = zoomPercent == 100 ? nil : 100
    }

    static let maxZoomPercent: Double = 400

    /// Each Zoom In or Zoom Out step: small, so it can stop near any size.
    private static let zoomStep = 1.25

    var canZoomIn: Bool {
        guard isViewingPhoto else { return thumbnailSize < Self.thumbnailSizes.upperBound }
        guard let fitPercent else { return false }
        return (zoomPercent ?? fitPercent) < AppModel.maxZoomPercent
    }

    var canZoomOut: Bool {
        isViewingPhoto ? zoomPercent != nil : thumbnailSize > Self.thumbnailSizes.lowerBound
    }

    /// ⌘+: bigger thumbnails in the grid; in the single-photo view, one step closer around the
    /// middle, up to 400%.
    func zoomIn() {
        guard canZoomIn else { return }
        guard isViewingPhoto, let fitPercent else {
            thumbnailSize = min(thumbnailSize * Self.zoomStep, Self.thumbnailSizes.upperBound)
            return
        }
        zoomsAroundCentre = true
        zoomPercent = min((zoomPercent ?? fitPercent) * Self.zoomStep, AppModel.maxZoomPercent)
    }

    /// ⌘−: smaller thumbnails in the grid; in the single-photo view, one step further around the
    /// middle, and down at the Fit (or Cover) size the zoom ends.
    func zoomOut() {
        guard canZoomOut else { return }
        guard isViewingPhoto, let zoomPercent else {
            thumbnailSize = max(thumbnailSize / Self.zoomStep, Self.thumbnailSizes.lowerBound)
            return
        }
        zoomsAroundCentre = true
        let percent = zoomPercent / Self.zoomStep
        self.zoomPercent = percent <= (fitPercent ?? 0) + 0.5 ? nil : percent
    }

    // MARK: Marking actions

    /// `P` / `.`: favorite the selection, or unfavorite it if it's all favorites already.
    func toggleFavorite() {
        mark { photos in photos.allSatisfy { $0.mark == .favorite } ? .unmarked : .favorite }
    }

    /// `X`: reject the selection (move to `_rejected/`), or bring it back if it's all rejected already.
    func toggleReject() {
        mark { photos in photos.allSatisfy { $0.mark == .rejected } ? .unmarked : .rejected }
    }

    /// Whether the favorite and reject buttons show filled icons (and so undo the mark when clicked).
    var selectionIsAllFavorite: Bool {
        let photos = targetPhotos
        return !photos.isEmpty && photos.allSatisfy { $0.mark == .favorite }
    }

    var selectionIsAllRejected: Bool {
        let photos = targetPhotos
        return !photos.isEmpty && photos.allSatisfy { $0.mark == .rejected }
    }

    /// `U`: no favorite, not rejected.
    func unmark() {
        mark { _ in .unmarked }
    }

    func undo() {
        enqueue { [self] in
            guard let steps = undoStack.popLast() else { return }
            let reverse = await run(steps)
            if !reverse.isEmpty { redoStack.append(reverse) }
            selectChanged(steps)
        }
    }

    func redo() {
        enqueue { [self] in
            guard let steps = redoStack.popLast() else { return }
            let reverse = await run(steps)
            if !reverse.isEmpty { undoStack.append(reverse) }
            selectChanged(steps)
        }
    }

    var countsText: AttributedString {
        let favorites = photos.count { $0.mark == .favorite }
        let rejected = photos.count(where: \.isRejected)
        return AttributedString(
            localized: "^[\(photos.count) photo](inflect: true) · \(favorites) ♥ · \(rejected) rejected")
    }

    // MARK: Private: marking

    /// One file change: put `group` into `mark`.
    private struct MarkStep {
        var group: PhotoGroup
        var mark: Mark
    }

    /// Marks the selected photos. `decide` picks the new mark from their state *when the change runs*
    /// (after any earlier changes still in progress), so toggles stay correct when pressed quickly.
    private func mark(_ decide: @escaping ([PhotoGroup]) -> Mark) {
        let ids = targetPhotos.map(\.id)
        guard !ids.isEmpty else { return }

        enqueue { [self] in
            let groups = ids.compactMap { id in photos.first { $0.id == id } }
            guard !groups.isEmpty else { return }
            let mark = decide(groups)
            let steps = groups.filter { $0.mark != mark }.map { MarkStep(group: $0, mark: mark) }
            let reverse = await run(steps)
            if !reverse.isEmpty {
                undoStack.append(reverse)
                redoStack = []
            }
        }
    }

    private func enqueue(_ work: @escaping @MainActor () async -> Void) {
        let previous = lastOperation
        lastOperation = Task {
            await previous?.value
            await work()
        }
    }

    /// Applies the steps in order and updates `photos`. Returns the steps that reverse the ones that
    /// succeeded. Stops at the first failure and shows it.
    private func run(_ steps: [MarkStep]) async -> [MarkStep] {
        var reverse: [MarkStep] = []
        for step in steps {
            do {
                let updated = try await FileOperations.apply(step.mark, to: step.group)
                replace(step.group, with: updated)
                reverse.append(MarkStep(group: updated, mark: step.group.mark))
            } catch {
                errorMessage = error.localizedDescription
                break
            }
        }
        return reverse
    }

    /// Swaps in the updated photo at the same position, so the grid doesn't jump.
    private func replace(_ old: PhotoGroup, with new: PhotoGroup) {
        for (from, to) in zip(old.files, new.files) where from != to {
            CacheKey.fileMoved(from: from, to: to)
        }
        // By id; or, if the folder was reloaded since (ids come from the location then), by file.
        let oldFiles = Set(old.files)
        guard
            let index = photos.firstIndex(where: { $0.id == old.id })
                ?? photos.firstIndex(where: { !oldFiles.isDisjoint(with: $0.files) })
        else { return }  // another folder is showing; the files have still changed on disk
        photos[index] = new.updated(
            id: photos[index].id, files: new.files,
            isRejected: new.isRejected, isFavorite: new.isFavorite)
    }

    /// After undo/redo, show the photo that changed, if it's visible.
    private func selectChanged(_ steps: [MarkStep]) {
        guard let id = steps.first?.group.id, visiblePhotos.contains(where: { $0.id == id }) else { return }
        select(id)
    }

    // MARK: Private: loading

    /// Lists the selected folder. In the photo view (another folder picked in the sidebar while it's
    /// shown), it stays in the photo view and opens the folder's first photo, unless the folder has
    /// none (e.g. a year folder), which goes back to the grid with its subfolder tiles.
    private func loadPhotos() {
        loadTask?.cancel()
        let restoreID = pendingPhotoID
        pendingPhotoID = nil
        let staysInPhotoView = isViewingPhoto
        guard let folder = selectedFolderURL else {
            photos = []
            viewMode = gridMode
            return
        }
        isLoading = true  // before `photos`, so rebuildVisible doesn't leave the photo view meanwhile
        isReadingDates = true
        photos = []
        selectedPhotoID = nil
        selectedIDs = []

        // A Task created here runs on the main actor; the `await`ed scanner functions are
        // `@concurrent`, so the slow work happens on background threads.
        loadTask = Task {
            // 1. List files: fast. Show them in name order right away.
            let byName = await FolderScanner.photos(in: folder)
            guard !Task.isCancelled else { return }
            photos = byName
            isLoading = false
            if let restored = visiblePhotos.first(where: { $0.id == restoreID }) { select(restored.id) }
            if staysInPhotoView && visiblePhotos.isEmpty { viewMode = gridMode }
            orderVersion += 1

            // 2. Read all EXIF dates in parallel, then re-sort once.
            let byDate = CaptureDates.sorted(await CaptureDates.withCaptureDates(byName))
            guard !Task.isCancelled else { return }
            isReadingDates = false  // before `photos`, so its didSet builds day sections
            // Marks may have changed while dates were read: keep the current version of each photo.
            let current = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            photos = byDate.map { dated in
                guard var photo = current[dated.id] else { return dated }
                photo.captureDate = dated.captureDate
                return photo
            }
            // The first photo by date, so it's picked only now that they're sorted.
            if selectedPhotoID == nil, let first = visiblePhotos.first { select(first.id) }
            orderVersion += 1
        }
    }

    /// Re-applies the filter and day sections, and keeps the selection on visible photos.
    /// If the current photo disappeared (e.g. unfavorited under the Favorites filter), the photo
    /// that took its place is selected. With nothing selected (a folder just opened), nothing is.
    private func rebuildVisible() {
        let oldIndex = selectedIndex
        visiblePhotos = photos.filter(filter.matches)
        // Day headers only make sense once dates are known.
        sections = DaySections.make(visiblePhotos, byDay: groupByDay && !isReadingDates)

        let visibleIDs = Set(visiblePhotos.map(\.id))
        selectedIDs.formIntersection(visibleIDs)
        if let current = selectedPhotoID, visibleIDs.contains(current) { return }
        if visiblePhotos.isEmpty {
            selectedPhotoID = nil
            if isViewingPhoto && !isLoading { viewMode = gridMode }
        } else if let oldIndex {
            select(visiblePhotos[min(oldIndex, visiblePhotos.count - 1)].id)
        } else {
            selectedPhotoID = nil
        }
    }

    /// Expands every ancestor of `url` in the sidebar.
    private func reveal(_ url: URL) {
        guard let root = rootFolder else { return }
        var current = url.deletingLastPathComponent()
        while current.path.count >= root.url.path.count {
            if let node = root.find(current) { expandedFolders.insert(node.url) }
            current = current.deletingLastPathComponent()
        }
    }
}
