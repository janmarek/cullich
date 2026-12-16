import Foundation
import ImageIO
import Testing

@testable import CullichCore

struct PhotoInfoTests {
    @Test func readsCameraSettingsFromJpeg() throws {
        let temp = try TempFolder()
        let url = try temp.jpeg(
            "a.jpg",
            exif: [
                kCGImagePropertyExifExposureTime: 0.004, kCGImagePropertyExifFNumber: 2.8,
                kCGImagePropertyExifISOSpeedRatings: [400], kCGImagePropertyExifFocalLength: 23.0,
                kCGImagePropertyExifLensMake: "FUJIFILM", kCGImagePropertyExifLensModel: "XF23mmF2 R WR",
            ],
            tiff: [kCGImagePropertyTIFFMake: "FUJIFILM", kCGImagePropertyTIFFModel: "X-T5"]
        )
        let info = try #require(PhotoInfo.read(url))
        #expect(info.camera == "FUJIFILM X-T5")
        #expect(info.cameraText == "FUJIFILM X-T5 with XF23mmF2 R WR")
        #expect(info.shutterText == "1/250 s")
        #expect(info.apertureText == "ƒ/2.8")
        #expect(info.isoText == "ISO 400")
        #expect(info.focalLengthText == "23 mm")
        #expect(info.pixelWidth == 8 && info.pixelHeight == 8)
    }

    @Test func missingFieldsAreNil() throws {
        let temp = try TempFolder()
        let info = try #require(PhotoInfo.read(try temp.jpeg("a.jpg")))
        #expect(info.camera == nil && info.lens == nil && info.shutterText == nil && info.isoText == nil)
        #expect(PhotoInfo.read(try temp.file("fake.raf")) == nil)
    }

    @Test func formatsValues() {
        #expect(PhotoInfo(exposureTime: 2).shutterText == "2 s")
        #expect(PhotoInfo(exposureTime: 0.5).shutterText == "0.5 s")
        #expect(PhotoInfo(exposureTime: 1.0 / 60).shutterText == "1/60 s")
        #expect(PhotoInfo(fNumber: 8).apertureText == "ƒ/8")
        #expect(PhotoInfo.cameraName(make: "Canon", model: "Canon EOS 600D") == "Canon EOS 600D")
        #expect(PhotoInfo.cameraName(make: "Apple", model: nil) == "Apple")
        #expect(PhotoInfo(camera: "Canon EOS 600D").cameraText == "Canon EOS 600D")
    }

    @Test func namesLenses() {
        #expect(
            PhotoInfo.lensName(make: "VILTROX ", model: "AF 25/1.7 XF   ", cameraMake: "FUJIFILM", cameraModel: "X-T3")
                == "VILTROX AF 25/1.7 XF")
        #expect(
            PhotoInfo.lensName(make: "FUJIFILM", model: "XF35mmF2 R WR", cameraMake: "FUJIFILM", cameraModel: "X-T3")
                == "XF35mmF2 R WR")
        #expect(
            PhotoInfo.lensName(
                make: "Apple", model: "iPhone 14 back dual wide camera 5.7mm f/1.5", cameraMake: "Apple",
                cameraModel: "iPhone 14") == "back dual wide camera 5.7mm f/1.5")
        #expect(
            PhotoInfo.lensName(make: nil, model: "70.0-300.0 mm", cameraMake: "Canon", cameraModel: "Canon EOS 600D")
                == "70.0-300.0 mm")
        #expect(PhotoInfo.lensName(make: "FUJIFILM", model: " ", cameraMake: "FUJIFILM", cameraModel: "X-T3") == nil)
    }
}
