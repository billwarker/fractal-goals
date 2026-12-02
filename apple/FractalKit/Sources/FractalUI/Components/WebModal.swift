import FractalDesign
import SwiftUI

/// components/atoms/Modal.jsx's contents at phone width, as its forms use it: the title and a close button
/// over a rule, then the body (a ModalBody inside the modal's own padding) with its ModalFooter of Cancel and
/// the primary action. Present it with `.fgModal`, which draws the panel and backdrop.
struct WebModal<Content: View>: View {
    let title: String
    var primary: String?
    var secondaryTitle = "Cancel"
    var primaryVariant: FGButtonStyle.Variant?
    var primaryDisabled = false
    var working = false
    var danger = false
    var footerFill = false
    var error: String?
    /// True when the web modal wraps its contents in `<ModalBody>` (adds 16pt inner padding).
    var usesModalBody = true
    /// True when the web modal fills the available modal height rather than hugging its content.
    var fillHeight = false
    var primaryAction: () -> Void = {}
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let spec = ComponentSpecs.modalCard
        let header = spec[part: "header"] ?? spec.root
        let titleBox = spec[part: "title"] ?? spec.root
        let close = spec[part: "close"] ?? spec.root
        let body = spec[part: "body"] ?? spec.root
        let panel = spec[part: "panel"] ?? spec.root
        let modalBody = usesModalBody ? ComponentSpecs.modalBody.root.padding : EdgeInsets()
        let actionVariant = primaryVariant ?? (danger ? .danger : .primary)
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(title).specText(titleBox).lineLimit(2).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { dismiss() } label: { FGIcon(WebIcons.close, size: 18) }
                    .buttonStyle(.fgIcon(.danger))
                    .foregroundStyle(close.foreground)
                    .accessibilityLabel("Close")
            }
            .padding(EdgeInsets(top: header.padding.top, leading: header.padding.leading,
                                bottom: header.padding.bottom, trailing: header.padding.trailing))
            Rectangle().fill(panel.border ?? .clear).frame(height: panel.borderWidth)
            let bodyStack = VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if let error {
                        Text(error).font(Metric.font("sm")).foregroundStyle(Palette.danger)
                            .padding(Metric.spacing("sm")).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(modalBody)
                if let primary {
                    FGModalFooter {
                        Button(secondaryTitle) { dismiss() }.buttonStyle(.fg(.secondary, fullWidth: footerFill))
                        Button(working ? "Saving…" : primary, action: primaryAction)
                            .buttonStyle(.fg(actionVariant, fullWidth: footerFill))
                            .disabled(primaryDisabled || working)
                    }
                }
            }
            .padding(EdgeInsets(top: body.padding.top, leading: body.padding.leading,
                                bottom: body.padding.bottom, trailing: body.padding.trailing))

            if fillHeight {
                ScrollView { bodyStack }
                    .frame(maxHeight: .infinity)
            } else {
                FittingScroll { bodyStack }
            }
        }
    }
}

/// A labelled control inside a modal form, as the web's form labels sit.
struct ModalField<Content: View>: View {
    let label: String
    var hint: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            Text(label).font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textSecondary)
            // A text field in it takes the label as its name, as <label for> names an input on the web.
            content.environment(\.fieldLabel, label)
            if let hint { Text(hint).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
        }
    }
}

/// The web's Checkbox atom: a box and its label.
struct WebCheckbox: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: Metric.spacing("sm")) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 18)).foregroundStyle(isOn ? Palette.brand : Palette.textSecondary)
                Text(label).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A text input styled as the web's Input atom.
struct WebTextField: View {
    let placeholder: String
    @Binding var text: String
    var multiline = false
    /// The label of the ModalField it sits in, if any: VoiceOver's name for the field.
    @Environment(\.fieldLabel) private var label

    var body: some View {
        Group {
            if multiline {
                TextField(placeholder, text: $text, axis: .vertical).lineLimit(3, reservesSpace: true).padding(.vertical, Metric.spacing("sm"))
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .font(Metric.font("md"))
        .padding(.horizontal, Metric.spacing("md"))
        .frame(minHeight: 40)
        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).stroke(Palette.border))
        // Named by its label; a placeholder is only an example.
        .accessibilityLabel(label ?? placeholder)
    }
}

extension EnvironmentValues {
    /// The visible label a form field sits under (ModalField), for the field to take as its accessible name.
    @Entry var fieldLabel: String?
}
