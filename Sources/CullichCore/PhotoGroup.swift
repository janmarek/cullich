import Foundation

public enum PhotoFormats {
    /// In order of preference when a group somehow has several.
    public static let preview = ["jpg", "jpeg", "heic", "heif"]
    /// macOS's RAW support covers these brands; new models arrive with macOS updates (embedded preview until then).
    public static let raw = [
        "raf",  // Fujifilm
        "cr2", "cr3", "crw",  // Canon
        "nef", "nrw",  // Nikon
        "arw", "srf", "sr2",  // Sony
        "orf",  // Olympus / OM System
        "rw2", "raw", "rwl",  // Panasonic, Leica
        "pef",  // Pentax
        "dng",  // Adobe DNG: iPhone ProRAW, Leica, Pentax, Ricoh, DJI…
        "srw",  // Samsung
        "3fr", "fff",  // Hasselblad
        "iiq",  // Phase One
        "x3f",  // Sigma
        "mrw",  // Minolta
    ]

    public static func isPreview(_ url: URL) -> Bool { preview.contains(url.pathExtension.lowercased()) }
    public static func isRaw(_ url: URL) -> Bool { raw.contains(url.pathExtension.lowercased()) }
    public static func isPhoto(_ url: URL) -> Bool { isPreview(url) || isRaw(url) }
}

public let favoriteTag = "Favorite"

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

public struct PhotoGroup: Identifiable, Sendable, Hashable {
    public let id: String
    public let baseName: String
    public let files: [URL]
    public let previewURL: URL?
    public let rawURL: URL?
    public let isRejected: Bool
    public let isFavorite: Bool
    public let creationDate: Date?
    public var captureDate: Date?

    public var editURL: URL { rawURL ?? displayURL }

    public var displayURL: URL { previewURL ?? rawURL ?? files[0] }

    public func displayURL(showingRaw: Bool) -> URL {
        showingRaw ? (rawURL ?? displayURL) : displayURL
    }

    /// "JPG", "RAF", "JPG+RAF", "HEIC"… using the real extensions.
    public var badge: String {
        [previewURL, rawURL].compactMap { $0?.pathExtension.uppercased() }.joined(separator: "+")
    }

    public init(
        id: String, baseName: String, files: [URL], previewURL: URL?, rawURL: URL?,
        isRejected: Bool, isFavorite: Bool, creationDate: Date?, captureDate: Date? = nil
    ) {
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
    public func updated(id: String? = nil, files newFiles: [URL], isRejected: Bool, isFavorite: Bool) -> PhotoGroup {
        func mapped(_ url: URL?) -> URL? {
            url.flatMap { files.firstIndex(of: $0) }.map { newFiles[$0] }
        }
        let preview = mapped(previewURL)
        let raw = mapped(rawURL)
        let main = preview ?? raw ?? newFiles[0]
        return PhotoGroup(
            id: id ?? self.id, baseName: main.deletingPathExtension().lastPathComponent,
            files: newFiles, previewURL: preview, rawURL: raw, isRejected: isRejected,
            isFavorite: isFavorite, creationDate: creationDate, captureDate: captureDate)
    }
}

public enum PhotoGrouping {
    public static func groups(from files: [ScannedFile], isRejected: Bool) -> [PhotoGroup] {
        let photos = files.filter { PhotoFormats.isPhoto($0.url) }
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
