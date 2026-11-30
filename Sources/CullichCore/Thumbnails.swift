import CoreImage
import Foundation
import ImageIO

/// Decoding downscaled images with ImageIO.
public enum Thumbnails {
    /// Returns an image whose longest side is at most `maxPixelSize`, rotated per EXIF orientation.
    /// `nil` means full size (used for 100% zoom).
    /// With `rendersRaw` (the single-photo view), RAWs are really rendered (see `renderRaw`), so they
    /// don't show the camera's film simulation. Without it (grid and filmstrip thumbnails), they show
    /// the camera's embedded preview: about 30 ms instead of 150 ms per thumbnail.
    @concurrent
    public static func make(url: URL, maxPixelSize: Int?, rendersRaw: Bool = true) async -> CGImage? {
        if Task.isCancelled { return nil }  // the cell scrolled away before we started
        if rendersRaw && PhotoFormats.isRaw(url) {
            // Hand the work to rawQueue and wait for it without blocking a thread (like awaiting a Promise).
            let raw = await withCheckedContinuation { continuation in
                rawQueue.async { continuation.resume(returning: renderRaw(url: url, maxPixelSize: maxPixelSize)) }
            }
            if let raw { return raw }
        }
        // Not a RAW, a RAW thumbnail, or a RAW that Core Image can't render: decode with ImageIO.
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
            kCGImageSourceShouldCacheImmediately: true,  // decode now, on this background thread
        ]
        if let maxPixelSize { options[kCGImageSourceThumbnailMaxPixelSize] = maxPixelSize }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// RAWs render on their own GCD threads, not on Swift's shared task threads. Core Image's RAW
    /// decoder blocks while it waits for work of its own; with a screenful of RAW thumbnails that
    /// used up every shared thread and nothing finished (blank tiles).
    private static let rawQueue = DispatchQueue(label: "cullich.raw", attributes: .concurrent)

    /// One shared Core Image context: creating one is expensive, and it's safe to use from many threads.
    private static let context = CIContext()

    /// Renders the RAW data itself with Apple's RAW engine, at the default settings (no picture style,
    /// unlike the camera's embedded JPEG preview). About 150 ms for a thumbnail and 270 ms at screen
    /// size for a 26 MP RAF. Orientation is applied by `CIRAWFilter`. Never changes the file.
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
