import FractalAPI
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
    @State private var includePlan = true
    @State private var updating = false
    @State private var templates: TemplatesModel?

    var body: some View {
        WebModal(title: "Session Options") {
            VStack(alignment: .leading, spacing: WebCSS.SessionOptions.content.gap) {
                card("Save as Template", "Create a reusable template from this session's current activity structure.",
                     button: naming ? "Hide" : "Save as Template", variant: .secondary) { naming.toggle() } extra: {
                    if naming { templateForm }
                }
                if let currentTemplate {
                    card("Update", "Overwrite the template's existing activities with this session's.",
                         button: updating ? "Hide" : "Update", variant: .secondary, badge: currentTemplate) { updating.toggle() } extra: {
                        if updating {
                            SessionTemplateUpdateForm(template: liveTemplate, cancel: { updating = false }) { template, includePlan in
                                run {
                                    try await model.updateTemplate(template, includePlan: includePlan)
                                    Haptics.action()
                                }
                                dismiss()
                            }
                        }
                    }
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
        .task {
            let templates = model.makeTemplates()
            self.templates = templates
            await templates.observe()
        }
    }

    /// The live record of the template this session was made from, while it can still be updated.
    private var liveTemplate: JSONValue? {
        guard let id = model.session?["template_id"]?.string else { return nil }
        return templates?.sections.active.first { $0["id"]?.string == id }
    }

    /// The session's own copy of its template's name shows until the list loads, so the card doesn't pop in.
    private var currentTemplate: (name: String, color: String)? {
        if let liveTemplate { return (liveTemplate["name"]?.string ?? "", SessionCardContent.templateColor(liveTemplate)) }
        guard model.session?["template_id"]?.string != nil, templates?.loaded != true else { return nil }
        return model.templateName.map { ($0, model.templateColor) }
    }

    /// The inline form under Save as Template.
    private var templateForm: some View {
        VStack(alignment: .leading, spacing: WebCSS.SessionOptions.inlineForm.gap) {
            FGTextField("Template Name", text: $templateName, placeholder: "Template name")
                .padding(.bottom, SessionOptionsWeb.fieldMargin)
            IncludePlanCheckbox(isOn: $includePlan)
            // Column-reverse at phone width: the primary action on top.
            VStack(spacing: WebCSS.SessionOptions.inlineActions.gap) {
                Button("Create Template") {
                    let name = templateName.trimmingCharacters(in: .whitespaces)
                    run {
                        try await model.saveAsTemplate(name, includePlan: includePlan)
                        Haptics.add()
                    }
                    dismiss()
                }
                .buttonStyle(.fg(.primary, fullWidth: true))
                .disabled(templateName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancel") { naming = false; templateName = model.name }.buttonStyle(.fg(.ghost, fullWidth: true))
            }
        }
        .optionForm()
    }

    private func card(_ title: String, _ description: String, button: String, variant: FGButtonStyle.Variant,
                      disabled: Bool = false, danger: Bool = false, badge: (name: String, color: String)? = nil, action: @escaping () -> Void,
                      @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        let shape = RoundedRectangle(cornerRadius: WebCSS.SessionOptions.optionCard.borderRadius)
        return VStack(alignment: .leading, spacing: WebCSS.SessionOptions.optionCard.gap) {
            VStack(alignment: .leading, spacing: WebCSS.SessionOptions.optionHeader.gap) {
                VStack(alignment: .leading, spacing: WebCSS.SessionOptions.optionCopy.gap) {
                    FlowLayout(spacing: WebCSS.SessionOptions.optionTitleRow.gap, lineSpacing: WebCSS.SessionOptions.optionTitleRow.gap) {
                        FGHeading(title, level: 4)
                        if let badge { TemplateNameBadge(name: badge.name, color: badge.color, size: .md) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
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

private enum SessionOptionsWeb {
    static let fieldMargin = Metric.spacing("sm") // web: client/src/components/atoms/Input.module.css .container
}

private extension View {
    /// .inlineForm: a rule above the form a card opens.
    func optionForm() -> some View {
        padding(.top, WebCSS.SessionOptions.inlineForm.paddingTop)
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: WebCSS.SessionOptions.inlineForm.borderTopWidth) }
    }
}

/// Whether a template saved from a session also holds what the session recorded.
/// @web sessionDetail/IncludePlanCheckbox
struct IncludePlanCheckbox: View {
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: WebCSS.SessionOptions.includePlan.gap) {
            Toggle("Include the plan", isOn: $isOn).toggleStyle(FGCheckboxStyle(fillsRow: true))
            optionText("Sets, rounds, durations, logged values and tags")
        }
    }
}

@MainActor private func optionText(_ text: String) -> some View {
    FGText(text, size: .sm, tone: .secondary)
        .lineHeight(13, 18.85)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
}

/// Overwrite the session's template with this session's activities. There is no undo, so it names the
/// template and says what is replaced first. `template` is the live record, or nil until it loads.
/// @web sessionDetail/SessionTemplateUpdateForm
struct SessionTemplateUpdateForm: View {
    let template: JSONValue?
    let cancel: () -> Void
    let update: (JSONValue, Bool) -> Void
    @State private var includePlan = true

    var body: some View {
        VStack(alignment: .leading, spacing: WebCSS.SessionOptions.inlineForm.gap) {
            if let template {
                IncludePlanCheckbox(isOn: $includePlan)
                let kept = includePlan ? "Its planned values are replaced too." : "Activities already in it keep their planned values."
                optionText("Replace the sections and activities in “\(template["name"]?.string ?? "")”? \(kept) This can’t be undone.")
                if template["is_used_in_active_program"]?.bool == true {
                    optionText("An active program uses this template. Days you’ve already planned stay as they are until you pull the changes.")
                }
                // Column-reverse at phone width: the primary action on top.
                VStack(spacing: WebCSS.SessionOptions.inlineActions.gap) {
                    Button("Replace Template") { update(template, includePlan) }.buttonStyle(.fg(.danger, fullWidth: true))
                    Button("Cancel", action: cancel).buttonStyle(.fg(.ghost, fullWidth: true))
                }
            } else {
                FGLoadingState(variant: .inline)
            }
        }
        .optionForm()
    }
}
