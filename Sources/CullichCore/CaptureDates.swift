import Foundation
import ImageIO

/// Reading capture dates from EXIF headers, and sorting by them.
public enum CaptureDates {

    /// Natural order of base names ("DSCF9" before "DSCF10"), then rejected after normal for identical names.
    public static func nameOrder(_ a: PhotoGroup, _ b: PhotoGroup) -> Bool {
        switch a.baseName.localizedStandardCompare(b.baseName) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return !a.isRejected && b.isRejected
        }
    }

    /// Capture date first, natural name as the tiebreak. Photos without any date go last.
    public static func sorted(_ groups: [PhotoGroup]) -> [PhotoGroup] {
        groups.sorted { a, b in
            let da = a.captureDate ?? .distantFuture
            let db = b.captureDate ?? .distantFuture
            if da != db { return da < db }
            return nameOrder(a, b)
        }
    }

    /// Fills in `captureDate` for every group, reading headers in parallel on background threads.
    @concurrent
    public static func withCaptureDates(_ groups: [PhotoGroup]) async -> [PhotoGroup] {
        // A task group is like Promise.all over many small jobs; results come back in any order,
        // so we keep the index to put each one back in its place.
        await withTaskGroup(of: (Int, Date?).self) { taskGroup in
            for (index, group) in groups.enumerated() {
                taskGroup.addTask { (index, captureDate(for: group)) }
            }
            var result = groups
            for await (index, date) in taskGroup {
                result[index].captureDate = date
            }
            return result
        }
    }

    /// JPG first, then RAW: DateTimeOriginal (+ subseconds), then DateTimeDigitized. Then the file's creation date.
    public static func captureDate(for group: PhotoGroup) -> Date? {
        for url in [group.previewURL, group.rawURL].compactMap({ $0 }) {
            if let date = exifDate(of: url) { return date }
        }
        return group.creationDate
    }

    /// Reads only the header (CGImageSourceCopyPropertiesAtIndex doesn't decode pixels).
    public static func exifDate(of url: URL) -> Date? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        else { return nil }

        if let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
           let date = parseExifDate(original, subseconds: exif[kCGImagePropertyExifSubsecTimeOriginal] as? String) {
            return date
        }
        if let digitized = exif[kCGImagePropertyExifDateTimeDigitized] as? String,
           let date = parseExifDate(digitized, subseconds: exif[kCGImagePropertyExifSubsecTimeDigitized] as? String) {
            return date
        }
        return nil
    }

    /// Parses EXIF's "2026:11:14 10:30:05" (camera local time, no zone) as local time.
    /// Subseconds "98" mean 0.98 s.
    public static func parseExifDate(_ text: String, subseconds: String? = nil) -> Date? {
        let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard numbers.count >= 6, numbers[0] > 0 else { return nil }  // cameras write "0000:00:00 …" when unset
        let components = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2],
                                        hour: numbers[3], minute: numbers[4], second: numbers[5])
        guard let date = Calendar.current.date(from: components) else { return nil }
        let digits = (subseconds ?? "").filter(\.isNumber)
        guard !digits.isEmpty, let fraction = Double("0." + digits) else { return date }
        return date.addingTimeInterval(fraction)
    }
}
