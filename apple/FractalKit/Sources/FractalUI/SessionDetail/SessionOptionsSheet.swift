import FractalDesign
import FractalFeatures
import SwiftUI

/// SessionOptionsModal: a card per option (its title, what it does, and its button), stacked at phone width.
/// Save as Template opens a name field in its card, as the web's does.
/// @web sessionDetail/SessionOptionsModal
struct SessionOptionsSheet: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    let duplicate: () -> Void
    let delete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var templateName = ""

    var body: some View {
        WebModal(title: "Session Options") {
            VStack(alignment: .leading, spacing: WebCSS.SessionOptions.content.gap) {
                card("Save as Template", "Create a reusable template from this session's current activity structure.",
                     button: naming ? "Hide" : "Save as Template", variant: .secondary) { naming.toggle() } extra: {
                    if naming { templateForm }
                }
                if model.canDuplicate {
                    card("Duplicate Session", "Clone this session into a new active session with the same sections and activities.",
                         button: "Duplicate Session", variant: .primary) { dismiss(); duplicate() }
                }
                card(model.paused ? "Resume Session" : "Pause Session",
                     model.paused ? "Continue tracking time and activity for this session."
                         : "Temporarily stop this session without marking it complete.",
                     button: model.paused ? "Resume Session" : "Pause Session", variant: .secondary,
                     disabled: model.completed) {
                    let paused = model.paused
                    run {
                        if paused { try await model.resume() } else { try await model.pause() }
                        Haptics.action()
                    }
                    dismiss()
                }
                card("Delete Session", "Permanently remove this session and its tracked activity data.",
                     button: "Delete Session", variant: .danger, danger: true) { dismiss(); delete() }
            }
        }
        .onAppear { templateName = model.name }
    }

    /// The inline form under Save as Template.
    private var templateForm: some View {
        VStack(alignment: .leading, spacing: WebCSS.SessionOptions.inlineForm.gap) {
            FGTextField("Template Name", text: $templateName, placeholder: "Template name")
            // Column-reverse at phone width: the primary action on top.
            VStack(spacing: WebCSS.SessionOptions.inlineActions.gap) {
                Button("Create Template") {
                    let name = templateName.trimmingCharacters(in: .whitespaces)
                    run {
                        try await model.saveAsTemplate(name)
                        Haptics.add()
                    }
                    dismiss()
                }
                .buttonStyle(.fg(.primary, fullWidth: true))
                .disabled(templateName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel") { naming = false; templateName = model.name }.buttonStyle(.fg(.ghost, fullWidth: true))
            }
        }
        .padding(.top, WebCSS.SessionOptions.inlineForm.paddingTop)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: WebCSS.SessionOptions.inlineForm.borderTopWidth) }
    }

    private func card(_ title: String, _ description: String, button: String, variant: FGButtonStyle.Variant,
                      disabled: Bool = false, danger: Bool = false, action: @escaping () -> Void,
                      @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        let shape = RoundedRectangle(cornerRadius: WebCSS.SessionOptions.optionCard.borderRadius)
        return VStack(alignment: .leading, spacing: WebCSS.SessionOptions.optionCard.gap) {
            VStack(alignment: .leading, spacing: WebCSS.SessionOptions.optionHeader.gap) {
                VStack(alignment: .leading, spacing: WebCSS.SessionOptions.optionCopy.gap) {
                    FGHeading(title, level: 4).frame(maxWidth: .infinity, alignment: .leading)
                    FGText(description, size: .sm, tone: .secondary)
                        .lineHeight(13, 18.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(button, action: action).buttonStyle(.fg(variant, fullWidth: true)).disabled(disabled)
            }
            extra()
        }
        .padding(WebCSS.SessionOptions.optionCard.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: shape)
        .overlay(shape.strokeBorder(danger ? AnyShapeStyle(ColorMix("color-brand-danger", 42, "color-border")) : AnyShapeStyle(Palette.border),
                                    lineWidth: 1))
    }
}
