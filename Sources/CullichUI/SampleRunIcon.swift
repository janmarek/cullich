import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import CullichCore

/// Sample runs (`scripts/run-sample.sh`, which sets `CULLICH_PICTURES`) get a blue Dock icon, so
/// they're easy to tell apart from the real app working on ~/Pictures.
@MainActor
enum SampleRunIcon {
    static func applyIfNeeded() {
        guard FolderScanner.isSampleRun, let icon = NSApp.applicationIconImage else { return }
        // Ask for a big bitmap, so AppKit picks the icon's largest size.
        var rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        guard let original = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }
        // Turning the hue a bit over half way round (in radians) makes the orange gradient blue;
        // the white hat stays white (its pale orange shading turns pale blue).
        let filter = CIFilter.hueAdjust()
        filter.inputImage = CIImage(cgImage: original)
        filter.angle = 3.6
        guard let output = filter.outputImage,
            let blue = CIContext().createCGImage(output, from: output.extent)
        else { return }
        NSApp.applicationIconImage = NSImage(cgImage: blue, size: icon.size)
    }
}
