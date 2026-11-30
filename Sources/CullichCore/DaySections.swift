import Foundation

/// A run of photos shown under one header in the grid.
public struct PhotoSection: Identifiable, Sendable {
    public let id: String
    /// nil when grouping is off (one section without a header).
    public let title: String?
    public let photos: [PhotoGroup]
}

public enum DaySections {
    /// Splits an already date-sorted list into one section per calendar day.
    /// Photos without a date end up in an "Unknown date" section.
    public static func make(_ groups: [PhotoGroup], byDay: Bool, calendar: Calendar = .current) -> [PhotoSection] {
        guard byDay else { return [PhotoSection(id: "all", title: nil, photos: groups)] }

        var sections: [PhotoSection] = []
        var currentDay: Date?? = .none  // outer nil = "no section yet", inner nil = "unknown date"
        var bucket: [PhotoGroup] = []

        func flush() {
            guard let day = currentDay, !bucket.isEmpty else { return }
            sections.append(
                PhotoSection(
                    id: day.map { "\($0.timeIntervalSince1970)" } ?? "unknown",
                    title: title(for: day, count: bucket.count), photos: bucket))
        }

        for group in groups {
            let day = group.captureDate.map { calendar.startOfDay(for: $0) }
            if currentDay != .some(day) {
                flush()
                currentDay = .some(day)
                bucket = []
            }
            bucket.append(group)
        }
        flush()
        return sections
    }

    /// "Saturday 14 November 2026 · 212 photos"
    public static func title(for day: Date?, count: Int) -> String {
        let photos = count == 1 ? "1 photo" : "\(count) photos"
        guard let day else { return "Unknown date · \(photos)" }
        // Fixed English format so headers match the rest of the (English) UI.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM yyyy"
        return "\(formatter.string(from: day)) · \(photos)"
    }
}
