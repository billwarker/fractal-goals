import FractalDesign
import SwiftUI

/// A cloud storage provider's mark in a `size` square, as the web draws it: Drive's file at the size, Dropbox's
/// glyph 1.5× larger, since it fills less of its file (`scale` in the web's MARKS). Nothing for another provider.
/// Decorative: the provider's name is always beside it.
/// @web atoms/StorageProviderIcon
struct FGStorageProviderIcon: View {
    let provider: String
    var size: CGFloat = 24

    private static let dropboxScale = 1.5 // web: client/src/components/atoms/StorageProviderIcon.jsx MARKS.dropbox.scale

    var body: some View {
        Group {
            switch provider {
            case "google_drive":
                ProviderMarks.googleDrive()?.resizable().interpolation(.high).frame(width: size, height: size)
            case "dropbox":
                let drawn = size * Self.dropboxScale
                DropboxGlyph().fill(ProviderMarks.dropboxColor).frame(width: drawn, height: drawn)
            default:
                EmptyView()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Glyph_128.svg's paths, scaled from its view box.
private struct DropboxGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let box = ProviderMarks.dropboxViewBox
        var path = Path()
        for data in ProviderMarks.dropboxPaths { path.addPath(SVGPath.parse(data)) }
        return path.applying(CGAffineTransform(scaleX: rect.width / box.width, y: rect.height / box.height))
    }
}
