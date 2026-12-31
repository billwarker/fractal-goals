import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The iPhone half of the component gallery: the web's specimens (client/src/gallery/specimens.jsx) by the
/// same ids and sample content, drawn with the primitives. The app shows it, and captures each specimen for
/// apple/scripts/component-diff.mjs, when launched with `--gallery` (apple/scripts/gallery-capture.sh).
/// A web specimen with no entry here is one the iPhone hasn't built yet.
@MainActor
public enum ComponentGallery {
    public struct Specimen: Identifiable {
        public let id: String
        public let view: AnyView
        /// The width it's laid out in: the gallery column, or the whole screen for a bar fixed to its edge.
        public var width: CGFloat = ComponentGallery.width
    }

    /// The width the web lays specimens out in: a 390pt phone less the gallery's 16pt margins.
    public nonisolated static let width: CGFloat = 358

    /// The web gallery's page colour, behind each specimen.
    public static func background(dark: Bool) -> Color { Palette.appBackground.color(dark: dark) }

    public static var specimens: [Specimen] {
        var list: [Specimen] = []
        // Held still, as the web's gallery is captured with animations off.
        func add(_ id: String, width: CGFloat = ComponentGallery.width, @ViewBuilder _ view: () -> some View) {
            // At its own height, as a web block's height follows its content.
            list.append(Specimen(id: id, view: AnyView(view().fixedSize(horizontal: false, vertical: true).environment(\.fgStill, true)),
                                 width: width))
        }

        // The five main variants at the three main sizes; the others below, with the web's own text.
        for variant in [FGButtonStyle.Variant.primary, .secondary, .success, .danger, .ghost] {
            for size in [FGButtonStyle.Size.sm, .md, .lg] {
                add("button.\(variant.rawValue).\(size.rawValue)") { Button("Save") {}.buttonStyle(.fg(variant, size: size)) }
            }
        }
        add("button.secondary.xs") { Button("Copy") {}.buttonStyle(.fg(.secondary, size: .xs)) }
        add("button.link.sm") { Button("View plan") {}.buttonStyle(.fg(.link, size: .sm)) }
        add("button.dangerOutline.sm") { Button("Remove") {}.buttonStyle(.fg(.dangerOutline, size: .sm)) }
        add("button.chip.sm") { Button("Last 90 days") {}.buttonStyle(.fg(.chip, size: .sm)) }
        add("button.chip.sm.active") { Button("Last 90 days") {}.buttonStyle(.fg(.chip, size: .sm, active: true)) }
        add("button.primary.md.disabled") { Button("Save") {}.buttonStyle(.fg()).disabled(true) }
        add("button.secondary.md.fullWidth") { Button("Save") {}.buttonStyle(.fg(.secondary, fullWidth: true)) }

        for variant in FGBadge.Variant.allCases {
            for size in FGBadge.Size.allCases { add("badge.\(variant.rawValue).\(size.rawValue)") { FGBadge("Label", variant: variant, size: size) } }
        }
        add("badge.neutral.md.square") { FGBadge("Label", pill: false) }

        for variant in FGIconButtonStyle.Variant.allCases {
            for size in FGIconButtonStyle.Size.allCases {
                add("iconButton.\(variant.rawValue).\(size.rawValue)") {
                    Button {} label: { FGIcon(WebIcons.close) }.buttonStyle(.fgIcon(variant, size: size)).accessibilityLabel("Close")
                }
            }
        }
        add("closeButton.md") { Button {} label: { FGIcon(WebIcons.close, size: 18) }.buttonStyle(.fgIcon(.danger)).accessibilityLabel("Close") }
        add("removeButton.sm") { Button {} label: { FGIcon(WebIcons.close, size: 14) }.buttonStyle(.fgIcon(.danger, size: .sm)).accessibilityLabel("Remove") }

        for variant in FGHeaderButtonStyle.Variant.allCases {
            add("headerButton.\(variant.rawValue)") { Button("Options") {}.buttonStyle(.fgHeader(variant)) }
        }

        add("switch.on") { Toggle("On", isOn: .constant(true)).toggleStyle(.fgSwitch).labelsHidden() }
        add("switch.off") { Toggle("Off", isOn: .constant(false)).toggleStyle(.fgSwitch).labelsHidden() }
        add("switch.disabled") { Toggle("Disabled", isOn: .constant(true)).toggleStyle(.fgSwitch).labelsHidden().disabled(true) }
        add("checkbox.checked") { Toggle("Completed", isOn: .constant(true)).toggleStyle(.fgCheckbox).frame(maxWidth: .infinity, alignment: .leading) }
        add("checkbox.unchecked") { Toggle("Completed", isOn: .constant(false)).toggleStyle(.fgCheckbox).frame(maxWidth: .infinity, alignment: .leading) }
        add("checkbox.disabled") { Toggle("Completed", isOn: .constant(true)).toggleStyle(.fgCheckbox).disabled(true).frame(maxWidth: .infinity, alignment: .leading) }

        add("input.default") { FGTextField("Name", text: .constant("Scales")) }
        add("input.placeholder") { FGTextField("Name", text: .constant(""), placeholder: "Goal name") }
        add("input.error") { FGTextField("Name", text: .constant(""), error: "A name is required") }
        add("input.disabled") { FGTextField("Name", text: .constant("Scales")).disabled(true) }
        add("input.sm") { FGTextField("Value", text: .constant("120"), size: .sm) }
        add("input.bare") { FGTextField(text: .constant(""), placeholder: "Search…", size: .bare) }

        let tabs: [(value: String, label: String)] = [("goals", "Goals"), ("sessions", "Sessions"), ("notes", "Notes")]
        for size in FGToggleTabs<String>.Size.allCases {
            add("toggleTabs.\(size.rawValue)") { FGToggleTabs(items: tabs, selection: .constant("goals"), size: size) }
        }

        for level in 1...6 { add("heading.h\(level)") { FGHeading("Heading", level: level).frame(maxWidth: .infinity, alignment: .leading) } }
        for size in FGText.Size.allCases { add("text.\(size.rawValue)") { FGText("Body text", size: size).frame(maxWidth: .infinity, alignment: .leading) } }
        for tone in FGText.Tone.allCases where tone != .primary {
            add("text.md.\(tone.rawValue)") { FGText("Body text", tone: tone).frame(maxWidth: .infinity, alignment: .leading) }
        }
        for weight in FGText.Weight.allCases where weight != .normal {
            add("text.md.\(weight.rawValue)") { FGText("Body text", weight: weight).frame(maxWidth: .infinity, alignment: .leading) }
        }

        for padding in FGCard<EmptyView>.Padding.allCases {
            add("card.\(padding.rawValue)") { FGCard(padding: padding) { Text("Card content").specText(ComponentSpecs.cardMd.root) } }
        }
        add("selectableCard.selected") { FGSelectableCard(selected: true, action: {}) { Text("Morning practice") } }
        add("selectableCard.unselected") { FGSelectableCard(selected: false, action: {}) { Text("Morning practice") } }
        add("emptyState") { FGEmptyState(title: "No sessions yet", description: "Start one to see it here.", actionLabel: "Start session", action: {}) }
        add("emptyState.compact") { FGEmptyState(title: "No notes", compact: true) }

        let icons: [(String, LineIcon)] = [("check", WebIcons.check), ("chevron", WebIcons.chevron), ("close", WebIcons.close),
                                           ("createNote", WebIcons.createNote), ("edit", WebIcons.edit), ("expand", WebIcons.expand),
                                           ("link", WebIcons.link), ("plus", WebIcons.plus), ("trash", WebIcons.trash),
                                           ("completionCheck", WebIcons.completionCheck)]
        for (name, icon) in icons { add("icon.\(name)") { FGIcon(icon).foregroundStyle(Palette.textPrimary) } }
        for shape in ["circle", "square", "triangle", "diamond", "hexagon", "star", "twelve-point-star", "check"] {
            add("goalIcon.\(shape)") { GallerySampleGoalIcon(shape: shape) }
        }
        add("goalIcon.smart") { GallerySampleGoalIcon(shape: "circle", smart: true) }

        for size in FGSpinner.Size.allCases { add("spinner.\(size.rawValue)") { FGSpinner(size: size).foregroundStyle(Palette.textPrimary) } }
        for variant in FGLoadingState.Variant.allCases { add("loadingState.\(variant.rawValue)") { FGLoadingState(variant: variant, delay: .zero) } }
        add("statusState") { FGStatusState(title: "Offline", description: "Changes will sync later.", actionLabel: "Retry", action: {}) }
        add("modalBody") { FGModalBody { Text("Modal body content") } }
        for alignment in FGModalFooter<EmptyView>.Alignment.allCases {
            add("modalFooter.\(alignment.rawValue)") {
                FGModalFooter(alignment: alignment) {
                    Button("Cancel") {}.buttonStyle(.fg(.secondary))
                    Button("Save") {}.buttonStyle(.fg())
                }
            }
        }
        for variant in ["elevated", "subtle"] {
            add("panelFooter.\(variant)") { FGPanelFooter(variant: variant) { Button("Add") {}.buttonStyle(.fg(.secondary)) } }
        }
        add("stepContainer") { FGStepContainer { Text("Step content") } }
        add("metaField") { FGMetaField(label: "Started", value: "9:30 AM") }
        add("sectionHeader") { FGSectionHeader(title: "Activities", meta: "4 items") { Button("Edit") {}.buttonStyle(.fgHeader()) } }
        add("select.default") { FGSelect(label: "Level", options: [("a", "Short term goal")], selection: .constant("a")) }
        add("select.sm") { FGSelect(label: "Sort", options: [("a", "Newest")], selection: .constant("a"), size: .sm) }
        add("textArea.default") { FGTextField("Notes", text: .constant("Practise slowly."), axis: .vertical) }

        add("deleteButton") { Button("Delete") {}.buttonStyle(.fgDelete) }
        add("addItemButton") { Button("+ Add activity") {}.buttonStyle(.fgAddItem) }
        add("cardCornerAction") { Button {} label: { FGIcon(WebIcons.close, size: 14) }.buttonStyle(.fgCornerAction).accessibilityLabel("Remove") }
        add("sidePaneHeaderButton.secondary") { Button("Done") {}.buttonStyle(.fgSidePane()) }
        add("sidePaneHeaderButton.primary") { Button("Done") {}.buttonStyle(.fgSidePane(primary: true)) }
        for expanded in [false, true] {
            add("disclosureButton.\(expanded ? "expanded" : "collapsed")") {
                Button {} label: { FGIcon(WebIcons.chevron, rotation: .degrees(expanded ? 180 : 0)) }
                    .buttonStyle(.fgIcon(.ghost, size: .sm)).accessibilityLabel("Details")
            }
        }
        add("templateTypePill.quick") { FGBadge("Quick Session") }
        add("templateTypePill.normal") { FGBadge("Normal Session") }

        add("completionCheck.done") { CompletionCheckBadge(checked: true) }
        add("completionCheck.empty") { CompletionCheckBadge(checked: false) }
        add("completionCheck.inProgress") { CompletionCheckBadge(checked: false, inProgress: true) }
        add("completionCheck.paused") { CompletionCheckBadge(checked: false, paused: true) }
        for size in TemplateNameBadge.Size.allCases {
            add("templateNameBadge.\(size.rawValue)") { TemplateNameBadge(name: "Morning practice", color: "#4f9cf9", size: size) }
        }
        add("icon.info") { FGIcon(WebIcons.info).foregroundStyle(Palette.textPrimary) }
        add("animatedGoalIcon") { GallerySampleGoalIcon(shape: "circle") }
        add("sidePaneHeader") { FGSidePaneHeader(title: "Filters", subtitle: "12 sessions") { Button("Done") {}.buttonStyle(.fgSidePane()) } }
        add("pageHeader") { FGPageHeader(title: "Sessions") { Button("Filter") {}.buttonStyle(.fgHeader()) } }
        add("mobilePageFooter", width: 390) { FGMobilePageFooter(label: "Options", expanded: false, action: {}) }
        add("sheetHandle") { FGSheetHandle() }
        for tone in ["info", "success", "error"] {
            add("actionToast.\(tone)") { FGActionToast(message: "Session saved", actionLabel: "Undo", action: {}, dismiss: {}) }
        }
        add("smartBadge.all") { FGSmartBadge(met: [true, true, true, true, true], color: "#4f9cf9") }
        add("smartBadge.partial") { FGSmartBadge(met: [true, true, false, false, true], color: "#4f9cf9") }
        add("goalNameBadge") { FGGoalNameBadge(name: "Play a full piece", color: "#4f9cf9", shape: "circle") }
        add("tagChipPicker") {
            FGTagChipPicker(tags: [.init(id: "tag-b", name: "Speed"), .init(id: "tag-a", name: "Technique", color: "#4f9cf9")],
                            selection: .constant(["tag-a"]))
        }
        add("radio.checked") { Toggle("Daily", isOn: .constant(true)).toggleStyle(.fgRadio) }
        add("radio.unchecked") { Toggle("Weekly", isOn: .constant(false)).toggleStyle(.fgRadio) }
        add("linkify") { FGLinkText("See https://fractalgoals.com for more") }
        add("programName") { FGProgramName(name: "Spring program", color: "#4f9cf9") }
        add("filterPickerField") { FilterPickerField(title: "Activities", chooseLabel: "Choose", count: 2, choose: {}) }
        add("panningText") { FGPanningText("Morning practice: scales and arpeggios") }
        add("icon.completionPause") {
            CompletionCheckBadge.PauseMark().fill(Palette.textPrimary)
                .frame(width: ComponentSpecs.iconCompletionPause.root.width, height: ComponentSpecs.iconCompletionPause.root.height)
        }
        add("animatedGoalIcon.illusion") { GallerySampleGoalIcon(shape: "penrose-triangle") }
        for presentation in FGModalPresentation.allCases {
            let spec = ComponentSpecs.named("modal.\(presentation.rawValue)").root
            add("modal.\(presentation.rawValue)", width: spec.width) {
                FGModalPanel(presentation: presentation) {
                    WebModal(title: "Edit goal", primary: "Save") { Text("Modal body content").specText(ComponentSpecs.modalBody.root) }
                }
                .frame(height: presentation == .fullscreen ? spec.height : nil, alignment: .top)
            }
        }
        // The backdrop with its card modal centred on it, as the web's backdrop holds the dialog.
        add("modalBackdrop", width: 390) {
            ZStack {
                Rectangle().fill(ComponentSpecs.modalBackdrop.root.background)
                FGModalPanel {
                    WebModal(title: "Edit goal", primary: "Save") { Text("Modal body content").specText(ComponentSpecs.modalBody.root) }
                }
                .padding(ComponentSpecs.modalBackdrop.root.padding.top)
            }
            .frame(height: ComponentSpecs.modalBackdrop.root.height)
        }
        add("dropdownMenu") {
            FGDropdownMenu {
                FGDropdownMenuItem("Edit", first: true) {}
                FGDropdownMenuItem("Duplicate") {}
                FGDropdownMenuItem("Delete", danger: true) {}
            }
            .fixedSize()
        }
        add("responsiveSidePane", width: 390) {
            FGSheetPanel { Text("Filters").padding(16).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(height: ComponentSpecs.responsiveSidePane.root.height)
        }
        // Composites (step F).
        for status in [ProgramCalendarModel.Status.complete, .missed, .rest, .scheduled] {
            for size in [ProgramStatusMark.Size.sm, .md] {
                add("programDayStatusMark.\(status.rawValue).\(size == .sm ? "sm" : "md")") { ProgramStatusMark(status: status, size: size) }
            }
        }
        add("settingsSection") {
            SettingsSection(title: "Regional", description: "Dates and times follow this timezone.") {
                SettingsRow(label: "Use this device's timezone", description: "Dates follow America/Toronto.", first: true) {
                    // As Settings builds it: a SettingsSwitch keeps its place beside the label at phone width.
                    SettingsSwitch(isOn: .constant(true), label: "Use this device's timezone")
                }
            }
        }
        add("stepHeader") { FGStepHeader(number: 1, title: "Choose a template", subtitle: "Start from a plan, or log a quick session.") }
        add("activitySummaryRail.compact") { SummaryRail(rows: [.init(label: "Sets", value: "3"), .init(label: "Best", value: "170 bpm")]) }
        add("activityTagBadges") {
            TagBadges(tags: [["id": "tag-a", "name": "Technique", "color": "#4f9cf9"], ["id": "tag-b", "name": "Speed"]])
        }
        let sampleGoals: [JSONValue] = [
            ["id": "g-root", "name": "Play jazz guitar", "type": "UltimateGoal"],
            ["id": "g-child", "name": "Learn Blue Bossa", "type": "ShortTermGoal", "parent_id": "g-root"],
        ]
        let sampleRows = FGGoalHierarchy<EmptyView>.rows(from: [
            (goal: sampleGoals[0], depth: 0),
            (goal: sampleGoals[1], depth: 1),
        ])
        let sampleLevels = GoalLevels(levels: GoalLevels.fallback)
        for (name, variant) in [("filter", FGGoalPickerPanel.Variant.filter), ("associate", .associate), ("single", .single)] {
            add("goalPicker.\(name)") {
                FGGoalPickerPanel(
                    variant: variant,
                    rows: sampleRows,
                    levels: sampleLevels,
                    selected: .constant(["g-child"])
                )
            }
        }
        return list
    }
}

/// The gallery's goal icon: the web specimen's blue on the card colour.
private struct GallerySampleGoalIcon: View {
    let shape: String
    var smart = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GoalIcon(shape: shape, color: Color(hex: "#4f9cf9"), secondaryColor: Palette.card.color(dark: scheme == .dark), isSmart: smart, size: 24)
    }
}

/// Every native specimen, for looking through by eye.
public struct ComponentGalleryView: View {
    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(ComponentGallery.specimens) { specimen in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(specimen.id).font(.system(size: 11, design: .monospaced)).foregroundStyle(Palette.textMuted)
                        specimen.view.frame(width: ComponentGallery.width, alignment: .leading)
                    }
                }
            }
            .padding(16)
        }
        .background(Palette.appBackground)
    }
}
