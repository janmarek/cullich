/// Arrow-key movement in a grid that may be split into sections (days).
/// Works on positions only, so it's easy to test.
public enum GridNavigation {
    public enum Direction: Sendable { case left, right, up, down }

    /// - Parameters:
    ///   - sectionSizes: number of items in each section, in order.
    ///   - current: flat index of the selected item across all sections.
    ///   - columns: items per row.
    /// - Returns: the flat index to select next (unchanged at the edges).
    public static func move(_ direction: Direction, from current: Int, sectionSizes: [Int], columns: Int) -> Int {
        let total = sectionSizes.reduce(0, +)
        guard total > 0, columns > 0 else { return current }
        let current = min(max(current, 0), total - 1)

        switch direction {
        case .left: return max(current - 1, 0)
        case .right: return min(current + 1, total - 1)
        case .up, .down: break
        }

        // Find which section the item is in, and its position inside that section.
        var section = 0
        var start = 0
        while current >= start + sectionSizes[section] {
            start += sectionSizes[section]
            section += 1
        }
        let indexInSection = current - start
        let row = indexInSection / columns
        let column = indexInSection % columns
        let count = sectionSizes[section]

        if direction == .down {
            if (row + 1) * columns < count {
                return start + min(indexInSection + columns, count - 1)
            }
            // First row of the next non-empty section, same column if it exists.
            var nextStart = start + count
            for next in (section + 1)..<sectionSizes.count {
                if sectionSizes[next] > 0 { return nextStart + min(column, sectionSizes[next] - 1) }
                nextStart += sectionSizes[next]
            }
            return current
        } else {
            if row > 0 { return current - columns }
            // Last row of the previous non-empty section, same column if it exists.
            var prevEnd = start
            for prev in stride(from: section - 1, through: 0, by: -1) {
                let size = sectionSizes[prev]
                let prevStart = prevEnd - size
                if size > 0 {
                    let lastRow = (size - 1) / columns
                    return prevStart + min(lastRow * columns + column, size - 1)
                }
                prevEnd = prevStart
            }
            return current
        }
    }
}
