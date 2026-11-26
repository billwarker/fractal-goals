import FractalDesign
import FractalFeatures
import SwiftUI

/// Where the app can go. A screen not yet native (apple/PARITY.md) is the embedded mobile web at that path.
public enum Route: Hashable {
    case web(String)
    case goals(rootId: String)
    case sessions(rootId: String)
    case notes(rootId: String)
}

/// The embedded mobile web as a pushed screen, with the native back control above it.
struct WebScreen: View {
    let path: String

    var body: some View {
        EmbeddedWebView(path: path)
            .navigationTitle("")
            #if os(iOS)
            .toolbarBackground(Palette.header, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            #endif
    }
}
