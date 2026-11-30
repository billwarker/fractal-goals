import FractalDesign
import SwiftUI

/// A labelled input as components/atoms/Input.jsx draws it: label above, error below.
struct FormField: View {
    let label: String
    @Binding var text: String
    var placeholder = ""
    var secure = false
    var error: String?
    var content: TextContentKind = .plain
    var onLeave: () -> Void = {}
    @FocusState private var focused: Bool

    enum TextContentKind { case plain, username, email, password, newPassword }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            Text(label).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textSecondary)
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .focused($focused)
            .modifier(TextKind(kind: content))
            .padding(.horizontal, Metric.spacing("md"))
            .padding(.vertical, Metric.spacing("sm") + 2)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                .stroke(error == nil ? AnyShapeStyle(Palette.border) : AnyShapeStyle(Palette.danger)))
            .accessibilityLabel(label)
            if let error {
                Text(error).font(Metric.font("xs")).foregroundStyle(Palette.danger)
            }
        }
        .onChange(of: focused) { _, now in if !now { onLeave() } }
    }
}

private struct TextKind: ViewModifier {
    let kind: FormField.TextContentKind

    func body(content: Content) -> some View {
        #if os(iOS)
        switch kind {
        case .plain: content
        case .username: content.textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
        case .email:
            content.textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        case .password: content.textContentType(.password)
        case .newPassword: content.textContentType(.newPassword)
        }
        #else
        content
        #endif
    }
}

/// The web's primary and secondary buttons.
/// @web atoms/Button
struct AppButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary }
    var variant: Variant = .primary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Metric.font("md", weight: variant == .primary ? .bold : .medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Metric.spacing("md"))
            .foregroundStyle(variant == .primary ? AnyShapeStyle(Color.white) : AnyShapeStyle(Palette.textPrimary))
            .background(variant == .primary ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.elevated),
                        in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).stroke(Palette.border, lineWidth: variant == .secondary ? 1 : 0))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
    }
}
