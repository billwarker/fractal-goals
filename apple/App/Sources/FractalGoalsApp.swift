import FractalAPI
import FractalFeatures
import FractalSync
import FractalUI
import SwiftUI
import UIKit

@main
struct FractalGoalsApp: App {
    @State private var model: AppModel

    init() {
        // UI tests point the app at their own server; builds at theirs (Info.plist FractalAPIURL).
        let address = ProcessInfo.processInfo.environment["FRACTAL_API_URL"]
            ?? Bundle.main.object(forInfoDictionaryKey: "FractalAPIURL") as? String ?? "https://my.fractalgoals.com"
        let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1") ?? 1
        let configuration = APIConfiguration(baseURL: URL(string: address)!, build: build,
                                             deviceName: UIDevice.current.name)
        let directory = URL.applicationSupportDirectory.appending(path: "mirrors")
        let testing = ProcessInfo.processInfo.arguments.contains("--ui-testing")
        let credentials: any CredentialStore = testing ? MemoryCredentialStore() : KeychainCredentialStore()
        let connectivity = Connectivity()
        _model = State(initialValue: AppModel(configuration: configuration,
                                              transport: testing ? UITestNetworkTransport(connectivity: connectivity) : URLSession.shared,
                                              credentials: credentials, directory: directory, connectivity: connectivity))
        if testing { UITestNetwork.listen(connectivity) }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if GalleryCapture.requested {
                ComponentGalleryView().task { await GalleryCapture.run() }
            } else {
                RootView(legal: Self.legal)
                    .environment(model)
            }
            #else
            RootView(legal: Self.legal)
                .environment(model)
            #endif

        }
    }

    /// The versions of the Terms and Privacy Policy bundled with this build.
    static let legal = LegalVersions(
        termsDocument: Bundle.main.url(forResource: "terms", withExtension: "md", subdirectory: "legal"),
        privacyDocument: Bundle.main.url(forResource: "privacy", withExtension: "md", subdirectory: "legal"))
        ?? LegalVersions(terms: "", privacy: "")
}
