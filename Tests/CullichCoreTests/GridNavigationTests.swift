import Testing

@testable import CullichCore

struct GridNavigationTests {
    // Two sections: 5 items (rows: 0 1 2 / 3 4) and 4 items (rows: 5 6 7 / 8), 3 columns.
    let sizes = [5, 4]

    @Test func leftRightClampAtEnds() {
        #expect(GridNavigation.move(.left, from: 0, sectionSizes: sizes, columns: 3) == 0)
        #expect(GridNavigation.move(.right, from: 4, sectionSizes: sizes, columns: 3) == 5)
        #expect(GridNavigation.move(.right, from: 8, sectionSizes: sizes, columns: 3) == 8)
    }

    @Test func downWithinAndAcrossSections() {
        #expect(GridNavigation.move(.down, from: 1, sectionSizes: sizes, columns: 3) == 4)
        #expect(GridNavigation.move(.down, from: 2, sectionSizes: sizes, columns: 3) == 4)  // partial last row
        #expect(GridNavigation.move(.down, from: 4, sectionSizes: sizes, columns: 3) == 6)  // column 1 of next section
        #expect(GridNavigation.move(.down, from: 8, sectionSizes: sizes, columns: 3) == 8)
    }

    @Test func upWithinAndAcrossSections() {
        #expect(GridNavigation.move(.up, from: 4, sectionSizes: sizes, columns: 3) == 1)
        #expect(GridNavigation.move(.up, from: 7, sectionSizes: sizes, columns: 3) == 4)  // column 2 → last item of row
        #expect(GridNavigation.move(.up, from: 5, sectionSizes: sizes, columns: 3) == 3)
        #expect(GridNavigation.move(.up, from: 0, sectionSizes: sizes, columns: 3) == 0)
    }
}
