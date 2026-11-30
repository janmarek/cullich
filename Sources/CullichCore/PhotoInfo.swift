import Foundation
import ImageIO

/// Camera settings shown in the info overlay, read from the EXIF header.
public struct PhotoInfo: Sendable, Equatable {
    public var camera: String?
    /// Seconds, e.g. 0.004 for 1/250 s.
    public var exposureTime: Double?
    public var fNumber: Double?
    public var iso: Int?
    /// Millimetres.
    public var focalLength: Double?
    public var pixelWidth: Int?
    public var pixelHeight: Int?

    public init(
        camera: String? = nil, exposureTime: Double? = nil, fNumber: Double? = nil,
        iso: Int? = nil, focalLength: Double? = nil, pixelWidth: Int? = nil, pixelHeight: Int? = nil
    ) {
        self.camera = camera
        self.exposureTime = exposureTime
        self.fNumber = fNumber
        self.iso = iso
        self.focalLength = focalLength
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }

    /// Reads only the header. JPG first, then the RAW (they normally carry the same EXIF).
    @concurrent
    public static func read(_ group: PhotoGroup) async -> PhotoInfo {
        for url in [group.previewURL, group.rawURL].compactMap({ $0 }) {
            if let info = read(url) { return info }
        }
        return PhotoInfo()
    }

    public static func read(_ url: URL) -> PhotoInfo? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any]
        else { return nil }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        return PhotoInfo(
            camera: cameraName(
                make: tiff[kCGImagePropertyTIFFMake] as? String,
                model: tiff[kCGImagePropertyTIFFModel] as? String),
            exposureTime: exif[kCGImagePropertyExifExposureTime] as? Double,
            fNumber: exif[kCGImagePropertyExifFNumber] as? Double,
            iso: (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first,
            focalLength: exif[kCGImagePropertyExifFocalLength] as? Double,
            pixelWidth: properties[kCGImagePropertyPixelWidth] as? Int,
            pixelHeight: properties[kCGImagePropertyPixelHeight] as? Int
        )
    }

    /// "FUJIFILM" + "X-T5" → "FUJIFILM X-T5"; "Canon" + "Canon EOS 600D" → "Canon EOS 600D".
    static func cameraName(make: String?, model: String?) -> String? {
        let make = make?.trimmingCharacters(in: .whitespaces) ?? ""
        let model = model?.trimmingCharacters(in: .whitespaces) ?? ""
        if model.isEmpty { return make.isEmpty ? nil : make }
        if make.isEmpty || model.lowercased().hasPrefix(make.lowercased()) { return model }
        return "\(make) \(model)"
    }

    // MARK: Formatting

    /// "1/250 s", "0.3 s", "2 s".
    public var shutterText: String? {
        guard let t = exposureTime, t > 0 else { return nil }
        if t < 0.3 { return "1/\(Int((1 / t).rounded())) s" }
        return t < 1 ? String(format: "%.1f s", t) : "\(Self.trimmed(t)) s"
    }

    /// "ƒ/2.8", "ƒ/8".
    public var apertureText: String? { fNumber.map { "ƒ/\(Self.trimmed($0))" } }

    public var isoText: String? { iso.map { "ISO \($0)" } }

    /// "23 mm".
    public var focalLengthText: String? { focalLength.map { "\(Self.trimmed($0)) mm" } }

    /// 8.0 → "8", 2.8 → "2.8".
    private static func trimmed(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : String(format: "%.1f", value)
    }
}
