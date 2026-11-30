import Foundation
import Testing

@testable import CullichCore

struct ScannerTests {
    @Test func mergesFolderWithRejected() async throws {
        let temp = try TempFolder()
        try temp.file("shoot/DSCF1.JPG")
        try temp.file("shoot/DSCF1.RAF")
        try temp.file("shoot/DSCF3.JPG")
        try temp.file("shoot/_rejected/DSCF2.JPG")
        try temp.file("shoot/_rejected/DSCF2.RAF")
        try temp.file("shoot/.hidden.jpg")

        let groups = await FolderScanner.photos(in: temp.url.appending(path: "shoot"))
        #expect(groups.map(\.baseName) == ["DSCF1", "DSCF2", "DSCF3"])
        #expect(groups.map(\.isRejected) == [false, true, false])
        #expect(groups[1].badge == "JPG+RAF")
        #expect(groups[1].files.allSatisfy { $0.path.contains("/_rejected/") })
        // Same name in both places stays two separate photos with distinct ids.
        #expect(Set(groups.map(\.id)).count == 3)
    }

    @Test func readsFavoriteTagFromDisk() async throws {
        let temp = try TempFolder()
        var file = try temp.file("shoot/a.jpg")
        try temp.file("shoot/b.jpg")
        var values = URLResourceValues()
        values.tagNames = ["Favorite"]
        try file.setResourceValues(values)

        let groups = await FolderScanner.photos(in: temp.url.appending(path: "shoot"))
        #expect(groups.map(\.isFavorite) == [true, false])
    }

    @Test func treeSkipsPackagesHiddenAndRejected() async throws {
        let temp = try TempFolder()
        try temp.folder("2025/5-viden")
        try temp.folder("2025/5-viden/_rejected")
        try temp.folder("2025/12-advent")
        try temp.folder("2025/4-velikonoce-svetr")
        try temp.folder(".hidden")
        try temp.folder("Fake.app/Contents")  // .app is always a package

        let tree = await FolderScanner.folderTree(root: temp.url)
        #expect(tree.children.map(\.name) == ["2025"])
        #expect(tree.children[0].children.map(\.name) == ["4-velikonoce-svetr", "5-viden", "12-advent"])
        #expect(tree.children[0].children[1].children.isEmpty)
    }

    @Test func rootOrderYearsNewestFirstThenAToZ() {
        let names = ["2022", "analog 2021", "saal", "2025", "Desktop", "lumia", "2006"]
        let nodes = names.map { FolderNode(url: URL(fileURLWithPath: "/p/\($0)"), name: $0, children: []) }
        let sorted = FolderScanner.sortFolders(nodes, isRoot: true).map(\.name)
        #expect(sorted == ["2025", "2022", "2006", "analog 2021", "Desktop", "lumia", "saal"])
    }

    @Test func childOrderIsNatural() {
        let names = ["5-viden", "1-1", "4-velikonoce-svetr", "12-advent"]
        let nodes = names.map { FolderNode(url: URL(fileURLWithPath: "/p/\($0)"), name: $0, children: []) }
        let sorted = FolderScanner.sortFolders(nodes, isRoot: false).map(\.name)
        #expect(sorted == ["1-1", "4-velikonoce-svetr", "5-viden", "12-advent"])
    }
}
