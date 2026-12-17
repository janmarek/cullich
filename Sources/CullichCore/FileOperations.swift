import Foundation

public enum Mark: Sendable, Equatable {
    case unmarked, favorite, rejected
}

extension PhotoGroup {
    public var mark: Mark {
        if isRejected { return .rejected }
        return isFavorite ? .favorite : .unmarked
    }
}

public enum FileOperations {
    public struct Failure: LocalizedError {
        public let errorDescription: String?
    }

    @concurrent
    public static func apply(_ mark: Mark, to group: PhotoGroup) async throws -> PhotoGroup {
        try applyNow(mark, to: group)
    }

    static func applyNow(_ mark: Mark, to group: PhotoGroup) throws -> PhotoGroup {
        var files = group.files
        var moves: [(from: URL, to: URL)] = []
        let shouldBeRejected = mark == .rejected

        if shouldBeRejected != group.isRejected {
            let folder = files[0].deletingLastPathComponent()
            let destination =
                shouldBeRejected
                ? folder.appending(path: FolderScanner.rejectedFolderName, directoryHint: .isDirectory)
                : folder.deletingLastPathComponent()
            moves = try moveTogether(files, to: destination)
            files = moves.map(\.to)
        }

        do {
            try setFavoriteTag(mark == .favorite, on: files)
        } catch {
            moveBack(moves)
            throw error
        }
        return group.updated(files: files, isRejected: shouldBeRejected, isFavorite: mark == .favorite)
    }

    static func setFavoriteTag(_ favorite: Bool, on files: [URL]) throws {
        var changed: [(url: URL, oldTags: [String])] = []
        do {
            for file in files {
                let tags = try tagNames(of: file)
                let newTags =
                    favorite
                    ? (tags.contains(favoriteTag) ? tags : tags + [favoriteTag])
                    : tags.filter { $0 != favoriteTag }
                guard newTags != tags else { continue }
                try setTagNames(newTags, on: file)
                changed.append((file, tags))
            }
        } catch {
            for (file, oldTags) in changed.reversed() { try? setTagNames(oldTags, on: file) }
            throw error
        }
    }

    static func tagNames(of url: URL) throws -> [String] {
        var url = url
        url.removeAllCachedResourceValues()  // URLs cache resource values; we want what's on disk now
        return try url.resourceValues(forKeys: [.tagNamesKey]).tagNames ?? []
    }

    static func setTagNames(_ tags: [String], on url: URL) throws {
        var url = url
        var values = URLResourceValues()
        values.tagNames = tags
        try url.setResourceValues(values)
    }

    // Never overwrites: moveItem fails rather than replace an existing file.
    static func moveTogether(_ files: [URL], to folder: URL) throws -> [(from: URL, to: URL)] {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destinations = freeDestinations(for: files, in: folder)

        var moved: [(from: URL, to: URL)] = []
        for (file, destination) in zip(files, destinations) {
            do {
                try fileManager.moveItem(at: file, to: destination)
                moved.append((file, destination))
            } catch {
                moveBack(moved)
                throw Failure(
                    errorDescription:
                        "Couldn't move \(file.lastPathComponent) to \(folder.lastPathComponent): \(error.localizedDescription)"
                )
            }
        }
        return moved
    }

    // If any name is taken, all files get one suffix (`DSCF1234 (2).JPG` + `DSCF1234 (2).RAF`), so it stays one group.
    static func freeDestinations(for files: [URL], in folder: URL) -> [URL] {
        var number = 1
        while true {
            let candidates = files.map { file in
                let base = file.deletingPathExtension().lastPathComponent
                let suffix = number == 1 ? "" : " (\(number))"
                return folder.appending(path: "\(base)\(suffix).\(file.pathExtension)")
            }
            if !candidates.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                return candidates
            }
            number += 1
        }
    }

    static func moveBack(_ moves: [(from: URL, to: URL)]) {
        for move in moves.reversed() {
            try? FileManager.default.moveItem(at: move.to, to: move.from)
        }
    }
}
