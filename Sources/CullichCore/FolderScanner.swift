import Foundation

/// A folder in the sidebar tree.
public struct FolderNode: Identifiable, Sendable, Hashable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let children: [FolderNode]

    public init(url: URL, name: String, children: [FolderNode]) {
        self.url = url
        self.name = name
        self.children = children
    }

    /// Depth-first search for a folder by URL.
    public func find(_ target: URL) -> FolderNode? {
        // Compare paths, not URLs: URLs for the same folder may differ by a trailing slash.
        if url.standardizedFileURL.path == target.standardizedFileURL.path { return self }
        for child in children {
            if let found = child.find(target) { return found }
        }
        return nil
    }
}

/// Read-only scanning of folders. Never writes anything.
public enum FolderScanner {
    public static let rejectedFolderName = "_rejected"

    /// The only root the app shows: ~/Pictures. For development, `scripts/run-sample.sh` sets
    /// `CULLICH_PICTURES` to a temporary copy of `SamplePictures/` instead.
    public static var picturesURL: URL {
        if let override = sampleRoot { return URL(filePath: override, directoryHint: .isDirectory) }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: "Pictures", directoryHint: .isDirectory)
    }

    /// The `CULLICH_PICTURES` folder, if set.
    private static var sampleRoot: String? {
        ProcessInfo.processInfo.environment["CULLICH_PICTURES"].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// True when the app runs on a sample copy instead of ~/Pictures.
    public static var isSampleRun: Bool { sampleRoot != nil }

    // MARK: Sidebar tree

    /// Builds the whole folder tree below `root`. Skips packages (Photos Library), hidden folders and `_rejected/`.
    /// `@concurrent` makes sure this runs on a background thread, even when called from the UI.
    @concurrent
    public static func folderTree(root: URL) async -> FolderNode {
        buildNode(url: root, name: root.lastPathComponent, isRoot: true)
    }

    private static func buildNode(url: URL, name: String, isRoot: Bool) -> FolderNode {
        let children = subfolders(of: url).map { buildNode(url: $0, name: $0.lastPathComponent, isRoot: false) }
        return FolderNode(url: url, name: name, children: sortFolders(children, isRoot: isRoot))
    }

    /// Visible, non-package subfolders, excluding `_rejected`.
    static func subfolders(of url: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey]
        let items =
            (try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return items.filter { item in
            guard let values = try? item.resourceValues(forKeys: Set(keys)) else { return false }
            return values.isDirectory == true
                && values.isPackage != true
                && item.lastPathComponent.lowercased() != rejectedFolderName
        }
    }

    /// At the root, year folders come newest first, then everything else A–Z.
    /// Deeper down, everything is A–Z with natural number ordering ("4-x" before "12-x").
    public static func sortFolders(_ nodes: [FolderNode], isRoot: Bool) -> [FolderNode] {
        nodes.sorted { a, b in
            if isRoot {
                let aYear = isYear(a.name)
                let bYear = isYear(b.name)
                if aYear && bYear { return a.name > b.name }
                if aYear != bYear { return aYear }
            }
            // localizedStandardCompare is Finder's sort: case-insensitive and numbers by value.
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func isYear(_ name: String) -> Bool {
        name.count == 4 && name.allSatisfy(\.isNumber)
    }

    // MARK: Photos in a folder

    /// All photo groups in `folder` plus those in `folder/_rejected/`, as one list sorted by name.
    @concurrent
    public static func photos(in folder: URL) async -> [PhotoGroup] {
        let normal = PhotoGrouping.groups(from: files(in: folder), isRejected: false)
        let rejectedURL = folder.appending(path: rejectedFolderName, directoryHint: .isDirectory)
        let rejected = PhotoGrouping.groups(from: files(in: rejectedURL), isRejected: true)
        return (normal + rejected).sorted(by: CaptureDates.nameOrder)
    }

    /// Visible regular files in a folder, with tags and creation dates read in the same pass.
    static func files(in folder: URL) -> [ScannedFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .tagNamesKey, .creationDateKey]
        let items =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return items.compactMap { item in
            guard PhotoFormats.isPhoto(item),
                let values = try? item.resourceValues(forKeys: Set(keys)),
                values.isRegularFile == true
            else { return nil }
            return ScannedFile(url: item, tagNames: values.tagNames ?? [], creationDate: values.creationDate)
        }
    }
}
