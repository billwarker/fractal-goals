#if os(iOS)
import UIKit

/// Which way the app may face. iPhone is portrait everywhere except an expanded chart, which allows
/// landscape while it's open; iPad turns freely. The app delegate answers UIKit with `mask`, so the
/// rule holds for every screen, not just the ones that ask.
@MainActor
public enum OrientationLock {
    public private(set) static var mask: UIInterfaceOrientationMask = portraitMask

    private static var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    private static var portraitMask: UIInterfaceOrientationMask { isPhone ? .portrait : .all }

    /// An expanded chart opened: turn to landscape, either way round, as the phone is held.
    static func allowLandscape() {
        guard isPhone else { return }
        apply(.landscape)
    }

    /// The expanded chart closed: back to portrait.
    static func restorePortrait() {
        guard isPhone else { return }
        apply(.portrait)
    }

    private static func apply(_ next: UIInterfaceOrientationMask) {
        mask = next
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: next)) { _ in }
    }
}
#endif
