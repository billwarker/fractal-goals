#if os(iOS)
import FractalDomain
import SwiftUI
import UIKit

/// The bar mobile Safari puts over every keyboard: Done, to leave the field (a number pad has no key for it), and
/// for a metric's field the web's MathKeyBar (+ − × ÷ ( ) and "= result"; a number pad has no operator keys).
///
/// It's the field's own `inputAccessoryView`, so it belongs to the keyboard. SwiftUI's `.toolbar` with
/// `placement: .keyboard` belongs to the page: iOS 27 keeps its height free at the foot of the page with no
/// keyboard up, which lifted every page's footer by 48 pt.
@MainActor
final class KeyboardBar: NSObject {
    static let shared = KeyboardBar()

    private enum Layout {
        static let height: CGFloat = 44
        static let inset: CGFloat = 8
        static let gap: CGFloat = 4
        static let equalsWidth: CGFloat = 75 // web: client/src/components/common/MathKeyBar.module.css .equals (2 of 8 shares of 300px)
    }

    /// The metric field being edited, and its text.
    private var math: (field: UUID, text: String)?
    private let keys = UIStackView()
    private lazy var equals = Self.button("=") { [weak self] in
        guard let text = self?.math?.text, let result = MetricValues.expressionResult(text) else { return }
        EditingField.replace(with: MetricValues.formatResult(result))
        Haptics.tick()
    }
    /// A row of its own rather than a UIToolbar, which on iOS 27 folds keys that don't fit into a "…" menu.
    private lazy var bar: UIInputView = {
        let bar = UIInputView(frame: CGRect(x: 0, y: 0, width: 0, height: Layout.height), inputViewStyle: .keyboard)
        bar.autoresizingMask = .flexibleWidth
        let operators = UIStackView(arrangedSubviews: [
            ("+", "Plus"), ("−", "Minus"), ("×", "Times"), ("÷", "Divide"), ("(", "Open bracket"), (")", "Close bracket"),
        ].map { key, label in
            let button = Self.button(key) { EditingField.insert(key) }
            button.accessibilityLabel = label
            return button
        })
        operators.distribution = .fillEqually
        // One width whatever the result reads, so typing never moves the other keys.
        equals.widthAnchor.constraint(equalToConstant: Layout.equalsWidth).isActive = true
        operators.setContentHuggingPriority(.defaultLow, for: .horizontal)
        keys.spacing = Layout.gap
        keys.addArrangedSubview(operators)
        keys.addArrangedSubview(equals)
        let done = Self.button("Done", weight: .semibold) { dismissKeyboard() }
        for view in [keys, done] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
            view.topAnchor.constraint(equalTo: bar.topAnchor).isActive = true
            view.bottomAnchor.constraint(equalTo: bar.bottomAnchor).isActive = true
        }
        done.setContentCompressionResistancePriority(.required, for: .horizontal)
        done.setContentHuggingPriority(.required, for: .horizontal)
        // The keyboard sizes the bar from no width, so its edges give way until it has one.
        let edges = [
            keys.leadingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.leadingAnchor, constant: Layout.inset),
            done.leadingAnchor.constraint(equalTo: keys.trailingAnchor, constant: Layout.gap),
            done.trailingAnchor.constraint(equalTo: bar.safeAreaLayoutGuide.trailingAnchor, constant: -Layout.inset),
            done.widthAnchor.constraint(greaterThanOrEqualToConstant: Layout.height),
        ]
        edges.forEach { $0.priority = .init(999); $0.isActive = true }
        return bar
    }()

    private static func button(_ title: String, weight: UIFont.Weight = .regular, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system, primaryAction: UIAction(title: title) { _ in action() })
        button.titleLabel?.font = .systemFont(ofSize: UIFont.buttonFontSize, weight: weight)
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.tintColor = .label
        return button
    }

    /// Puts the bar on the field that has just begun editing. An alert's field keeps the system's own keyboard.
    func attach(to field: Any?) {
        guard let field = field as? UIView, !Self.isInAlert(field) else { return }
        if let field = field as? UITextField, field.inputAccessoryView !== bar {
            field.inputAccessoryView = bar
        } else if let field = field as? UITextView, field.inputAccessoryView !== bar {
            field.inputAccessoryView = bar
        } else {
            return
        }
        layOut()
        field.reloadInputViews()
    }

    /// A metric's field is being edited, with this text; nil once it's left. Another field may already have
    /// taken over by then, so only the field that set the keys clears them.
    func edit(_ field: UUID, text: String?) {
        if let text { math = (field, text) } else if math?.field == field { math = nil } else { return }
        layOut()
    }

    private func layOut() {
        // Hidden, not removed: the bar keeps its height as keys come and go.
        keys.isHidden = math == nil
        guard let math else { return }
        let result = MetricValues.expressionResult(math.text).map(MetricValues.formatResult)
        UIView.performWithoutAnimation {
            equals.setTitle(result.map { "= \($0)" } ?? "=", for: .normal)
            equals.layoutIfNeeded()
        }
        equals.accessibilityLabel = result.map { "Equals \($0)" } ?? "Equals"
        equals.isEnabled = result != nil
    }

    private static func isInAlert(_ view: UIView) -> Bool {
        var responder: UIResponder? = view
        while let current = responder {
            if current is UIAlertController { return true }
            responder = current.next
        }
        return false
    }
}

/// Shows MathKeyBar's keys over the keyboard while this metric field is focused.
struct MathKeyBarModifier: ViewModifier {
    let text: String
    let focused: Bool
    @State private var field = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: focused, initial: true) { _, now in KeyboardBar.shared.edit(field, text: now ? text : nil) }
            .onChange(of: text) { _, now in if focused { KeyboardBar.shared.edit(field, text: now) } }
            .onDisappear { KeyboardBar.shared.edit(field, text: nil) }
    }
}
#endif
