import CoreImage
import Foundation
import ImageIO

public enum Thumbnails {
    @concurrent
    public static func make(url: URL, maxPixelSize: Int?, rendersRaw: Bool = true) async -> CGImage? {
        if Task.isCancelled { return nil }
        if rendersRaw && PhotoFormats.isRaw(url) {
            let raw = await withCheckedContinuation { continuation in
                rawQueue.async { continuation.resume(returning: renderRaw(url: url, maxPixelSize: maxPixelSize)) }
            }
            if let raw { return raw }
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }

        let fromImage =
            PhotoFormats.isRaw(url)
            // "IfAbsent" = use the embedded preview when there is one.
            ? kCGImageSourceCreateThumbnailFromImageIfAbsent
            // "Always" = ignore the tiny 160 px EXIF thumbnail in JPGs and scale the real image.
            : kCGImageSourceCreateThumbnailFromImageAlways
        var options: [CFString: Any] = [
            fromImage: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let maxPixelSize { options[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // Own GCD threads, not Swift's shared ones: Core Image's RAW decoder blocks and would starve them.
    private static let rawQueue = DispatchQueue(label: "cullich.raw", attributes: .concurrent)

    private static let context = CIContext()

    static func renderRaw(url: URL, maxPixelSize: Int?) -> CGImage? {
        guard let filter = CIRAWFilter(imageURL: url) else { return nil }
        let longest = max(filter.nativeSize.width, filter.nativeSize.height)
        if let maxPixelSize, longest > 0 {
            // Scaling inside the filter is much faster than rendering full size and shrinking after.
            filter.scaleFactor = Float(min(1, CGFloat(maxPixelSize) / longest))
        }
        guard let output = filter.outputImage else { return nil }
        return context.createCGImage(output, from: output.extent)
    }
}
