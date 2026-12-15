import CoreGraphics
import CullichCore
import Foundation
import Synchronization

/// Decoded thumbnails for the grid and the filmstrip, kept in memory so scrolling back doesn't decode again.
/// NSCache is thread-safe and drops entries under memory pressure. Swift can't verify
/// that thread safety itself, hence `@unchecked Sendable`.
final class ThumbnailStore: @unchecked Sendable {
    static let shared = ThumbnailStore()

    private let cache = NSCache<NSString, CGImage>()

    private init() {
        cache.totalCostLimit = 768 * 1024 * 1024  // bytes of decoded pixels
    }

    /// Rounds a size up to steps of 128 px, so dragging the size slider doesn't re-decode at every step.
    static func pixelSize(forPoints points: CGFloat, scale: CGFloat) -> Int {
        Int((points * scale / 128).rounded(.up)) * 128
    }

    func cached(_ url: URL, pixelSize: Int) -> CGImage? {
        cache.object(forKey: key(url, pixelSize))
    }

    func thumbnail(for url: URL, pixelSize: Int) async -> CGImage? {
        if let hit = cached(url, pixelSize: pixelSize) { return hit }
        // RAWs show their embedded preview here: rendering them is too slow for a grid.
        guard let image = await Thumbnails.make(url: url, maxPixelSize: pixelSize, rendersRaw: false) else {
            return nil
        }
        cache.setObject(image, forKey: key(url, pixelSize), cost: image.bytesPerRow * image.height)
        return image
    }

    private func key(_ url: URL, _ pixelSize: Int) -> NSString {
        "\(pixelSize)|\(CacheKey.of(url).path)" as NSString
    }
}

/// Rejecting moves files without changing their pixels. A moved file keeps the cache key of where it
/// was before, so its decoded images are found again instead of decoded again (no flash).
enum CacheKey {
    private static let moved = Mutex<[URL: URL]>([:])

    static func of(_ url: URL) -> URL {
        moved.withLock { $0[url] } ?? url
    }

    static func fileMoved(from old: URL, to new: URL) {
        moved.withLock { $0[new] = $0[old] ?? old }
    }
}
