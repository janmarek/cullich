import AppKit
import CullichCore

@MainActor
final class ScreenImageStore {
    static let shared = ScreenImageStore()

    static let preloadRadius = 3

    private let cache = NSCache<NSURL, CGImage>()
    private var inFlight: [URL: Task<CGImage?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 512 * 1024 * 1024  // ~20 screen-size images: the ±3 preload plus recent ones
    }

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

    func preload(around index: Int, in urls: [URL]) {
        guard urls.indices.contains(index) else { return }
        let r = Self.preloadRadius
        let window = urls[max(0, index - r)...min(urls.count - 1, index + r)]
        let wanted = Set(window.map(CacheKey.of))
        for (key, task) in inFlight where !wanted.contains(key) {
            task.cancel()
            inFlight[key] = nil
        }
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
