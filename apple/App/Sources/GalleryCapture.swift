#if DEBUG
import FractalUI
import SwiftUI
import UIKit

/// Debug builds launched with `--gallery` show the component gallery. With `GALLERY_DIR` set they also
/// write each specimen there, as apple/scripts/gallery-capture.sh asks: `<theme>/<id>.png` at 3× on the
/// web's background, `sizes.json` with each specimen's size in points, then `done`.
@MainActor
enum GalleryCapture {
    static var requested: Bool { ProcessInfo.processInfo.arguments.contains("--gallery") }

    static func run() async {
        guard let path = ProcessInfo.processInfo.environment["GALLERY_DIR"],
              let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let directory = URL(fileURLWithPath: path)
        var sizes: [String: [String: [Double]]] = [:]
        for (theme, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            let folder = directory.appending(path: theme)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for specimen in ComponentGallery.specimens {
                let host = UIHostingController(rootView: specimen.view)
                host.overrideUserInterfaceStyle = style
                host.safeAreaRegions = []
                host.view.backgroundColor = UIColor(ComponentGallery.background(dark: style == .dark))
                // Laid out in the web's gallery width: a block fills it, an inline control keeps its own size.
                let size = host.sizeThatFits(in: CGSize(width: ComponentGallery.width, height: .greatestFiniteMagnitude))
                host.view.frame = CGRect(origin: CGPoint(x: 16, y: 120), size: size)
                window.addSubview(host.view)
                host.view.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(30))
                let format = UIGraphicsImageRendererFormat()
                format.scale = 3
                // sRGB, as the web's captures are: the default on these screens is Display P3.
                format.preferredRange = .standard
                let image = UIGraphicsImageRenderer(bounds: host.view.bounds, format: format).image { _ in
                    _ = host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
                }
                try? image.pngData()?.write(to: folder.appending(path: "\(specimen.id).png"))
                sizes[specimen.id, default: [:]][theme] = [Double(size.width), Double(size.height)]
                host.view.removeFromSuperview()
            }
        }
        let data = try? JSONSerialization.data(withJSONObject: sizes, options: [.prettyPrinted, .sortedKeys])
        try? data?.write(to: directory.appending(path: "sizes.json"))
        try? Data().write(to: directory.appending(path: "done"))
    }
}
#endif
