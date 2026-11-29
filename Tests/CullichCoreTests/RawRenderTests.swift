import Foundation
import Testing
@testable import CullichCore

/// Renders the real (CC0) RAWs in SamplePictures/. Read-only: nothing is written next to them.
struct RawRenderTests {
    /// The repo root, found from this file's path (Tests/CullichCoreTests/RawRenderTests.swift).
    static let samples = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "SamplePictures")

    @Test(arguments: ["2019/04-kitchen/DSCF6490.RAF", "2008/canal/IMG_1707.CR2"])
    func rendersRawAtRequestedSize(_ path: String) async throws {
        let url = Self.samples.appending(path: path)
        let image = try #require(await Thumbnails.make(url: url, maxPixelSize: 600))
        #expect(max(image.width, image.height) == 600)
        #expect(image.width > image.height)  // landscape photos stay landscape
    }

    /// A screenful of RAW thumbnails at once used to hang forever (blank tiles): Core Image's RAW
    /// decoder blocked every one of Swift's shared task threads. Copies are APFS clones: no disk space.
    @Test(.timeLimit(.minutes(1)))
    func manyRawsAtOnceDontHang() async throws {
        let temp = try TempFolder()
        let original = Self.samples.appending(path: "2008/canal/IMG_1707.CR2")
        let urls = try (0..<40).map { i in
            let copy = temp.url.appending(path: "IMG_\(i).CR2")
            try FileManager.default.copyItem(at: original, to: copy)
            return copy
        }
        let rendered = await withTaskGroup(of: Bool.self) { group in
            for url in urls { group.addTask { await Thumbnails.make(url: url, maxPixelSize: 512) != nil } }
            return await group.reduce(0) { count, ok in ok ? count + 1 : count }
        }
        #expect(rendered == urls.count)
    }

    @Test func fakeRawFallsBackWithoutCrashing() async throws {
        let temp = try TempFolder()
        // A stand-in file isn't a real RAW: Core Image can't render it, and ImageIO can't either.
        #expect(await Thumbnails.make(url: try temp.file("fake.raf"), maxPixelSize: 600) == nil)
    }
}
