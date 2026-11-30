// Xcode previews: open this file in Xcode and show the canvas with Editor → Canvas (⌥⌘↩).
// `#if DEBUG` keeps them, and the repo path below, out of the release app.
#if DEBUG
    import CullichCore
    import SwiftUI

    /// Every kind of grid cell side by side, normal and compact: unmarked, favorite, rejected, a
    /// JPG+RAF pair, a RAW-only photo and a selected one. Uses real photos from `SamplePictures/`.
    /// Read-only: the marks are set in memory, not on the files.
    private struct ThumbnailGallery: View {
        var size: CGFloat = 180

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                row(compact: false)
                row(compact: true)
            }
            .padding()
        }

        private func row(compact: Bool) -> some View {
            HStack(alignment: .top, spacing: compact ? 2 : 12) {
                ForEach(Sample.all, id: \.title) { sample in
                    VStack(spacing: 4) {
                        ThumbnailCell(
                            photo: sample.photo, url: sample.photo.displayURL,
                            pixelSize: Int(size * (compact ? 3 : 2)),  // 2× Retina, compact crops 1.5× more
                            isSelected: sample.isSelected, isCompact: compact)
                        if !compact {
                            Text(sample.title).font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                    .frame(width: size)
                }
            }
        }
    }

    private struct Sample {
        let title: String
        let photo: PhotoGroup
        var isSelected = false

        static let all = [
            Sample(title: "unmarked", photo: photo("2017/05-coast/IMG_8611.JPG")),
            Sample(title: "favorite", photo: photo("2018/03-snow/_MG_0162.JPG", favorite: true)),
            Sample(title: "rejected", photo: photo("2016/10-forest/IMG_5927.JPG", rejected: true)),
            Sample(
                title: "JPG+RAF, favorite",
                photo: photo("2019/04-kitchen/DSCF6490.JPG", "2019/04-kitchen/DSCF6490.RAF", favorite: true)),
            Sample(title: "RAW only", photo: photo("2008/canal/IMG_1707.CR2")),
            Sample(title: "selected", photo: photo("lighthouse.jpg"), isSelected: true),
        ]

        /// The repo's `SamplePictures/`, found from this source file's path (previews run from Xcode,
        /// on the machine that has the repo).
        private static let root = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "SamplePictures")

        /// One photo made of the given sample files, grouped like the scanner does.
        private static func photo(_ paths: String..., favorite: Bool = false, rejected: Bool = false) -> PhotoGroup {
            let files = paths.map {
                ScannedFile(url: root.appending(path: $0), tagNames: favorite ? [favoriteTag] : [])
            }
            return PhotoGrouping.groups(from: files, isRejected: rejected)[0]
        }
    }

    #Preview("Thumbnails") {
        ThumbnailGallery()
    }

    #Preview("Thumbnails, dark") {
        ThumbnailGallery()
            .preferredColorScheme(.dark)
    }
#endif
