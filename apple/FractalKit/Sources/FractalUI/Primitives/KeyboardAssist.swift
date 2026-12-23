import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The software keyboard, app-wide: whether it's up (a page hides its dock while it is), a tap outside the
/// field being edited putting it away, and the field brought up to just above the middle of what the
/// keyboard leaves visible when it would otherwise sit low, so typing happens where the eye is.
/// The web does the same on touch screens (client/src/hooks/useKeyboardAssist.js).
@MainActor @Observable
public final class KeyboardAssist {
    public static let shared = KeyboardAssist()
    public private(set) var visible = false
    /// The top edge of the keyboard and its bar on the screen, while it's up.
    private(set) var keyboardTop: CGFloat?

    /// Where a field lands, as a share of the visible height from its top, and how low it may sit before
    /// it's moved: a field already in the upper part stays where the user scrolled it.
    private enum Reveal {
        static let target: CGFloat = 0.4
        static let lowest: CGFloat = 0.55
        static let settle: Duration = .milliseconds(50)
    }

    #if os(iOS)
    private var installed = false
    private let dismisser = OutsideTapDismisser()

    /// Once, at launch.
    public func install() {
        guard !installed else { return }
        installed = true
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
            MainActor.assumeIsolated { KeyboardAssist.shared.keyboardWillShow(frame) }
        }
        center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { KeyboardAssist.shared.revealEditingField() }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                KeyboardAssist.shared.visible = false
                KeyboardAssist.shared.keyboardTop = nil
            }
        }
        // The bar over the keyboard; and moving from one field to the next while the keyboard stays up.
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                let field = note.object as? UIView
                MainActor.assumeIsolated {
                    KeyboardBar.shared.attach(to: field)
                    guard KeyboardAssist.shared.visible else { return }
                    Task { @MainActor in
                        try? await Task.sleep(for: Reveal.settle)
                        KeyboardAssist.shared.revealEditingField()
                    }
                }
            }
        }
        center.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            let window = note.object as? UIWindow
            MainActor.assumeIsolated { if let window { KeyboardAssist.shared.dismisser.attach(to: window) } }
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            scene.windows.forEach(dismisser.attach)
        }
    }

    private func keyboardWillShow(_ frame: CGRect?) {
        // A hardware keyboard shows only its bar along the bottom; that isn't the keyboard being up.
        guard let frame, frame.height > 0, frame.minY < UIScreen.main.bounds.height else { return }
        keyboardTop = frame.minY
        visible = true
    }

    /// The focused field moved to `Reveal.target` within its scroll view's visible part, when it sits below
    /// `Reveal.lowest` of it (or under the keyboard).
    private func revealEditingField() {
        guard let field = EditingField.view(), let window = field.window,
              let scroll = Self.enclosingScrollView(of: field) else { return }
        let fieldFrame = field.convert(field.bounds, to: window)
        let scrollFrame = scroll.convert(scroll.bounds, to: window)
        let inset = scroll.adjustedContentInset
        let top = scrollFrame.minY + inset.top
        let bottom = min(scrollFrame.maxY - inset.bottom, keyboardTop ?? .infinity)
        let height = bottom - top
        guard height > 0, fieldFrame.midY > top + height * Reveal.lowest else { return }
        let delta = fieldFrame.midY - (top + height * Reveal.target)
        let maxOffset = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
        let offset = min(max(scroll.contentOffset.y + delta, -inset.top), maxOffset)
        guard abs(offset - scroll.contentOffset.y) > 1 else { return }
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: offset), animated: true)
    }

    /// The page's scroll view: the nearest one around the field that isn't a text view's own.
    private static func enclosingScrollView(of field: UIView) -> UIScrollView? {
        var view = field.superview
        while let current = view {
            if let scroll = current as? UIScrollView, !(scroll is UITextView) { return scroll }
            view = current.superview
        }
        return nil
    }
    #else
    public func install() {}
    #endif
}

#if os(iOS)
/// A tap anywhere but a text field ends editing, as tapping the page does on mobile web. The tap still
/// reaches what it landed on, so a button pressed while typing works first time.
@MainActor
private final class OutsideTapDismisser: NSObject, UIGestureRecognizerDelegate {
    private var windows = NSHashTable<UIWindow>.weakObjects()

    func attach(to window: UIWindow) {
        guard !windows.contains(window) else { return }
        windows.add(window)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard KeyboardAssist.shared.visible else { return }
        tap.view?.endEditing(true)
    }

    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        MainActor.assumeIsolated {
            var view = touch.view
            while let current = view {
                if current is UITextField || current is UITextView { return false }
                view = current.superview
            }
            return true
        }
    }

    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
#endif
