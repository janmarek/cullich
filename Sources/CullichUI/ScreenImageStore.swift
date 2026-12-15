import AppKit
import CullichCore

/// Screen-size images for the single-photo view, plus preloading of the photos around the current one.
/// `@MainActor` keeps the bookkeeping (`inFlight`) on one thread; the decoding itself runs in the background.
@MainActor
final class ScreenImageStore {
    static let shared = ScreenImageStore()

    /// How many photos to keep ready on each side of the current one.
    static let preloadRadius = 3

    private let cache = NSCache<NSURL, CGImage>()
    /// Decodes that have started but not finished, so the same photo is never decoded twice at once.
    /// Keyed by `CacheKey`, like the cache.
    private var inFlight: [URL: Task<CGImage?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 512 * 1024 * 1024  // ~20 screen-size images: the ±3 preload plus recent ones
    }

    /// The longest side of the screen in pixels: decoding any bigger is wasted work.
    static var screenPixelSize: Int {
        guard let screen = NSScreen.main else { return 3000 }
        let size = screen.frame.size
        return Int(max(size.width, size.height) * screen.backingScaleFactor)
    }

    func cached(_ url: URL) -> CGImage? {
        cache.object(forKey: CacheKey.of(url) as NSURL)
    }

    func image(for url: URL) async -> CGImage? {
        if let hit = cached(url) { return hit }
        let key = CacheKey.of(url)
        if let running = inFlight[key] { return await running.value }

        let size = Self.screenPixelSize
        let task = Task { await Thumbnails.make(url: url, maxPixelSize: size) }
        inFlight[key] = task
        let image = await task.value
        if inFlight[key] == task { inFlight[key] = nil }  // unless it was cancelled and restarted meanwhile
        if let image {
            cache.setObject(image, forKey: key as NSURL, cost: image.bytesPerRow * image.height)
        }
        return image
    }

    /// Starts decoding the photos around `index`, nearest first. Decodes that are no longer near
    /// (e.g. while holding → down) are cancelled so they don't hold up the ones that matter.
    func preload(around index: Int, in urls: [URL]) {
        guard urls.indices.contains(index) else { return }
        let r = Self.preloadRadius
        let window = urls[max(0, index - r)...min(urls.count - 1, index + r)]
        let wanted = Set(window.map(CacheKey.of))
        for (key, task) in inFlight where !wanted.contains(key) {
            task.cancel()
            inFlight[key] = nil
        }
        // Order: +1, -1, +2, -2, … (forward first, since that's the usual direction).
        for distance in 1...r {
            for neighbour in [index + distance, index - distance] where urls.indices.contains(neighbour) {
                let url = urls[neighbour]
                if cached(url) == nil && inFlight[CacheKey.of(url)] == nil {
                    Task { _ = await image(for: url) }
                }
            }
        }
    }
}
