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
                // Laid out at the top of a tall column the web gallery's width: a block fills the width, an
                // inline control keeps its own, and SwiftUI reports the size it actually laid out.
                let probe = SizeProbe()
                let column = CGSize(width: ComponentGallery.width, height: 2000)
                let host = UIHostingController(rootView: specimen.view
                    .onGeometryChange(for: CGSize.self, of: { $0.size }, action: { probe.size = $0 })
                    .frame(width: column.width, height: column.height, alignment: .topLeading))
                host.overrideUserInterfaceStyle = style
                host.safeAreaRegions = []
                host.view.backgroundColor = UIColor(ComponentGallery.background(dark: style == .dark))
                host.view.frame = CGRect(origin: CGPoint(x: 16, y: 120), size: column)
                window.addSubview(host.view)
                host.view.layoutIfNeeded()
                // UIKit-backed views (a multi-line text field) settle after their first layout.
                var size = CGSize.zero
                for _ in 0..<5 {
                    try? await Task.sleep(for: .milliseconds(30))
                    host.view.layoutIfNeeded()
                    if probe.size == size { break }
                    size = probe.size
                }
                let format = UIGraphicsImageRendererFormat()
                format.scale = 3
                // sRGB, as the web's captures are: the default on these screens is Display P3.
                format.preferredRange = .standard
                let image = UIGraphicsImageRenderer(bounds: CGRect(origin: .zero, size: size), format: format).image { _ in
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

/// The size SwiftUI laid a specimen out at.
@MainActor
private final class SizeProbe {
    var size = CGSize.zero
}
#endif
