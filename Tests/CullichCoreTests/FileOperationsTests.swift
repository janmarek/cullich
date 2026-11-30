import Foundation
import Testing

@testable import CullichCore

struct FileOperationsTests {
    private func group(in temp: TempFolder, _ folder: String = "shoot", named name: String) async throws -> PhotoGroup {
        let groups = await FolderScanner.photos(in: temp.url.appending(path: folder))
        return try #require(groups.first { $0.baseName == name })
    }

    private func tags(_ url: URL) throws -> [String] { try FileOperations.tagNames(of: url) }

    private func exists(_ temp: TempFolder, _ path: String) -> Bool {
        FileManager.default.fileExists(atPath: temp.url.appending(path: path).path)
    }

    @Test func favoriteTagsEveryFileAndKeepsOtherTags() async throws {
        let temp = try TempFolder()
        let jpg = try temp.file("shoot/DSCF1.JPG")
        let raf = try temp.file("shoot/DSCF1.RAF")
        try FileOperations.setTagNames(["Red", "Work"], on: jpg)

        let favorite = try await FileOperations.apply(.favorite, to: group(in: temp, named: "DSCF1"))
        #expect(favorite.isFavorite)
        #expect(try tags(jpg) == ["Red", "Work", "Favorite"])
        #expect(try tags(raf) == ["Favorite"])

        let unmarked = try await FileOperations.apply(.unmarked, to: favorite)
        #expect(!unmarked.isFavorite)
        #expect(try tags(jpg) == ["Red", "Work"])
        #expect(try tags(raf) == [])
    }

    @Test func rejectMovesWholeGroupAndRemovesFavorite() async throws {
        let temp = try TempFolder()
        try temp.file("shoot/DSCF1.JPG")
        try temp.file("shoot/dscf1.raf")
        try temp.file("shoot/DSCF2.JPG")
        let favorite = try await FileOperations.apply(.favorite, to: group(in: temp, named: "DSCF1"))

        let rejected = try await FileOperations.apply(.rejected, to: favorite)
        #expect(rejected.isRejected && !rejected.isFavorite)
        #expect(rejected.id == favorite.id)  // same photo for selection and undo
        #expect(exists(temp, "shoot/_rejected/DSCF1.JPG") && exists(temp, "shoot/_rejected/dscf1.raf"))
        #expect(!exists(temp, "shoot/DSCF1.JPG") && !exists(temp, "shoot/dscf1.raf"))
        #expect(rejected.files.allSatisfy { try! tags($0).isEmpty })
        #expect(rejected.previewURL?.lastPathComponent == "DSCF1.JPG")
        #expect(rejected.rawURL?.lastPathComponent == "dscf1.raf")

        // The scanner agrees.
        let rescanned = try await group(in: temp, named: "DSCF1")
        #expect(rescanned.isRejected)
    }

    @Test func unrejectMovesBack() async throws {
        let temp = try TempFolder()
        try temp.file("shoot/_rejected/DSCF1.JPG")
        try temp.file("shoot/_rejected/DSCF1.RAF")

        let back = try await FileOperations.apply(.unmarked, to: group(in: temp, named: "DSCF1"))
        #expect(!back.isRejected)
        #expect(exists(temp, "shoot/DSCF1.JPG") && exists(temp, "shoot/DSCF1.RAF"))
        #expect(exists(temp, "shoot/_rejected"))  // left in place (we never delete), Jan empties it
    }

    @Test func favoritingARejectedPhotoMovesItBack() async throws {
        let temp = try TempFolder()
        try temp.file("shoot/_rejected/a.jpg")
        let favorite = try await FileOperations.apply(.favorite, to: group(in: temp, named: "a"))
        #expect(favorite.isFavorite && !favorite.isRejected)
        #expect(try tags(temp.url.appending(path: "shoot/a.jpg")) == ["Favorite"])
    }

    @Test func nameCollisionAddsTheSameSuffixToTheWholeGroup() async throws {
        let temp = try TempFolder()
        try temp.file("shoot/DSCF1.JPG")
        try temp.file("shoot/DSCF1.RAF")
        // Only the JPG name is taken in _rejected/; both files still get " (2)".
        let existing = temp.url.appending(path: "shoot/_rejected/DSCF1.JPG")
        try FileManager.default.createDirectory(
            at: existing.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: existing)

        let normal = try #require(
            await FolderScanner.photos(in: temp.url.appending(path: "shoot")).first { !$0.isRejected })
        let rejected = try await FileOperations.apply(.rejected, to: normal)
        #expect(rejected.files.map(\.lastPathComponent).sorted() == ["DSCF1 (2).JPG", "DSCF1 (2).RAF"])
        #expect(rejected.baseName == "DSCF1 (2)")
        #expect(try String(contentsOf: existing, encoding: .utf8) == "old")  // never overwritten
    }

    @Test func failedMoveRollsBack() async throws {
        let temp = try TempFolder()
        try temp.file("shoot/DSCF1.JPG")
        try temp.file("shoot/DSCF1.RAF")
        let real = try await group(in: temp, named: "DSCF1")
        // Pretend the group also has a file that has disappeared, so the third move fails.
        let ghost = temp.url.appending(path: "shoot/DSCF1.HEIC")
        let broken = real.updated(files: real.files + [ghost], isRejected: false, isFavorite: false)

        await #expect(throws: (any Error).self) { try await FileOperations.apply(.rejected, to: broken) }
        #expect(exists(temp, "shoot/DSCF1.JPG") && exists(temp, "shoot/DSCF1.RAF"))
        #expect(!exists(temp, "shoot/_rejected/DSCF1.JPG") && !exists(temp, "shoot/_rejected/DSCF1.RAF"))
    }

    @Test func untaggedFilesAreLeftAlone() async throws {
        let temp = try TempFolder()
        let file = try temp.file("shoot/a.jpg")
        let before = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        _ = try await FileOperations.apply(.unmarked, to: group(in: temp, named: "a"))
        var fresh = file
        fresh.removeAllCachedResourceValues()
        #expect(try fresh.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate == before)
    }
}
