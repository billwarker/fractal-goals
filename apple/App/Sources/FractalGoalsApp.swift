import FractalAPI
import FractalFeatures
import FractalSync
import FractalUI
import SwiftUI
import UIKit

@main
struct FractalGoalsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        // UI tests keep their session in a file, so relaunching between steps or recipes doesn't sign in
        // again; FRACTAL_UI_SESSION=memory starts signed out and keeps nothing (the sign-in journey).
        let credentials: any CredentialStore
        if !testing {
            credentials = KeychainCredentialStore()
        } else if ProcessInfo.processInfo.environment["FRACTAL_UI_SESSION"] == "memory" {
            credentials = MemoryCredentialStore()
        } else {
            credentials = FileCredentialStore(url: URL.cachesDirectory.appending(path: "ui-test-session.json"))
        }
        let connectivity = Connectivity()
        _model = State(initialValue: AppModel(configuration: configuration,
                                              transport: testing ? UITestNetworkTransport(connectivity: connectivity) : URLSession.shared,
                                              credentials: credentials, directory: directory, connectivity: connectivity))
        if testing {
            UITestNetwork.listen(connectivity)
            // Nothing to wait out between a tap and the screen it opens: tests wait for what appears, not time.
            // FRACTAL_UI_ANIMATIONS=on keeps them, for tests of what a transition leaves behind.
            UIView.setAnimationsEnabled(ProcessInfo.processInfo.environment["FRACTAL_UI_ANIMATIONS"] == "on")
        }
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if GalleryCapture.requested {
                ComponentGalleryView().task { await GalleryCapture.run() }
            } else {
                RootView(legal: Self.legal)
                    .environment(model)
                    .task { if RecipeDriver.requested { await RecipeDriver.run(model: model) } }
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

/// Answers UIKit's "which way may the app face?" from OrientationLock: portrait on iPhone, except
/// while an expanded chart is open.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationLock.mask
    }
}
