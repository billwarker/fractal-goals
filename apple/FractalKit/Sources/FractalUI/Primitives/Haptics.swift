import FractalFeatures
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Central tactile feedback helper for the iPhone app. Respects the per-device
/// Settings → General → Haptic feedback toggle and is a no-op on macOS (`swift test`).
@MainActor
public enum Haptics {
    public static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: AppModel.hapticsKey) as? Bool ?? true
    }

    #if canImport(UIKit)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()
    #endif

    /// Gentle thud when opening a sidebar (`BottomSheet`).
    public static func softOpen() {
        guard isEnabled else { return }
        #if canImport(UIKit)
        soft.impactOccurred(intensity: 0.55)
        #endif
    }

    /// Crisp light impact for adding/creating entities and completions.
    public static func add() {
        guard isEnabled else { return }
        #if canImport(UIKit)
        light.impactOccurred(intensity: 0.75)
        #endif
    }

    /// Deliberate medium impact for timers (start/pause/resume/reset) and status changes.
    public static func action() {
        guard isEnabled else { return }
        #if canImport(UIKit)
        medium.impactOccurred(intensity: 0.85)
        #endif
    }

    /// Subtle selection tick for tag toggles, heatmap days, reordering, pins, and `MathKeys` `=`.
    public static func tick() {
        guard isEnabled else { return }
        #if canImport(UIKit)
        selection.selectionChanged()
        #endif
    }

    /// Light rigid tap for routine removals (removing a set, round, or session activity).
    public static func remove() {
        guard isEnabled else { return }
        #if canImport(UIKit)
        rigid.impactOccurred(intensity: 0.55)
        #endif
    }

    /// Distinct warning notification for confirmed destructive deletions.
    public static func destructive() {
        guard isEnabled else { return }
        #if canImport(UIKit)
        notification.notificationOccurred(.warning)
        #endif
    }
}
