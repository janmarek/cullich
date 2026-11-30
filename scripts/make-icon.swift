// Draws the app icon: a white knitted bobble hat (a "kulich" in Czech) on an orange gradient,
// in the standard macOS icon shape. Run `swift scripts/make-icon.swift` from the repo root;
// it writes Resources/AppIcon.icns.
//
// Drawn with Core Graphics in a 1024 × 1024 canvas with y pointing up. The hat is drawn upright
// on its own transparent layer, so the Nordic pattern and the gaps can be cut out of it (showing
// the orange through), then tilted to the right and centred on the background.
import AppKit

let canvas: CGFloat = 1024

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: locations)!
}

// MARK: - The hat's shapes (upright, before the tilt)

// The brim and the pattern rows are rings round the hat, seen slightly from above, so they sag
// in the middle like a parabola. The brim spans x 262…762 and sags 34 pt.
let brimLeft = CGPoint(x: 262, y: 360)
let brimRight = CGPoint(x: 762, y: 360)
let brimSag: CGFloat = 34
let brimThickness: CGFloat = 120

/// The height of a ring at `x`. `base` is its height at its ends (half width `halfWidth` from the
/// middle). Rings higher up the hat are smaller, so they get a smaller half width and curve more.
func ringY(_ x: CGFloat, base: CGFloat, halfWidth: CGFloat = 250, sag: CGFloat = brimSag) -> CGFloat {
    let d = (x - 512) / halfWidth
    return base - sag * (1 - d * d)
}

/// The rolled brim: a thick band along the curve, with rounded corners.
func brim() -> CGPath {
    let centreLine = CGMutablePath()
    centreLine.move(to: brimLeft)
    // A quadratic Bézier sags half as far as its control point, hence 2 × sag.
    centreLine.addQuadCurve(to: brimRight, control: CGPoint(x: 512, y: brimLeft.y - 2 * brimSag))
    // Stroke a thinner band, then round it off by 40 pt all round: a curved rounded rectangle.
    let corner: CGFloat = 40
    let core = centreLine.copy(
        strokingWithWidth: brimThickness - 2 * corner, lineCap: .butt, lineJoin: .miter, miterLimit: 10)
    return core.union(core.copy(strokingWithWidth: 2 * corner, lineCap: .round, lineJoin: .round, miterLimit: 1))
}

/// The body of the hat. Its bottom edge is hidden behind the brim.
func body() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 290, y: 380))
    p.addCurve(
        to: CGPoint(x: 512, y: 715), control1: CGPoint(x: 280, y: 610), control2: CGPoint(x: 395, y: 715))
    p.addCurve(
        to: CGPoint(x: 734, y: 380), control1: CGPoint(x: 629, y: 715), control2: CGPoint(x: 744, y: 610))
    p.addQuadCurve(to: CGPoint(x: 290, y: 380), control: CGPoint(x: 512, y: 300))
    p.closeSubpath()
    return p
}

/// The fluffy pompom: a circle with 12 bumps round it.
let pompomCentre = CGPoint(x: 512, y: 758)
func pompom() -> CGPath {
    var p = CGPath(
        ellipseIn: CGRect(x: pompomCentre.x - 70, y: pompomCentre.y - 70, width: 140, height: 140), transform: nil)
    for bump in bumpCentres() {
        p = p.union(CGPath(ellipseIn: CGRect(x: bump.x - 30, y: bump.y - 30, width: 60, height: 60), transform: nil))
    }
    return p
}
func bumpCentres() -> [CGPoint] {
    (0..<12).map { i in
        let angle = CGFloat(i) / 12 * 2 * .pi
        return CGPoint(x: pompomCentre.x + cos(angle) * 64, y: pompomCentre.y + sin(angle) * 64)
    }
}

/// A ring drawn as a line, for the two stripes.
func stripe(base: CGFloat, halfWidth: CGFloat = 250) -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 230, y: ringY(230, base: base, halfWidth: halfWidth)))
    for x in stride(from: 240.0, through: 800.0, by: 10.0) {
        p.addLine(to: CGPoint(x: x, y: ringY(x, base: base, halfWidth: halfWidth)))
    }
    return p
}

/// The zigzag between the stripes.
func zigzag() -> CGPath {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: 230, y: ringY(230, base: 510)))
    var up = true
    for x in stride(from: 270.0, through: 800.0, by: 40.0) {
        p.addLine(to: CGPoint(x: x, y: ringY(x, base: up ? 560 : 510)))
        up.toggle()
    }
    return p
}

/// The row of 8 dots near the top, keeping only whole dots, clear of the pompom.
func dots() -> CGPath {
    let p = CGMutablePath()
    for x in stride(from: 512 - 35 * 3.5, through: 512 + 35 * 3.5, by: 35) {
        let c = CGPoint(x: x, y: ringY(x, base: 655, halfWidth: 175, sag: 40))
        let fits =
            [CGPoint(x: c.x - 22, y: c.y), CGPoint(x: c.x + 22, y: c.y), CGPoint(x: c.x, y: c.y + 26)]
            .allSatisfy { body().contains($0) } && hypot(c.x - pompomCentre.x, c.y - pompomCentre.y) > 125
        if fits { p.addEllipse(in: CGRect(x: c.x - 12, y: c.y - 12, width: 24, height: 24)) }
    }
    return p
}

// MARK: - Drawing

func fill(_ ctx: CGContext, _ path: CGPath, _ color: CGColor) {
    ctx.addPath(path)
    ctx.setFillColor(color)
    ctx.fillPath()
}

func stroke(_ ctx: CGContext, _ path: CGPath, width: CGFloat) {
    ctx.addPath(path)
    ctx.setStrokeColor(.white)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
}

/// Runs `draw` with the clear blend mode, so whatever it draws erases the layer instead.
func cutOut(_ ctx: CGContext, _ draw: () -> Void) {
    ctx.saveGState()
    ctx.setBlendMode(.clear)
    draw()
    ctx.restoreGState()
}

/// The hat, lit from the top left: a pale orange body, a white brim and pompom.
func drawHat(_ ctx: CGContext) {
    // Body: near-white highlight fading to pale orange, with a soft shade under the pompom.
    ctx.saveGState()
    ctx.addPath(body())
    ctx.clip()
    let light = CGPoint(x: 420, y: 640)
    ctx.drawRadialGradient(
        gradient([rgb(0xFFFBF6), rgb(0xFFE2C2), rgb(0xFFC994)], [0, 0.5, 1]),
        startCenter: light, startRadius: 0, endCenter: light, endRadius: 470, options: [.drawsAfterEndLocation])
    ctx.setShadow(offset: .zero, blur: 40, color: rgb(0xE87A2A, 0.55))
    fill(
        ctx,
        CGPath(
            ellipseIn: CGRect(x: pompomCentre.x - 85, y: pompomCentre.y - 95, width: 170, height: 150), transform: nil),
        rgb(0xF4A666, 0.35))
    ctx.restoreGState()

    // The Nordic pattern, cut out of the body.
    ctx.saveGState()
    ctx.addPath(body())
    ctx.clip()
    cutOut(ctx) {
        stroke(ctx, zigzag(), width: 20)
        stroke(ctx, stripe(base: 455), width: 15)
        stroke(ctx, stripe(base: 612, halfWidth: 205), width: 15)
        fill(ctx, dots(), .white)
    }
    ctx.restoreGState()

    // Gaps round the brim and the pompom, so they stand apart from the body.
    cutOut(ctx) {
        stroke(ctx, brim(), width: 36)
        stroke(ctx, pompom(), width: 34)
    }

    // Brim: a rolled band, lit along the top and shaded underneath. Its curve is close to a circle
    // centred far below, so a radial gradient follows it.
    ctx.saveGState()
    ctx.addPath(brim())
    ctx.clip()
    let radius = 250 * 250 / (2 * brimSag)
    let centre = CGPoint(x: 512, y: brimLeft.y - brimSag - radius)
    ctx.drawRadialGradient(
        gradient([rgb(0xFFC994), rgb(0xFFE2C4), .white, .white, rgb(0xFFF3E6)], [0, 0.25, 0.6, 0.85, 1]),
        startCenter: centre, startRadius: radius - 62, endCenter: centre, endRadius: radius + 62,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Both ends turn away round the head, so they're a little darker.
    ctx.drawLinearGradient(
        gradient([rgb(0xF79A4E, 0.22), rgb(0xF79A4E, 0), rgb(0xF79A4E, 0), rgb(0xF79A4E, 0.3)], [0, 0.22, 0.7, 1]),
        start: CGPoint(x: 200, y: 0), end: CGPoint(x: 824, y: 0), options: [])
    ctx.restoreGState()

    // Pompom: a round highlight on the top left, plus a small one on every bump.
    ctx.saveGState()
    ctx.addPath(pompom())
    ctx.clip()
    let shine = CGPoint(x: pompomCentre.x - 38, y: pompomCentre.y + 38)
    ctx.drawRadialGradient(
        gradient([.white, .white, rgb(0xFFEBD8), rgb(0xFFC48E)], [0, 0.3, 0.7, 1]),
        startCenter: shine, startRadius: 0, endCenter: shine, endRadius: 175, options: [.drawsAfterEndLocation])
    for bump in bumpCentres() {
        let b = CGPoint(x: bump.x - 8, y: bump.y + 8)
        ctx.drawRadialGradient(
            gradient([rgb(0xFFFFFF, 0.7), rgb(0xFFFFFF, 0)], [0, 1]),
            startCenter: b, startRadius: 0, endCenter: b, endRadius: 22, options: [])
    }
    ctx.restoreGState()
}

/// Draws into a new transparent square bitmap of `pixels` × `pixels`, in canvas coordinates.
func bitmap(_ pixels: Int, _ draw: (CGContext) -> Void) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    draw(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func drawIcon(_ ctx: CGContext) {
    // Apple's icon grid: the rounded square is 824 pt inside a 1024 pt canvas, leaving room for the shadow.
    let squircle = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185,
        transform: nil)

    // A soft shadow under the shape, like the system icons.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: rgb(0x000000, 0.3))
    fill(ctx, squircle, .white)
    ctx.restoreGState()

    // Warm orange gradient, lighter at the top.
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient([rgb(0xFF6B2B), rgb(0xFFB540)], [0, 1]), start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924),
        options: [])
    ctx.restoreGState()

    // The hat, tilted 12° to the right and centred (a touch high, as its shadow falls below).
    let tilt = CGAffineTransform(rotationAngle: -12 * .pi / 180)
    let bounds = brim().union(body()).union(pompom()).copy(using: [tilt])!.boundingBoxOfPath
    let hat = bitmap(1024) { hatCtx in
        hatCtx.translateBy(x: 512 - bounds.midX, y: 520 - bounds.midY)
        hatCtx.concatenate(tilt)
        drawHat(hatCtx)
    }
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 18, color: rgb(0x993300, 0.35))
    ctx.draw(hat.cgImage!, in: CGRect(x: 0, y: 0, width: canvas, height: canvas))
}

// Write every size macOS wants into an .iconset folder, then let `iconutil` pack the .icns.
let iconset = URL(filePath: NSTemporaryDirectory()).appending(path: "AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)  // our own temporary folder from a previous run
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

// Render once at full size and scale that down: Core Graphics shadows don't scale with the
// drawing, so drawing straight at 16 px would give huge shadows.
let master = bitmap(1024, drawIcon).cgImage!
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let rep = bitmap(pixels) { ctx in
            ctx.interpolationQuality = .high
            ctx.draw(master, in: CGRect(x: 0, y: 0, width: canvas, height: canvas))
        }
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try rep.representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(filePath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
