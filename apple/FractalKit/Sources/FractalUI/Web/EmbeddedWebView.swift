import FractalFeatures
import SwiftUI
import WebKit

/// A screen not yet native: the mobile web build, bundled with the app, inside it. It shares the app's
/// sign-in, and its changes reach the native screens through the feed.
public struct EmbeddedWebView: View {
    let path: String
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var shared: SharedFile?

    public init(path: String) { self.path = path }

    public var body: some View {
        WebContainer(path: path, model: model, openExternal: { openURL($0) }, share: { shared = SharedFile(url: $0) })
            .ignoresSafeArea(edges: .bottom)
            #if os(iOS)
            .sheet(item: $shared) { file in ShareSheet(url: file.url) }
            #endif
    }

    struct SharedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }
}

/// Pages that may load inside: the app's own, and the players and previews it embeds (as the Mac app's
/// `may_load`). Anything else opens in the browser.
enum WebNavigation {
    static let frameHosts: Set<String> = [
        "www.youtube-nocookie.com", "www.youtube.com", "www.instagram.com", "drive.google.com", "docs.google.com",
        "accounts.google.com", "www.dropbox.com",
    ]

    static func mayLoad(_ url: URL) -> Bool {
        switch url.scheme {
        case AppSchemeHandler.scheme: url.host == AppSchemeHandler.host
        case "about": true
        case "https": url.host.map(frameHosts.contains) ?? false
        default: false
        }
    }
}

@MainActor
final class WebCoordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
    let openExternal: (URL) -> Void

    init(openExternal: @escaping (URL) -> Void) { self.openExternal = openExternal }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if WebNavigation.mayLoad(url) { return .allow }
        if action.targetFrame?.isMainFrame ?? true { openExternal(url) }
        return .cancel
    }

    /// A link that would open a tab opens the browser instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { openExternal(url) }
        return nil
    }
}

@MainActor
func makeWebView(path: String, model: AppModel, coordinator: WebCoordinator, openExternal: @escaping (URL) -> Void,
                 share: @escaping (URL) -> Void) -> WKWebView {
    let configuration = WKWebViewConfiguration()
    let web = Bundle.main.url(forResource: "web", withExtension: nil) ?? Bundle.main.bundleURL.appending(path: "web")
    configuration.setURLSchemeHandler(AppSchemeHandler(root: web), forURLScheme: AppSchemeHandler.scheme)
    let queue = ShellQueue(directory: URL.applicationSupportDirectory.appending(path: "unsent-web"))
    let bridge = ShellBridge(model: model, queue: queue, openExternal: openExternal, share: share)
    configuration.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: ShellBridge.name)
    configuration.userContentController.addUserScript(WKUserScript(
        source: ShellBridge.script(model: model), injectionTime: .atDocumentStart, forMainFrameOnly: true))
    #if os(iOS)
    configuration.allowsInlineMediaPlayback = true
    #endif
    let view = WKWebView(frame: .zero, configuration: configuration)
    view.navigationDelegate = coordinator
    view.uiDelegate = coordinator
    view.allowsBackForwardNavigationGestures = true
    var components = URLComponents()
    components.scheme = AppSchemeHandler.scheme
    components.host = AppSchemeHandler.host
    components.path = path.hasPrefix("/") ? path : "/\(path)"
    view.load(URLRequest(url: components.url!))
    return view
}

#if os(iOS)
struct WebContainer: UIViewRepresentable {
    let path: String
    let model: AppModel
    let openExternal: (URL) -> Void
    let share: (URL) -> Void

    func makeCoordinator() -> WebCoordinator { WebCoordinator(openExternal: openExternal) }

    func makeUIView(context: Context) -> WKWebView {
        makeWebView(path: path, model: model, coordinator: context.coordinator, openExternal: openExternal, share: share)
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
#else
struct WebContainer: NSViewRepresentable {
    let path: String
    let model: AppModel
    let openExternal: (URL) -> Void
    let share: (URL) -> Void

    func makeCoordinator() -> WebCoordinator { WebCoordinator(openExternal: openExternal) }

    func makeNSView(context: Context) -> WKWebView {
        makeWebView(path: path, model: model, coordinator: context.coordinator, openExternal: openExternal, share: share)
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
}
#endif
