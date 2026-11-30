import Foundation
import Testing

@testable import CullichCore

struct GroupingTests {
    private func files(_ names: String..., tags: [String: [String]] = [:]) -> [ScannedFile] {
        names.map { ScannedFile(url: URL(fileURLWithPath: "/shoot/\($0)"), tagNames: tags[$0] ?? []) }
    }

    @Test func pairsJpgAndRawCaseInsensitively() {
        let groups = PhotoGrouping.groups(from: files("DSCF1234.JPG", "dscf1234.raf"), isRejected: false)
        #expect(groups.count == 1)
        #expect(groups[0].badge == "JPG+RAF")
        #expect(groups[0].previewURL?.lastPathComponent == "DSCF1234.JPG")
        #expect(groups[0].rawURL?.lastPathComponent == "dscf1234.raf")
        #expect(groups[0].displayURL == groups[0].previewURL)
        #expect(groups[0].files.count == 2)
    }

    @Test func rawOnlyShowsTheRaw() {
        let groups = PhotoGrouping.groups(from: files("IMG_1.CR2"), isRejected: false)
        #expect(groups.map(\.badge) == ["CR2"])
        #expect(groups[0].displayURL.lastPathComponent == "IMG_1.CR2")
    }

    @Test func otherBrandsRawsPairToo() {
        let groups = PhotoGrouping.groups(
            from: files(
                "DSC_1.JPG", "DSC_1.NEF", "DSC01.ARW", "IMG_2.jpg", "IMG_2.CR3", "IMG_3.DNG", "P4.RW2", "P5.ORF"),
            isRejected: false)
        #expect(groups.map(\.badge).sorted() == ["ARW", "DNG", "JPG+CR3", "JPG+NEF", "ORF", "RW2"])
    }

    @Test func jpgOnlyAndHeic() {
        let groups = PhotoGrouping.groups(from: files("a.jpeg", "b.HEIC"), isRejected: false)
        #expect(groups.map(\.badge) == ["JPEG", "HEIC"])
        #expect(groups.allSatisfy { $0.rawURL == nil })
    }

    @Test func heicPairsWithRawLikeAJpg() {
        let groups = PhotoGrouping.groups(from: files("IMG_1.HEIC", "IMG_1.DNG", "IMG_2.heif"), isRejected: false)
        #expect(groups.map(\.badge) == ["HEIC+DNG", "HEIF"])
        #expect(groups[0].displayURL.lastPathComponent == "IMG_1.HEIC")
        #expect(groups[0].displayURL(showingRaw: true).lastPathComponent == "IMG_1.DNG")
    }

    @Test func editOpensTheRawOrElseTheJpg() {
        let groups = PhotoGrouping.groups(from: files("a.jpg", "a.raf", "b.jpg", "c.CR2"), isRejected: false)
        #expect(groups.map(\.editURL.lastPathComponent) == ["a.raf", "b.jpg", "c.CR2"])
    }

    @Test func namesWithDotsUseOnlyTheLastExtension() {
        let groups = PhotoGrouping.groups(
            from: files("trip.day1.001.jpg", "trip.day1.001.RAF", "trip.day1.002.jpg"),
            isRejected: false)
        #expect(groups.map(\.baseName) == ["trip.day1.001", "trip.day1.002"])
        #expect(groups[0].badge == "JPG+RAF")
    }

    @Test func ignoresOtherFiles() {
        let groups = PhotoGrouping.groups(from: files("clip.mov", "scan.png", "notes.txt", "a.jpg"), isRejected: false)
        #expect(groups.map(\.baseName) == ["a"])
    }

    @Test func favoriteWhenAnyFileHasTheTag() {
        let groups = PhotoGrouping.groups(
            from: files("a.jpg", "a.raf", "b.jpg", tags: ["a.raf": ["Red", "Favorite"], "b.jpg": ["Red"]]),
            isRejected: false)
        #expect(groups.map(\.isFavorite) == [true, false])
    }

    @Test func naturalNameOrder() {
        let groups = PhotoGrouping.groups(from: files("DSCF10.jpg", "DSCF9.jpg", "DSCF100.jpg"), isRejected: false)
        #expect(groups.map(\.baseName) == ["DSCF9", "DSCF10", "DSCF100"])
    }
}

struct DisplayFileTests {
    @Test func rawToggleOnlyChangesJpgPlusRaw() {
        let jpg = URL(fileURLWithPath: "/p/a.JPG")
        let raf = URL(fileURLWithPath: "/p/a.RAF")
        let both = PhotoGroup(
            id: "a", baseName: "a", files: [jpg, raf], previewURL: jpg, rawURL: raf,
            isRejected: false, isFavorite: false, creationDate: nil)
        let jpgOnly = PhotoGroup(
            id: "b", baseName: "a", files: [jpg], previewURL: jpg, rawURL: nil,
            isRejected: false, isFavorite: false, creationDate: nil)
        let rawOnly = PhotoGroup(
            id: "c", baseName: "a", files: [raf], previewURL: nil, rawURL: raf,
            isRejected: false, isFavorite: false, creationDate: nil)
        #expect(both.displayURL(showingRaw: false) == jpg)
        #expect(both.displayURL(showingRaw: true) == raf)
        #expect(jpgOnly.displayURL(showingRaw: true) == jpg)
        #expect(rawOnly.displayURL(showingRaw: false) == raf)
    }
}

struct FilterTests {
    @Test func filtersByMark() {
        func photo(_ name: String, favorite: Bool = false, rejected: Bool = false) -> PhotoGroup {
            PhotoGroup(
                id: name, baseName: name, files: [URL(fileURLWithPath: "/p/\(name).jpg")], previewURL: nil,
                rawURL: nil, isRejected: rejected, isFavorite: favorite, creationDate: nil)
        }
        // A rejected file that still has the Favorite tag (set in Finder) counts as rejected.
        let photos = [
            photo("a"), photo("b", favorite: true), photo("c", rejected: true),
            photo("d", favorite: true, rejected: true),
        ]
        func names(_ filter: PhotoFilter) -> [String] { photos.filter(filter.matches).map(\.id) }
        #expect(names(.all) == ["a", "b", "c", "d"])
        #expect(names(.favorites) == ["b"])
        #expect(names(.unmarked) == ["a"])
        #expect(names(.rejected) == ["c", "d"])
    }
}
