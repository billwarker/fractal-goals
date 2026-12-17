import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/CreateSessionTemplate.jsx (Manage Session Templates) at phone width: Sort and + Create Template
/// in the header row; the template cards, then "Archived templates" folded away.
struct TemplatesView: View {
    @State var model: TemplatesModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var building: Building?
    @State private var deleting: JSONValue?
    @State private var showArchived = false
    @State private var failure: String?

    struct Building: Identifiable {
        let template: JSONValue?
        let copy: Bool
        var id: String { "\(template?["id"]?.string ?? "new")\(copy ? ":copy" : "")" }
    }

    var body: some View {
        let sections = model.sections
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: nil, path: $path)
            toolbar.hiddenPageHeading("Manage Session Templates")
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                    if let failure { Text(failure).font(Metric.font("sm")).foregroundStyle(Palette.danger) }
                    if !model.loaded {
                        // LoadingState (variant page), inside the grid: the toolbar and the paper stay drawn.
                        FGLoadingState(label: "Loading templates…", variant: .page)
                    } else if model.templates.isEmpty {
                        VStack(spacing: Metric.spacing("lg")) {
                            Text("No session templates created yet").font(Metric.font("lg")).foregroundStyle(Palette.textMuted)
                            HeaderButton(title: "+ Create Your First Template", variant: .primary) { building = Building(template: nil, copy: false) }
                        }
                        .frame(maxWidth: .infinity).padding(40)
                    } else {
                        ForEach(sections.active, id: \.self) { template in card(template) }
                        if !sections.archived.isEmpty {
                            Button { showArchived.toggle() } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: showArchived ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .semibold))
                                    Text("Archived templates (\(sections.archived.count))").font(Metric.font("md", weight: .medium))
                                }
                                .foregroundStyle(Palette.textSecondary)
                            }
                            .buttonStyle(.plain)
                            if showArchived { ForEach(sections.archived, id: \.self) { template in card(template) } }
                        }
                    }
                }
                .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Metric.spacing("md"))
            }
            .gridPaper()
            .refreshable { await model.refresh() }
        }
        .background(Palette.appBackground)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        // TemplateBuilderModal.module.css .builderModal: min(92vw, 1040px) by min(86vh, 920px).
        .fgModal(item: $building, widthShare: 0.92, maxHeightShare: 0.86) { build in TemplateBuilderSheet(model: model, template: build.copy ? nil : build.template, seed: build.template, copy: build.copy) }
        // The web's DeleteConfirmModal, not a system alert.
        .fgModal(isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            if let template = deleting {
                DeleteConfirmView(title: "Delete Template",
                                  message: "Are you sure you want to delete \"\(template["name"]?.string ?? "")\"? This action cannot be undone.") {
                    run { try await model.delete(template) }
                    return true
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: Metric.spacing("md")) {
            if !model.templates.isEmpty {
                Text("Sort").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                SettingsSelect(options: TemplatesModel.sorts.map { ($0.value, $0.label) }, value: $model.sort, size: .compact)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Sort")
            }
            Spacer(minLength: 0)
            HeaderButton(title: "+ Create Template", variant: .primary) { building = Building(template: nil, copy: false) }
        }
        .padding(.horizontal, Metric.spacing("md"))
        .padding(.vertical, Metric.spacing("md"))
        .background(Palette.appBackground)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    /// TemplateCard: the name badge, Archived and Active Program pills, description, average length,
    /// sections and activities, the first four section names; Duplicate, Archive or Reactivate, Delete.
    private func card(_ template: JSONValue) -> some View {
        let data = template["template_data"]
        let sections = data?["sections"]?.array ?? []
        let activityCount = sections.reduce(0) { sum, section in
            sum + ((section["items"]?.array ?? section["activities"]?.array ?? section["exercises"]?.array ?? [])
                .filter { $0["type"]?.string != "rest" }.count)
        }
        let stats = template["stats"]
        let samples = Int(stats?["sample_count"]?.number ?? stats?["session_count"]?.number ?? 0)
        let average = samples > 1 ? CatalogueFormat.averageDuration(stats?["average_duration_seconds"]?.number) : nil
        let archived = template["is_archived"]?.bool == true
        return VStack(alignment: .leading, spacing: 10) {
            TemplateNameBadge(name: template["name"]?.string ?? "", color: data?["template_color"]?.string ?? TemplateDraft.defaultColor, size: .md)
                // VoiceOver opens the template by its name; the card's buttons keep their own actions.
                .accessibilityAction(.default) { building = Building(template: template, copy: false) }
            if archived || template["is_used_in_active_program"]?.bool == true {
                HStack(spacing: 6) {
                    if archived { pill("Archived", color: Palette.textMuted) }
                    if template["is_used_in_active_program"]?.bool == true { pill("Active Program", color: Palette.success) }
                }
            }
            if let description = template["description"]?.string, !description.isEmpty {
                Text(description).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
            }
            FlowLayout(spacing: 14, lineSpacing: 6) {
                if let average {
                    HStack(spacing: 5) {
                        Image(systemName: "clock").font(.system(size: 12)).foregroundStyle(Palette.brand)
                        Text("Avg \(average)").foregroundStyle(Palette.textSecondary)
                        Text("(\(samples))").foregroundStyle(Palette.textMuted)
                    }
                }
                HStack(spacing: 5) {
                    Text("§").foregroundStyle(Palette.success)
                    Text("\(sections.count) section\(sections.count == 1 ? "" : "s")").foregroundStyle(Palette.textSecondary)
                }
                HStack(spacing: 5) {
                    Text("◆").font(.system(size: 9)).foregroundStyle(ThemeColor("color-mode-sets"))
                    Text("\(activityCount) activit\(activityCount == 1 ? "y" : "ies")").foregroundStyle(Palette.textSecondary)
                }
            }
            .font(Metric.font("sm"))
            if !sections.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(Array(sections.prefix(4).enumerated()), id: \.offset) { _, section in
                        Text(section["name"]?.string ?? "").font(Metric.font("2xs")).foregroundStyle(Palette.textPrimary)
                            .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, Metric.spacing("xs"))
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    if sections.count > 4 {
                        Text("+\(sections.count - 4) more").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                    }
                }
            }
            Rectangle().fill(Palette.border).frame(height: 1)
            HStack(spacing: Metric.spacing("sm")) {
                Spacer(minLength: 0)
                CardIconAction(icon: WebIcons.copy, label: "Duplicate") { building = Building(template: template, copy: true) }
                CardIconAction(icon: archived ? WebIcons.archiveRestore : WebIcons.archive, label: archived ? "Reactivate" : "Archive") {
                    run { try await model.setArchived(template, !archived); Haptics.action() }
                }
                CardIconAction(icon: WebIcons.trash, label: "Delete") { deleting = template }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .contentShape(Rectangle())
        // Tapping the card opens it; VoiceOver opens it from its name badge.
        .onTapGesture { building = Building(template: template, copy: false) }
    }

    private func pill(_ text: String, color: ThemeColor) -> some View {
        Text(text).font(Metric.font("xs", weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, Metric.spacing("xs"))
            .background(color.opacity(0.12), in: Capsule())
            .overlay(Capsule().strokeBorder(color.opacity(0.5), lineWidth: 1))
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { failure = nil; try await action() } catch { failure = OnlineAction.message(error) } }
    }
}

/// TemplateBuilderModal: name, description, colour with its badge preview, total duration; sections
/// (name, minutes, the group the add-activity picker opens in) each with its activities and circuits.
struct TemplateBuilderSheet: View {
    let model: TemplatesModel
    let template: JSONValue?
    let seed: JSONValue?
    let copy: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var draft = TemplateDraft()
    @State private var sectionEditor: SectionEditor?
    @State private var addingTo: Int?
    @State private var openPlans: Set<String> = []
    @State private var creatingCircuitForSection: Int?
    /// The circuit being copied into a new one (openCircuitBuilder('copy', …)); nil to start from scratch.
    @State private var circuitCopySource: JSONValue?
    @State private var error: String?
    @State private var working = false
    @Environment(AppModel.self) private var app

    struct SectionEditor: Identifiable {
        var index: Int?
        var name = ""
        var minutes = "10"
        var groupId = ""
        var id: String { "\(index ?? -1)" }
    }

    static let colors = ["#4A90E2", "#2ECC71", "#E67E22", "#E74C3C", "#9B59B6", "#1ABC9C", "#F1C40F", "#34495E"]

    var body: some View {
        // ModalFooter sits outside the scrolling body on the web: Cancel and Update stay in reach however long it is.
        WebModal(title: template == nil ? "Create Template" : "Edit Template", primary: template == nil ? "Save Template" : "Update Template",
                 primaryVariant: .success, working: working, error: error, usesModalBody: false, pinFooter: true, primaryAction: save) {
            VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            ModalField(label: "Template Name") { WebTextField(placeholder: "e.g., Morning Guitar Practice", text: $draft.name) }
            ModalField(label: "Description") { WebTextField(placeholder: "Describe this practice template...", text: $draft.description, multiline: true) }
            ModalField(label: "Template Color") {
                HStack(spacing: Metric.spacing("md")) {
                    ColorPicker("Template Color", selection: Binding(get: { Color(hex: draft.color) }, set: { if let hex = $0.hexString { draft.color = hex } }), supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: TemplateWeb.colorWidth, height: TemplateWeb.colorHeight)
                        .accessibilityLabel("Template Color")
                    FGText(draft.color.uppercased(), size: .sm, tone: .secondary)
                }
            }
            ModalField(label: "Preview") {
                TemplateNameBadge(name: draft.name.isEmpty ? "Template Name" : draft.name, color: draft.color, size: .md)
            }
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                Text("Total Duration: ").font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                    + Text("\(draft.totalMinutes) minutes").font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Button("+ Add Section") { sectionEditor = SectionEditor() }
                    .buttonStyle(.fg(.primary, fullWidth: true, minHeight: TemplateWeb.actionHeight))
            }
            .padding(Metric.spacing("lg"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: TemplateWeb.hairline))
            Text("Sections").font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if draft.sections.isEmpty {
                Text("No sections yet. Click \"Add Section\" to start building your template.").font(Metric.font("sm"))
                    .foregroundStyle(Palette.textMuted).frame(maxWidth: .infinity).padding(20)
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            ForEach(Array(draft.sections.indices), id: \.self) { index in section(index) }
            }
        }
        .onAppear { if let seed { draft = TemplateDraft(seed, copy: copy) } }
        .fgModal(item: $sectionEditor) { editor in sectionSheet(editor) }
        .fgModal(isPresented: Binding(get: { creatingCircuitForSection != nil }, set: { if !$0 { creatingCircuitForSection = nil } })) {
            let actModel = ActivitiesModel(app: app, rootId: model.rootId)
            // saveCircuitDefinition: the new circuit joins the section the picker was opened from.
            CircuitBuilderSheet(model: actModel, circuit: circuitCopySource, copy: circuitCopySource != nil, onCreated: { created in
                if let created, created["id"]?.string != nil, let index = creatingCircuitForSection {
                    draft.add(Self.circuitEntry(created), toSection: index)
                    Haptics.add()
                }
                creatingCircuitForSection = nil
                circuitCopySource = nil
                Task { await model.circuits.load() }
            })
            .task { await actModel.observe() }
        }
        // Shared FGActivityPickerModal (same multi-select modal + footer as Sessions): pick one or more
        // activities (or a circuit) and apply them to the section.
        .fgModal(isPresented: Binding(get: { addingTo != nil }, set: { if !$0 { addingTo = nil } }),
                 presentation: .card, maxHeightShare: FGActivityPickerModal.maxHeightShare) {
            if let index = addingTo, draft.sections.indices.contains(index) {
                FGActivityPickerModal(
                    activities: model.activities,
                    groups: model.groups,
                    circuits: model.circuitList,
                    initial: [],
                    apply: { ids in
                        let byId = Dictionary(model.activities.compactMap { a in a["id"]?.string.map { ($0, a) } }, uniquingKeysWith: { a, _ in a })
                        for id in ids {
                            if let activity = byId[id] { draft.add(activity, toSection: index) }
                        }
                        if !ids.isEmpty { Haptics.add() }
                    },
                    close: { addingTo = nil },
                    title: "Add Activity",
                    allowGroupSelection: true,
                    groupSelectionLabel: "Select all",
                    groupSelectedLabel: "All selected",
                    showTypeToggle: true,
                    onSelectCircuit: { circuit in
                        draft.add(Self.circuitEntry(circuit), toSection: index)
                        Haptics.add()
                    },
                    onCreateCircuit: {
                        addingTo = nil
                        circuitCopySource = nil
                        creatingCircuitForSection = index
                    },
                    onCopyCircuit: { source in
                        addingTo = nil
                        circuitCopySource = source
                        creatingCircuitForSection = index
                    },
                    initialBrowseGroupId: draft.sections[index].fields["default_activity_group_id"]?.string
                )
            }
        }
    }

    /// buildTemplateActivityCatalogue: circuits listed beside activities.
    static func circuitEntry(_ circuit: JSONValue) -> JSONValue {
        var object = circuit.object ?? [:]
        object["circuit_definition_id"] = circuit["id"]
        object["id"] = .string("circuit:\(circuit["id"]?.string ?? "")")
        object["name"] = .string("\(circuit["name"]?.string ?? "Circuit") (Circuit)")
        return .object(object)
    }

    private func section(_ index: Int) -> some View {
        let section = draft.sections[index]
        let groupLabel = section.fields["default_activity_group_id"]?.string.flatMap { id in model.groups.first { $0["id"]?.string == id }?["name"]?.string }
        // .sectionHeader: name + compact icon controls on row 1, duration + item count subheading row beneath.
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                HStack(alignment: .center, spacing: Metric.spacing("sm")) {
                    FGText(section.name, size: .base, weight: .semibold)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: Metric.spacing("xs")) {
                        Button { sectionEditor = SectionEditor(index: index, name: section.name, minutes: String(section.minutes),
                                                               groupId: section.fields["default_activity_group_id"]?.string ?? "") } label: {
                            FGIcon(WebIcons.editPencil, size: TemplateWeb.sectionActionIcon)
                        }
                        .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: TemplateWeb.sectionActionSize)).accessibilityLabel("Edit section \(section.name)")
                        // The web's ↑ and ↓: DM Sans has no arrows, so the browser draws them in the system font.
                        Button { draft.moveSection(index, up: true); Haptics.tick() } label: { Text("↑").font(.system(size: TemplateWeb.sectionActionArrow, weight: .medium)) }
                            .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: TemplateWeb.sectionActionSize)).disabled(index == 0).accessibilityLabel("Move section \(section.name) up")
                        Button { draft.moveSection(index, up: false); Haptics.tick() } label: { Text("↓").font(.system(size: TemplateWeb.sectionActionArrow, weight: .medium)) }
                            .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: TemplateWeb.sectionActionSize)).disabled(index == draft.sections.count - 1).accessibilityLabel("Move section \(section.name) down")
                        Button { draft.sections.remove(at: index); Haptics.remove() } label: { FGIcon(WebIcons.trash, size: TemplateWeb.sectionActionIcon) }
                            .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: TemplateWeb.sectionActionSize)).accessibilityLabel("Remove section")
                    }
                }
                HStack(spacing: Metric.spacing("sm")) {
                    // .sectionDurationLabel
                    FGText("\(section.minutes) min", size: .xs, tone: .secondary)
                        .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("sm"))
                        .background(ThemeColor("color-bg-secondary"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: TemplateWeb.hairline))
                    FGText("\(section.items.count) item\(section.items.count == 1 ? "" : "s")", size: .sm, tone: .muted)
                }
                if let groupLabel { FGText("Opens in \(groupLabel)", size: .sm, tone: .muted) }
            }
            .padding(.horizontal, Metric.spacing("sm"))
            VStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(section.items.enumerated()), id: \.offset) { itemIndex, item in
                    itemRow(item, section: index, at: itemIndex, count: section.items.count)
                }
                Button { addingTo = index } label: {
                    FGText("+ Add Activity", size: .xs, tone: .muted)
                        .padding(.vertical, Metric.spacing("sm"))
                        .padding(.horizontal, TemplateWeb.addPromptPadX)
                        .frame(maxWidth: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: TemplateWeb.hairline, dash: [4, 3])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .padding(.horizontal, Metric.spacing("sm"))
            }
            .padding(.top, TemplateWeb.activitiesListTop)
        }
        // .sectionCard (structural levels share edges on phones, matching SessionSectionView).
        .padding(.vertical, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeColor("color-bg-surface"), in: RoundedRectangle(cornerRadius: TemplateWeb.sectionRadius))
        .overlay(RoundedRectangle(cornerRadius: TemplateWeb.sectionRadius).strokeBorder(Palette.border, lineWidth: TemplateWeb.hairline))
    }

    private func itemName(_ item: JSONValue) -> String {
        if item["type"]?.string == "circuit" {
            return model.circuitList.first { $0["id"]?.string == item["circuit_definition_id"]?.string }?["name"]?.string ?? "Archived circuit"
        }
        if let name = item["name"]?.string { return name }
        return model.activities.first { $0["id"]?.string == item["activity_definition_id"]?.string }?["name"]?.string ?? "Activity"
    }

    private func itemRow(_ item: JSONValue, section index: Int, at itemIndex: Int, count: Int) -> some View {
        let isCircuit = item["type"]?.string == "circuit"
        let definition = !isCircuit
            ? (item["activity_definition_id"]?.string ?? item["activity_id"]?.string).flatMap { id in model.activities.first { $0["id"]?.string == id } }
            : nil
        let circuit = isCircuit
            ? item["circuit_definition_id"]?.string.flatMap { id in model.circuitList.first { $0["id"]?.string == id } }
            : nil
        let name = itemName(item)
        let plan: JSONValue? = item["prescription"].nonNull
        let planKey = item["item_key"]?.string ?? "\(index):\(itemIndex)"
        let isPlanOpen = openPlans.contains(planKey)
        let planSummary = Prescription.summary(plan)
        let itemTagIds = (plan?["tags"]?.array ?? []).compactMap(\.string)
        let upDisabled = itemIndex == 0
        let downDisabled = itemIndex == count - 1
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                    VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                        FGText(name, size: .sm, weight: .medium)
                        FGText(isCircuit ? "Circuit" : "Activity", size: .xxs, tone: .muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Align Plan + ↑/↓/× on Row 1, directly under section's 28pt action buttons.
                    HStack(spacing: Metric.spacing("xs")) {
                        if definition != nil || circuit != nil {
                            Button {
                                if isPlanOpen { openPlans.remove(planKey) } else { openPlans.insert(planKey) }
                            } label: {
                                FGText(planSummary.isEmpty ? "Plan" : planSummary, size: .xs, tone: isPlanOpen ? .brand : .primary, weight: .medium)
                                    .padding(.horizontal, Metric.spacing("sm"))
                                    .frame(height: TemplateWeb.sectionActionSize)
                                    .background(isPlanOpen ? AnyShapeStyle(ColorMix("color-brand-primary", TemplateWeb.planActiveTint, "color-bg-surface"))
                                                : AnyShapeStyle(ThemeColor("color-bg-surface")),
                                                in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                                        .strokeBorder(isPlanOpen ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.border), lineWidth: TemplateWeb.hairline))
                            }
                            .buttonStyle(BareButtonStyle())
                            .fixedSize(horizontal: true, vertical: false)
                        }
                        Button { draft.moveItem(section: index, item: itemIndex, up: true); Haptics.tick() } label: {
                            FGText("↑", size: .xs, tone: .secondary)
                                .frame(width: TemplateWeb.sectionActionSize, height: TemplateWeb.sectionActionSize)
                                .background(upDisabled ? AnyShapeStyle(Color.clear) : AnyShapeStyle(ThemeColor("color-bg-surface")),
                                            in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                                    .strokeBorder(upDisabled ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Palette.border), lineWidth: TemplateWeb.hairline))
                                .opacity(upDisabled ? TemplateWeb.miniMoveDisabledOpacity : 1)
                        }
                        .buttonStyle(BareButtonStyle()).disabled(upDisabled).accessibilityLabel("Move \(name) up")
                        Button { draft.moveItem(section: index, item: itemIndex, up: false); Haptics.tick() } label: {
                            FGText("↓", size: .xs, tone: .secondary)
                                .frame(width: TemplateWeb.sectionActionSize, height: TemplateWeb.sectionActionSize)
                                .background(downDisabled ? AnyShapeStyle(Color.clear) : AnyShapeStyle(ThemeColor("color-bg-surface")),
                                            in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                                    .strokeBorder(downDisabled ? AnyShapeStyle(Color.clear) : AnyShapeStyle(Palette.border), lineWidth: TemplateWeb.hairline))
                                .opacity(downDisabled ? TemplateWeb.miniMoveDisabledOpacity : 1)
                        }
                        .buttonStyle(BareButtonStyle()).disabled(downDisabled).accessibilityLabel("Move \(name) down")
                        Button { draft.sections[index].items.remove(at: itemIndex); Haptics.remove() } label: {
                            FGIcon(WebIcons.close, size: TemplateWeb.itemRemoveIcon)
                        }
                        .buttonStyle(.fgIcon(.ghost, size: .sm, dimension: TemplateWeb.sectionActionSize))
                        .accessibilityLabel("Remove activity")
                    }
                }
                if (definition != nil || circuit != nil) && (isPlanOpen || !itemTagIds.isEmpty) {
                    PlanTagEditor(
                        catalog: model.tagCatalog.value,
                        selectedTagIds: itemTagIds,
                        editable: isPlanOpen
                    ) { nextTags in
                        var obj = draft.sections[index].items[itemIndex].object ?? [:]
                        obj["prescription"] = Prescription.withTags(plan, nextTags) ?? .null
                        draft.sections[index].items[itemIndex] = .object(obj)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.vertical, TemplateWeb.activityItemPadY).padding(.horizontal, Metric.spacing("sm"))
            .background(ThemeColor("color-bg-secondary"))

            if isPlanOpen, definition != nil || circuit != nil {
                PrescriptionInlineEditor(
                    isCircuit: isCircuit,
                    definition: definition,
                    circuit: circuit,
                    activities: model.activities,
                    prescription: plan,
                    tagCatalog: model.tagCatalog.value,
                    readOnly: false,
                    showNoteField: true
                ) { updated in
                    var obj = draft.sections[index].items[itemIndex].object ?? [:]
                    obj["prescription"] = updated ?? .null
                    draft.sections[index].items[itemIndex] = .object(obj)
                }
                .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("xs"))
                .background(Palette.cardAlt)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: TemplateWeb.hairline) }
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: TemplateWeb.hairline) }
            }
        }
    }

    private func sectionSheet(_ editor: SectionEditor) -> some View {
        SectionEditorSheet(editor: editor, groups: model.groups) { result in
            if let index = result.index, draft.sections.indices.contains(index) {
                draft.sections[index].fields["name"] = .string(result.name)
                draft.sections[index].fields["duration_minutes"] = .number(Double(result.minutes))
                draft.sections[index].fields["default_activity_group_id"] = result.groupId.isEmpty ? .null : .string(result.groupId)
            } else {
                draft.sections.append(.init(fields: ["name": .string(result.name), "duration_minutes": .number(Double(result.minutes)),
                                                     "default_activity_group_id": result.groupId.isEmpty ? .null : .string(result.groupId)],
                                            items: []))
                Haptics.add()
            }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        if let problem = draft.problem { error = problem; return }
        working = true
        Task {
            do {
                try await model.save(template: template, name: draft.name.trimmingCharacters(in: .whitespaces), description: draft.description,
                                     data: draft.data)
                Haptics.add()
                dismiss()
            } catch {
                self.error = OnlineAction.message(error)
            }
            working = false
        }
    }
}

/// The builder's section form: name, minutes, and the group "+ Add Activity" opens in.
struct SectionEditorSheet: View {
    struct Result { let index: Int?; let name: String; let minutes: Int; let groupId: String }

    @State var editor: TemplateBuilderSheet.SectionEditor
    let groups: [JSONValue]
    let done: (Result) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?

    var body: some View {
        WebModal(title: editor.index == nil ? "Add Section" : "Edit Section", primary: editor.index == nil ? "Add Section" : "Update Section",
                 error: error, primaryAction: submit) {
            ModalField(label: "Section Name") { WebTextField(placeholder: "e.g., Warm-up", text: $editor.name) }
            ModalField(label: "Duration (minutes)") {
                WebTextField(placeholder: "10", text: $editor.minutes)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            }
            ModalField(label: "Default activity group", hint: "Where \"+ Add Activity\" opens for this section.") {
                SettingsSelect(options: [("", "(None)")] + groups.compactMap { group in group["id"]?.string.map { ($0, group["name"]?.string ?? "") } },
                               value: $editor.groupId, size: .compact)
            }
        }
    }

    private func submit() {
        switch TemplateDraft.sectionDuration(name: editor.name, minutes: editor.minutes) {
        case .failure(let failure): error = failure.message
        case .success(let minutes):
            done(Result(index: editor.index, name: editor.name.trimmingCharacters(in: .whitespaces), minutes: minutes, groupId: editor.groupId))
            dismiss()
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private enum TemplateWeb {
    static let colorWidth: CGFloat = 44 // web: client/src/components/modals/TemplateBuilderModal.module.css .colorInput
    static let colorHeight: CGFloat = 36 // web: client/src/components/modals/TemplateBuilderModal.module.css .colorInput
    static let actionHeight: CGFloat = 44 // web: client/src/components/modals/TemplateBuilderModal.module.css .addSectionBtn
    static let hairline: CGFloat = 1 // web: client/src/components/modals/TemplateBuilderModal.module.css .durationSummary
    static let titleRowGap: CGFloat = 10 // web: client/src/components/modals/TemplateBuilderModal.module.css .sectionTitleRow
    static let sectionRadius: CGFloat = 6 // web: client/src/components/modals/TemplateBuilderModal.module.css .sectionCard
    static let activitiesListTop: CGFloat = 6 // web: client/src/components/modals/TemplateBuilderModal.module.css .activitiesList
    static let activityItemPadY: CGFloat = 10 // web: client/src/components/modals/TemplateBuilderModal.module.css .activityItem
    static let miniMoveDisabledOpacity: Double = 0.3 // web: client/src/components/modals/TemplateBuilderModal.module.css .miniMoveBtn:disabled
    static let itemRemoveIcon: CGFloat = 12 // web: client/src/components/modals/TemplateBuilderModal.jsx CloseIcon
    static let sectionActionSize: CGFloat = 28 // web: client/src/components/modals/TemplateBuilderModal.module.css .sectionActionButton
    static let sectionActionIcon: CGFloat = 13 // web: client/src/components/modals/TemplateBuilderModal.jsx EditPencilIcon/TrashIcon
    static let sectionActionArrow: CGFloat = 12 // web: client/src/components/modals/TemplateBuilderModal.module.css .sectionActionButton (--font-size-xs)
    static let addPromptPadX: CGFloat = 10 // web: client/src/components/modals/TemplateBuilderModal.module.css .addActivityPrompt
    static let planActiveTint: Double = 12 // web: client/src/components/atoms/Button.module.css .secondary[aria-expanded=true]
}
