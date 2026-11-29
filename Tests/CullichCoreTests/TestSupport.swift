import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A fresh temporary folder per test. Tests never touch ~/Pictures.
final class TempFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "CullichTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func folder(_ path: String) throws -> URL {
        let folder = url.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// A stand-in file (good enough for RAWs: grouping only looks at names).
    @discardableResult
    func file(_ path: String) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        return file
    }

    /// A real 8x8 JPEG, optionally with EXIF dates and other EXIF/TIFF fields.
    /// `type: .heic` writes a HEIC instead.
    @discardableResult
    func jpeg(_ path: String, original: String? = nil, subsec: String? = nil, digitized: String? = nil,
              exif extraExif: [CFString: Any] = [:], tiff: [CFString: Any] = [:], type: UTType = .jpeg) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)

        let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let image = context.makeImage()!

        var exif = extraExif
        if let original { exif[kCGImagePropertyExifDateTimeOriginal] = original }
        if let subsec { exif[kCGImagePropertyExifSubsecTimeOriginal] = subsec }
        if let digitized { exif[kCGImagePropertyExifDateTimeDigitized] = digitized }

        let destination = CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil)!
        let properties: [CFString: Any] = [kCGImagePropertyExifDictionary: exif, kCGImagePropertyTIFFDictionary: tiff]
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return file
    }
}

func localDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}
