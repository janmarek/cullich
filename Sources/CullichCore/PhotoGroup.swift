import Foundation

/// File extensions the app understands, lowercased. Everything else is ignored.
public enum PhotoFormats {
    /// In order of preference when a group somehow has several.
    public static let preview = ["jpg", "jpeg", "heic", "heif"]
    /// RAW formats of the well-known camera brands. Rendering them relies on macOS's own RAW support
    /// (`CIRAWFilter`), which covers almost all cameras of these brands; brand-new models arrive with
    /// macOS updates, and until then the camera's embedded preview is shown instead.
    public static let raw = [
        "raf",                // Fujifilm
        "cr2", "cr3", "crw",  // Canon
        "nef", "nrw",         // Nikon
        "arw", "srf", "sr2",  // Sony
        "orf",                // Olympus / OM System
        "rw2", "raw", "rwl",  // Panasonic, Leica
        "pef",                // Pentax
        "dng",                // Adobe DNG: iPhone ProRAW, Leica, Pentax, Ricoh, DJI…
        "srw",                // Samsung
        "3fr", "fff",         // Hasselblad
        "iiq",                // Phase One
        "x3f",                // Sigma
        "mrw",                // Minolta
    ]

    public static func isPreview(_ url: URL) -> Bool { preview.contains(url.pathExtension.lowercased()) }
    public static func isRaw(_ url: URL) -> Bool { raw.contains(url.pathExtension.lowercased()) }
    public static func isPhoto(_ url: URL) -> Bool { isPreview(url) || isRaw(url) }
}

/// The Finder tag that marks a favorite.
public let favoriteTag = "Favorite"

/// One file found on disk, with the bits of metadata the scanner already read.
public struct ScannedFile: Sendable, Hashable {
    public var url: URL
    public var tagNames: [String]
    public var creationDate: Date?

    public init(url: URL, tagNames: [String] = [], creationDate: Date? = nil) {
        self.url = url
        self.tagNames = tagNames
        self.creationDate = creationDate
    }
}

/// One photo in the UI: all files in one folder that share a base name (e.g. DSCF1234.JPG + DSCF1234.RAF).
public struct PhotoGroup: Identifiable, Sendable, Hashable {
    /// Folder path + lowercased base name. Unique within the app.
    public let id: String
    /// The base name as it appears on disk, e.g. "DSCF1234".
    public let baseName: String
    /// Every file in the group. They always move and get tagged together.
    public let files: [URL]
    /// The JPG/JPEG/HEIC, if any.
    public let previewURL: URL?
    /// The RAF/CR2, if any.
    public let rawURL: URL?
    /// True when the files live in `_rejected/`.
    public let isRejected: Bool
    /// True when any file in the group has the `Favorite` Finder tag.
    public let isFavorite: Bool
    /// File creation date, the last fallback for sorting.
    public let creationDate: Date?
    /// Filled in later by `CaptureDates`, so the first render doesn't wait for EXIF.
    public var captureDate: Date?

    /// The file "Open in Editor" opens: the RAW when there is one, otherwise the JPG (or HEIC).
    public var editURL: URL { rawURL ?? displayURL }

    /// The file the app shows by default: the JPG, or the RAW for RAW-only photos.
    public var displayURL: URL { previewURL ?? rawURL ?? files[0] }

    /// The file to show, copy and drag. With `showingRaw` (the `R` key), the RAW when there is one.
    public func displayURL(showingRaw: Bool) -> URL {
        showingRaw ? (rawURL ?? displayURL) : displayURL
    }

    /// "JPG", "RAF", "JPG+RAF", "HEIC"… using the real extensions.
    public var badge: String {
        [previewURL, rawURL].compactMap { $0?.pathExtension.uppercased() }.joined(separator: "+")
    }

    public init(id: String, baseName: String, files: [URL], previewURL: URL?, rawURL: URL?,
                isRejected: Bool, isFavorite: Bool, creationDate: Date?, captureDate: Date? = nil) {
        self.id = id
        self.baseName = baseName
        self.files = files
        self.previewURL = previewURL
        self.rawURL = rawURL
        self.isRejected = isRejected
        self.isFavorite = isFavorite
        self.creationDate = creationDate
        self.captureDate = captureDate
    }
}

extension PhotoGroup {
    /// The same photo after its files moved or its tag changed. `files` must be in the same order
    /// as before. Keeps `id` (unless given), so selection and undo can still find the photo.
    public func updated(id: String? = nil, files newFiles: [URL], isRejected: Bool, isFavorite: Bool) -> PhotoGroup {
        func mapped(_ url: URL?) -> URL? {
            url.flatMap { files.firstIndex(of: $0) }.map { newFiles[$0] }
        }
        let preview = mapped(previewURL), raw = mapped(rawURL)
        let main = preview ?? raw ?? newFiles[0]
        return PhotoGroup(id: id ?? self.id, baseName: main.deletingPathExtension().lastPathComponent,
                          files: newFiles, previewURL: preview, rawURL: raw, isRejected: isRejected,
                          isFavorite: isFavorite, creationDate: creationDate, captureDate: captureDate)
    }
}

public enum PhotoGrouping {
    /// Groups files from ONE folder by base name, case-insensitively. Non-photo files are dropped.
    /// The result is sorted naturally by name; `CaptureDates.sorted` re-sorts it by date later.
    public static func groups(from files: [ScannedFile], isRejected: Bool) -> [PhotoGroup] {
        let photos = files.filter { PhotoFormats.isPhoto($0.url) }
        // Dictionary(grouping:) is like lodash groupBy.
        let byName = Dictionary(grouping: photos) {
            $0.url.deletingPathExtension().lastPathComponent.lowercased()
        }

        let groups = byName.map { key, members -> PhotoGroup in
            let sorted = members.sorted { $0.url.lastPathComponent < $1.url.lastPathComponent }
            let preview = firstMatch(in: sorted, preferring: PhotoFormats.preview)
            let raw = firstMatch(in: sorted, preferring: PhotoFormats.raw)
            let main = preview ?? raw ?? sorted[0]
            let folder = main.url.deletingLastPathComponent().path
            return PhotoGroup(
                id: folder + "/" + key,
                baseName: main.url.deletingPathExtension().lastPathComponent,
                files: sorted.map(\.url),
                previewURL: preview?.url,
                rawURL: raw?.url,
                isRejected: isRejected,
                isFavorite: sorted.contains { $0.tagNames.contains(favoriteTag) },
                creationDate: main.creationDate
            )
        }
        return groups.sorted(by: CaptureDates.nameOrder)
    }

    private static func firstMatch(in files: [ScannedFile], preferring extensions: [String]) -> ScannedFile? {
        for ext in extensions {
            if let file = files.first(where: { $0.url.pathExtension.lowercased() == ext }) { return file }
        }
        return nil
    }
}

/// The toolbar filter. `.all` includes rejected photos (the grid dims them).
public enum PhotoFilter: String, CaseIterable, Sendable {
    case all, favorites, unmarked, rejected

    public func matches(_ photo: PhotoGroup) -> Bool {
        switch self {
        case .all: true
        case .favorites: photo.mark == .favorite
        case .unmarked: photo.mark == .unmarked
        case .rejected: photo.mark == .rejected
        }
    }
}
