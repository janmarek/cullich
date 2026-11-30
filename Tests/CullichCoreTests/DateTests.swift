import Foundation
import Testing

@testable import CullichCore

struct DateTests {
    @Test func parsesExifDateWithSubseconds() {
        let date = CaptureDates.parseExifDate("2026:11:14 10:30:05", subseconds: "25")
        #expect(date == localDate(2026, 11, 14, 10, 30, 5).addingTimeInterval(0.25))
        #expect(CaptureDates.parseExifDate("0000:00:00 00:00:00") == nil)
        #expect(CaptureDates.parseExifDate("garbage") == nil)
    }

    @Test func readsDateTimeOriginalThenDigitizedFromJpeg() throws {
        let temp = try TempFolder()
        let original = try temp.jpeg(
            "a.jpg", original: "2026:11:14 10:00:00", subsec: "5", digitized: "2020:01:01 00:00:00")
        let digitizedOnly = try temp.jpeg("b.jpg", digitized: "2021:02:03 04:05:06")
        let none = try temp.jpeg("c.jpg")

        #expect(CaptureDates.exifDate(of: original) == localDate(2026, 11, 14, 10).addingTimeInterval(0.5))
        #expect(CaptureDates.exifDate(of: digitizedOnly) == localDate(2021, 2, 3, 4, 5, 6))
        #expect(CaptureDates.exifDate(of: none) == nil)
    }

    @Test func fallsBackToRawThenCreationDate() async throws {
        let temp = try TempFolder()
        try temp.jpeg("shoot/a.jpg")  // no EXIF date
        try temp.jpeg("shoot/a.raf", original: "2025:05:01 12:00:00")  // a JPEG posing as the RAW, has a date
        try temp.jpeg("shoot/b.jpg")  // nothing at all → creation date

        let groups = await CaptureDates.withCaptureDates(FolderScanner.photos(in: temp.url.appending(path: "shoot")))
        #expect(groups[0].captureDate == localDate(2025, 5, 1, 12))
        #expect(groups[1].captureDate != nil)
        #expect(groups[1].captureDate == groups[1].creationDate)
    }

    @Test func sortsByDateThenNaturalName() {
        func group(_ name: String, _ date: Date?, rejected: Bool = false) -> PhotoGroup {
            PhotoGroup(
                id: name + "\(rejected)", baseName: name, files: [URL(fileURLWithPath: "/\(name).jpg")],
                previewURL: URL(fileURLWithPath: "/\(name).jpg"), rawURL: nil,
                isRejected: rejected, isFavorite: false, creationDate: nil, captureDate: date)
        }
        let noon = localDate(2026, 11, 14, 12)
        let input = [
            group("DSCF10", noon),
            group("DSCF9", noon),
            group("undated", nil),
            group("early", localDate(2026, 11, 14, 8)),
            group("DSCF9", noon, rejected: true),
        ]
        let sorted = CaptureDates.sorted(input)
        #expect(sorted.map(\.baseName) == ["early", "DSCF9", "DSCF9", "DSCF10", "undated"])
        #expect(sorted[1].isRejected == false && sorted[2].isRejected == true)
    }

    @Test func daySectionsAndTitles() {
        func group(_ name: String, _ date: Date) -> PhotoGroup {
            PhotoGroup(
                id: name, baseName: name, files: [URL(fileURLWithPath: "/\(name).jpg")],
                previewURL: nil, rawURL: nil, isRejected: false, isFavorite: false,
                creationDate: nil, captureDate: date)
        }
        let groups = [
            group("a", localDate(2026, 11, 14, 9)), group("b", localDate(2026, 11, 14, 23)),
            group("c", localDate(2026, 11, 15, 1)),
        ]

        let sections = DaySections.make(groups, byDay: true)
        #expect(sections.map(\.photos.count) == [2, 1])
        #expect(sections[0].title == "Saturday 14 November 2026 · 2 photos")
        #expect(sections[1].title == "Sunday 15 November 2026 · 1 photo")

        let flat = DaySections.make(groups, byDay: false)
        #expect(flat.count == 1 && flat[0].title == nil && flat[0].photos.count == 3)
    }
}
