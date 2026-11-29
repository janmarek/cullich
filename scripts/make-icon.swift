// Draws the app icon: a white camera on an orange gradient, in the standard macOS icon shape.
// Run `swift scripts/make-icon.swift` from the repo root; it writes Resources/AppIcon.icns.
import AppKit

let canvas: CGFloat = 1024
// Apple's icon grid: the rounded square is 824 pt inside a 1024 pt canvas, leaving room for the shadow.
let shape = NSRect(x: 100, y: 100, width: 824, height: 824)

let image = NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { _ in
    let squircle = NSBezierPath(roundedRect: shape, xRadius: 185, yRadius: 185)

    // A soft shadow under the shape, like the system icons.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.shadowBlurRadius = 20
    shadow.set()
    NSColor.white.setFill()
    squircle.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Warm orange gradient, lighter at the top.
    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 1.00, green: 0.42, blue: 0.17, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.71, blue: 0.25, alpha: 1),
    ])!
    gradient.draw(in: squircle, angle: 90)

    // The SF Symbol camera, white, centred.
    let config = NSImage.SymbolConfiguration(pointSize: 400, weight: .medium)
        .applying(.init(paletteColors: [.white]))
    let camera = NSImage(systemSymbolName: "camera.fill", accessibilityDescription: nil)!
        .withSymbolConfiguration(config)!
    let size = camera.size
    camera.draw(in: NSRect(x: (canvas - size.width) / 2, y: (canvas - size.height) / 2,
                           width: size.width, height: size.height))
    return true
}

// Write every size macOS wants into an .iconset folder, then let `iconutil` pack the .icns.
let iconset = URL(filePath: NSTemporaryDirectory()).appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)  // our own temporary folder from a previous run
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
