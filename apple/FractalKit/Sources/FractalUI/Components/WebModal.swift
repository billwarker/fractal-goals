import FractalDesign
import SwiftUI

/// components/atoms/Modal.jsx at phone width, for forms presented as sheets: the title and a red ×,
/// the body scrolling under a rule, then the footer's Cancel and the primary action.
struct WebModal<Content: View>: View {
    let title: String
    var primary: String?
    var primaryDisabled = false
    var working = false
    var danger = false
    var error: String?
    var primaryAction: () -> Void = {}
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                Text(title).font(Metric.font("xl", weight: .bold)).foregroundStyle(Palette.textPrimary).lineLimit(2)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.danger)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, Metric.spacing("lg")).padding(.trailing, Metric.spacing("sm")).padding(.vertical, Metric.spacing("sm"))
            Rectangle().fill(Palette.border).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if let error {
                        Text(error).font(Metric.font("sm")).foregroundStyle(Palette.danger)
                            .padding(Metric.spacing("sm")).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    content
                }
                .padding(Metric.spacing("lg"))
            }
            if let primary {
                Rectangle().fill(Palette.border).frame(height: 1)
                HStack(spacing: Metric.spacing("md")) {
                    Button("Cancel") { dismiss() }.buttonStyle(AppButtonStyle(variant: .secondary))
                    Button(working ? "Saving…" : primary, action: primaryAction)
                        .buttonStyle(AppButtonStyle())
                        .tint(danger ? Palette.danger.color(dark: true) : nil)
                        .disabled(primaryDisabled || working)
                }
                .padding(Metric.spacing("lg"))
            }
        }
        .background(Palette.card)
        .presentationDragIndicator(.hidden)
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
            content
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
            HStack(spacing: 8) {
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

    var body: some View {
        Group {
            if multiline {
                TextField(placeholder, text: $text, axis: .vertical).lineLimit(3, reservesSpace: true).padding(.vertical, 8)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .font(Metric.font("md"))
        .padding(.horizontal, Metric.spacing("md"))
        .frame(minHeight: 40)
        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).stroke(Palette.border))
    }
}
