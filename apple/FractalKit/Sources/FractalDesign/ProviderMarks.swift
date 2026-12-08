import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Google Drive's and Dropbox's official marks (client/src/assets/providers, see its README), used only to
/// name a connected provider. Drive's is the published PNG, bundled unmodified; Dropbox's glyph is its
/// published SVG's own paths and colour (Glyph_128.svg), drawn as the file draws them.
public enum ProviderMarks {
    /// The mark's picture, or nil for a provider without one.
    public static func googleDrive() -> Image? {
        #if canImport(UIKit)
        guard let url = Bundle.module.url(forResource: "google-drive", withExtension: "png", subdirectory: "Providers"),
              let image = UIImage(contentsOfFile: url.path) else { return nil }
        return Image(uiImage: image)
        #else
        return nil
        #endif
    }

    /// Glyph_128.svg: its view box and paths, all filled in Dropbox blue (#0061FE).
    public static let dropboxViewBox = CGSize(width: 129, height: 128)
    public static let dropboxColor = Color(red: 0, green: 0x61 / 255, blue: 0xFE / 255)
    public static let dropboxPaths = [
        "M43.8866 30L23.589 42.75L43.8866 55.5L64.1877 42.75L84.4854 55.5L104.783 42.75L84.4854 30L64.1877 42.75L43.8866 30Z",
        "M43.8866 81.0002L23.589 68.2503L43.8866 55.5L64.1877 68.2503L43.8866 81.0002Z",
        "M64.1877 68.2503L84.4854 55.5L104.783 68.2503L84.4854 81.0002L64.1877 68.2503Z",
        "M64.1877 98L43.8866 85.25L64.1877 72.5L84.4854 85.25L64.1877 98Z",
    ]
}
