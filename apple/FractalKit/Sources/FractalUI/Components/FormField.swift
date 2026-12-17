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

    /// `code`: typed exactly, like an invite key (no capitals or corrections, nothing to autofill).
    enum TextContentKind { case plain, username, email, code, password, newPassword }

    var body: some View {
        // Drawn from the measured Input atom, as FGTextField is; this adds secure entry and content types.
        let spec = error == nil ? ComponentSpecs.inputDefault : ComponentSpecs.inputError
        let labelBox = spec[part: "label"] ?? spec.root
        let field = spec[part: "field"] ?? spec.root
        let line = field.height - field.padding.top - field.padding.bottom - 2 * field.borderWidth
        VStack(alignment: .leading, spacing: 0) {
            Text(label).specText(labelBox).padding(.bottom, labelBox.space(to: field))
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .focused($focused)
            .modifier(TextKind(kind: content))
            .font(field.font)
            .foregroundStyle(field.foreground)
            .frame(maxWidth: .infinity, minHeight: line, maxHeight: line, alignment: .leading)
            .specFrame(field)
            .accessibilityLabel(label)
            if let error, let errorBox = spec[part: "error"] {
                Text(error).specText(errorBox).padding(.top, field.space(to: errorBox))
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
        case .code: content.textInputAutocapitalization(.never).autocorrectionDisabled()
        case .password: content.textContentType(.password)
        case .newPassword: content.textContentType(.newPassword)
        }
        #else
        content
        #endif
    }
}

/// Full-width primary and secondary buttons: FGButtonStyle (the measured Button atom), filling the row.
struct AppButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary }
    var variant: Variant = .primary

    func makeBody(configuration: Configuration) -> some View {
        FGButtonStyle(variant: variant == .primary ? .primary : .secondary, size: .md, fullWidth: true).makeBody(configuration: configuration)
    }
}
