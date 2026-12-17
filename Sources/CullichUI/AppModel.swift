import AppKit
import CullichCore
import Foundation
import Observation

enum ViewMode: String, CaseIterable {
    case grid, compact, photo
}

enum PhotoFit: String {
    case fit
    case cover
}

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

    private(set) var photos: [PhotoGroup] = [] { didSet { rebuildVisible() } }
    private(set) var visiblePhotos: [PhotoGroup] = []
    private(set) var sections: [PhotoSection] = []
    private(set) var isLoading = false
    private(set) var isReadingDates = false
    private(set) var orderVersion = 0

    // MARK: Selection

    private(set) var selectedPhotoID: String? {
        didSet { defaults.set(selectedPhotoID, forKey: Keys.photo) }
    }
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
                    viewMode = oldValue
                    return
                }
                selectedIDs = [current]
            } else {
                gridMode = viewMode
                zoomPercent = nil
            }
        }
    }
    private(set) var gridMode: ViewMode {
        didSet { defaults.set(gridMode.rawValue, forKey: Keys.gridMode) }
    }
    var isViewingPhoto: Bool { viewMode == .photo }

    var showsFilmstrip: Bool {
        didSet { defaults.set(showsFilmstrip, forKey: Keys.showsFilmstrip) }
    }
    var filmstripCellSize: Double {
        didSet { defaults.set(filmstripCellSize, forKey: Keys.filmstripSize) }
    }
    static let filmstripCellSizes: ClosedRange<Double> = 48...240
    var showsInfo: Bool {
        didSet { defaults.set(showsInfo, forKey: Keys.showsInfo) }
    }
    var photoFit: PhotoFit {
        didSet {
            defaults.set(photoFit.rawValue, forKey: Keys.photoFit)
            zoomPercent = nil
        }
    }
    var zoomPercent: Double?
    var fitPercent: Double?
    private(set) var zoomsAroundCentre = false

    // MARK: View options (persisted)

    var thumbnailSize: Double {
        didSet { defaults.set(thumbnailSize, forKey: Keys.thumbnailSize) }
    }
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
            orderVersion += 1
        }
    }

    var showsRaw = false

    // MARK: Marking

    var errorMessage: String?
    private var undoStack: [[MarkStep]] = []
    private var redoStack: [[MarkStep]] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    /// File operations run one after another, so pressing X twice quickly can't race with itself.
    private var lastOperation: Task<Void, Never>?

    private var loadTask: Task<Void, Never>?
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

    func reload() {
        Task {
            let root = await FolderScanner.folderTree(root: FolderScanner.picturesURL)
            rootFolder = root
            pendingPhotoID = selectedPhotoID
            loadPhotos()
        }
    }

    func open(_ folder: FolderNode) {
        reveal(folder.url)
        selectedFolderURL = folder.url
    }

    func openParentFolder() {
        guard let root = rootFolder, let current = selectedFolderURL, current != root.url else { return }
        let parent = current.deletingLastPathComponent()
        selectedFolderURL = root.find(parent)?.url ?? root.url
    }

    // MARK: Selection actions

    func select(_ id: String) {
        selectedPhotoID = id
        selectedIDs = [id]
    }

    enum ClickKind { case plain, toggle, range }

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
            selectedIDs = Set(visiblePhotos[range].map(\.id))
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

    func step(by offset: Int) {
        guard let index = selectedIndex else { return }
        let next = min(max(index + offset, 0), visiblePhotos.count - 1)
        select(visiblePhotos[next].id)
    }

    // MARK: Displayed files, copy

    func displayURL(for photo: PhotoGroup) -> URL {
        photo.displayURL(showingRaw: showsRaw)
    }

    var targetPhotos: [PhotoGroup] {
        visiblePhotos.filter { selectedIDs.contains($0.id) }
    }

    func contextTargets(_ photo: PhotoGroup) -> [PhotoGroup] {
        selectedIDs.contains(photo.id) ? targetPhotos : [photo]
    }

    func showInFinder(_ photos: [PhotoGroup]) {
        let files = photos.flatMap(\.files)
        guard !files.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    /// ⌘E: opens the app macOS associates with the file type (set in Finder's Get Info → Open with → Change All).
    func openInEditor(_ photos: [PhotoGroup]) {
        for photo in photos { NSWorkspace.shared.open(photo.editURL) }
    }

    func showSelectionInFinder() {
        if !targetPhotos.isEmpty {
            showInFinder(targetPhotos)
        } else if let folder = selectedFolderURL {
            NSWorkspace.shared.open(folder)
        }
    }

    func copySelection() {
        let urls = targetPhotos.map { displayURL(for: $0) as NSURL }
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls)
    }

    // MARK: Zoom

    func toggleZoom() {
        zoomsAroundCentre = false
        zoomPercent = zoomPercent == 100 ? nil : 100
    }

    static let maxZoomPercent: Double = 400

    private static let zoomStep = 1.25

    var canZoomIn: Bool {
        guard isViewingPhoto else { return thumbnailSize < Self.thumbnailSizes.upperBound }
        guard let fitPercent else { return false }
        return (zoomPercent ?? fitPercent) < AppModel.maxZoomPercent
    }

    var canZoomOut: Bool {
        isViewingPhoto ? zoomPercent != nil : thumbnailSize > Self.thumbnailSizes.lowerBound
    }

    func zoomIn() {
        guard canZoomIn else { return }
        guard isViewingPhoto, let fitPercent else {
            thumbnailSize = min(thumbnailSize * Self.zoomStep, Self.thumbnailSizes.upperBound)
            return
        }
        zoomsAroundCentre = true
        zoomPercent = min((zoomPercent ?? fitPercent) * Self.zoomStep, AppModel.maxZoomPercent)
    }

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

    func toggleFavorite() {
        mark { photos in photos.allSatisfy { $0.mark == .favorite } ? .unmarked : .favorite }
    }

    func toggleReject() {
        mark { photos in photos.allSatisfy { $0.mark == .rejected } ? .unmarked : .rejected }
    }

    var selectionIsAllFavorite: Bool {
        let photos = targetPhotos
        return !photos.isEmpty && photos.allSatisfy { $0.mark == .favorite }
    }

    var selectionIsAllRejected: Bool {
        let photos = targetPhotos
        return !photos.isEmpty && photos.allSatisfy { $0.mark == .rejected }
    }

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

    private struct MarkStep {
        var group: PhotoGroup
        var mark: Mark
    }

    // `decide` reads the photos' state when the queued change runs, so quick toggles stay correct.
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

    private func replace(_ old: PhotoGroup, with new: PhotoGroup) {
        for (from, to) in zip(old.files, new.files) where from != to {
            CacheKey.fileMoved(from: from, to: to)
        }
        // If the folder was reloaded since, ids come from the files' location: match by file then.
        let oldFiles = Set(old.files)
        guard
            let index = photos.firstIndex(where: { $0.id == old.id })
                ?? photos.firstIndex(where: { !oldFiles.isDisjoint(with: $0.files) })
        else { return }
        photos[index] = new.updated(
            id: photos[index].id, files: new.files,
            isRejected: new.isRejected, isFavorite: new.isFavorite)
    }

    private func selectChanged(_ steps: [MarkStep]) {
        guard let id = steps.first?.group.id, visiblePhotos.contains(where: { $0.id == id }) else { return }
        select(id)
    }

    // MARK: Private: loading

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

        loadTask = Task {
            let byName = await FolderScanner.photos(in: folder)
            guard !Task.isCancelled else { return }
            photos = byName
            isLoading = false
            if let restored = visiblePhotos.first(where: { $0.id == restoreID }) { select(restored.id) }
            if staysInPhotoView && visiblePhotos.isEmpty { viewMode = gridMode }
            orderVersion += 1

            let byDate = CaptureDates.sorted(await CaptureDates.withCaptureDates(byName))
            guard !Task.isCancelled else { return }
            isReadingDates = false  // before `photos`, so its didSet builds day sections
            let current = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            photos = byDate.map { dated in
                guard var photo = current[dated.id] else { return dated }
                photo.captureDate = dated.captureDate
                return photo
            }
            if selectedPhotoID == nil, let first = visiblePhotos.first { select(first.id) }
            orderVersion += 1
        }
    }

    private func rebuildVisible() {
        let oldIndex = selectedIndex
        visiblePhotos = photos.filter(filter.matches)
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

    private func reveal(_ url: URL) {
        guard let root = rootFolder else { return }
        var current = url.deletingLastPathComponent()
        while current.path.count >= root.url.path.count {
            if let node = root.find(current) { expandedFolders.insert(node.url) }
            current = current.deletingLastPathComponent()
        }
    }
}
