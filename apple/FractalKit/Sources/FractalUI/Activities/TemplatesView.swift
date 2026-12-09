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
            toolbar
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                    if let failure { Text(failure).font(Metric.font("sm")).foregroundStyle(Palette.danger) }
                    if !model.loaded {
                        Text("Loading templates…").font(Metric.font("md")).foregroundStyle(Palette.textMuted).padding(40)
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
        .task { await model.observe() }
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
                Button("Duplicate") { building = Building(template: template, copy: true) }.buttonStyle(GhostButtonStyle())
                Button(archived ? "Reactivate" : "Archive") { run { try await model.setArchived(template, !archived) } }
                    .buttonStyle(GhostButtonStyle())
                Button("Delete") { deleting = template }.buttonStyle(GhostButtonStyle())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { building = Building(template: template, copy: false) }
        .accessibilityAddTraits(.isButton)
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
    @State private var editingPlan: PlanTarget?
    @State private var creatingCircuitForSection: Int?
    /// The circuit being copied into a new one (openCircuitBuilder('copy', …)); nil to start from scratch.
    @State private var circuitCopySource: JSONValue?
    @State private var error: String?
    @State private var working = false
    @Environment(AppModel.self) private var app

    struct PlanTarget: Identifiable {
        let section: Int
        let item: Int
        var id: String { "\(section):\(item)" }
    }

    struct SectionEditor: Identifiable {
        var index: Int?
        var name = ""
        var minutes = "10"
        var groupId = ""
        var id: String { "\(index ?? -1)" }
    }

    static let colors = ["#4A90E2", "#2ECC71", "#E67E22", "#E74C3C", "#9B59B6", "#1ABC9C", "#F1C40F", "#34495E"]

    var body: some View {
        WebModal(title: template == nil ? "Create Template" : "Edit Template", primary: template == nil ? "Save Template" : "Update Template",
                 working: working, error: error, primaryAction: save) {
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
            .padding(.horizontal, TemplateWeb.bodyPadX)
        }
        .onAppear { if let seed { draft = TemplateDraft(seed, copy: copy) } }
        .fgModal(item: $sectionEditor) { editor in sectionSheet(editor) }
        .fgModal(item: $editingPlan) { target in
            TemplateItemPlanSheet(
                name: itemName(draft.sections[target.section].items[target.item]),
                initial: draft.sections[target.section].items[target.item]["prescription"]
            ) { updated in
                var obj = draft.sections[target.section].items[target.item].object ?? [:]
                obj["prescription"] = updated
                draft.sections[target.section].items[target.item] = .object(obj)
                editingPlan = nil
            }
        }
        .fgModal(isPresented: Binding(get: { creatingCircuitForSection != nil }, set: { if !$0 { creatingCircuitForSection = nil } })) {
            let actModel = ActivitiesModel(app: app, rootId: model.rootId)
            // saveCircuitDefinition: the new circuit joins the section the picker was opened from.
            CircuitBuilderSheet(model: actModel, circuit: circuitCopySource, copy: circuitCopySource != nil, onCreated: { created in
                if let created, created["id"]?.string != nil, let index = creatingCircuitForSection {
                    draft.add(Self.circuitEntry(created), toSection: index)
                }
                creatingCircuitForSection = nil
                circuitCopySource = nil
                Task { await model.circuits.load() }
            })
            .task { await actModel.observe() }
        }
        .overlay {
            if let index = addingTo {
                // TemplateBuilderModal's ActivitySelectorPanel: activities and circuits on their own tabs, and a
                // circuit created from the picker added to this section.
                FGActivityPickerModal(activities: model.activities, groups: model.groups, circuits: model.circuitList, initial: [],
                                      apply: { ids in
                                          for id in ids { if let entry = model.activities.first(where: { $0["id"]?.string == id }) { draft.add(entry, toSection: index) } }
                                      }, close: { addingTo = nil }, title: "Add to \(draft.sections[safe: index]?.name ?? "section")",
                                      groupSelectionLabel: "Use Group", groupSelectedLabel: "Selected", showTypeToggle: true,
                                      onSelectCircuit: { circuit in
                                          draft.add(Self.circuitEntry(circuit), toSection: index)
                                          addingTo = nil
                                      },
                                      onCreateCircuit: {
                                          addingTo = nil
                                          circuitCopySource = nil
                                          creatingCircuitForSection = index
                                      },
                                      onCopyCircuit: { circuit in
                                          addingTo = nil
                                          circuitCopySource = circuit
                                          creatingCircuitForSection = index
                                      })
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
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    HStack(spacing: Metric.spacing("sm")) {
                        Text(section.name).font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        Text("\(section.minutes) min").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                    Text("\(section.items.count) item\(section.items.count == 1 ? "" : "s")").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    if let groupLabel { Text("Opens in \(groupLabel)").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary) }
                }
                Spacer()
                HStack(spacing: Metric.spacing("xs")) {
                    Button { sectionEditor = SectionEditor(index: index, name: section.name, minutes: String(section.minutes),
                                                           groupId: section.fields["default_activity_group_id"]?.string ?? "") } label: {
                        FGIcon(WebIcons.editPencil, size: 14)
                    }
                    .buttonStyle(SmallButtonStyle()).accessibilityLabel("Edit section \(section.name)")
                    // The web's ↑ and ↓: DM Sans has no arrows, so the browser draws them in the system font.
                    Button { draft.moveSection(index, up: true) } label: { Text("↑").font(.system(size: 12, weight: .medium)) }
                        .buttonStyle(SmallButtonStyle()).disabled(index == 0).accessibilityLabel("Move section \(section.name) up")
                    Button { draft.moveSection(index, up: false) } label: { Text("↓").font(.system(size: 12, weight: .medium)) }
                        .buttonStyle(SmallButtonStyle()).disabled(index == draft.sections.count - 1).accessibilityLabel("Move section \(section.name) down")
                    Button { draft.sections.remove(at: index) } label: { FGIcon(WebIcons.close, size: 14) }
                        .buttonStyle(SmallButtonStyle(variant: .danger)).accessibilityLabel("Remove section")
                }
                // The controls keep their size; the section's name wraps instead.
                .fixedSize()
            }
            ForEach(Array(section.items.enumerated()), id: \.offset) { itemIndex, item in
                itemRow(item, section: index, at: itemIndex, count: section.items.count)
            }
            Button("+ Add Activity") { addingTo = index }
                .buttonStyle(.fg(.secondary, size: .sm, fullWidth: true))
        }
        .padding(10)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
    }

    private func itemName(_ item: JSONValue) -> String {
        if item["type"]?.string == "circuit" {
            return model.circuitList.first { $0["id"]?.string == item["circuit_definition_id"]?.string }?["name"]?.string ?? "Archived circuit"
        }
        if let name = item["name"]?.string { return name }
        return model.activities.first { $0["id"]?.string == item["activity_definition_id"]?.string }?["name"]?.string ?? "Activity"
    }

    private func itemRow(_ item: JSONValue, section index: Int, at itemIndex: Int, count: Int) -> some View {
        let name = itemName(item)
        let plan: JSONValue? = item["prescription"].nonNull
        return HStack(spacing: Metric.spacing("sm")) {
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                Text(name).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                if item["type"]?.string == "circuit" { Text("Circuit").font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
                if let plan { Text("Plan: \(Prescription.summary(plan))").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary) }
            }
            Spacer()
            Button("Plan") { editingPlan = PlanTarget(section: index, item: itemIndex) }
                .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand).buttonStyle(.plain)
            Button("↑") { draft.moveItem(section: index, item: itemIndex, up: true) }.font(Metric.font("sm")).buttonStyle(.plain)
                .disabled(itemIndex == 0).accessibilityLabel("Move \(name) up")
            Button("↓") { draft.moveItem(section: index, item: itemIndex, up: false) }.font(Metric.font("sm")).buttonStyle(.plain)
                .disabled(itemIndex == count - 1).accessibilityLabel("Move \(name) down")
            Button { draft.sections[index].items.remove(at: itemIndex) } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary).frame(width: 28, height: 28)
            }
            .buttonStyle(.plain).accessibilityLabel("Remove activity")
        }
        .foregroundStyle(Palette.textSecondary)
        .padding(Metric.spacing("sm"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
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

/// TemplateItemPlanEditor: edit an item's default planned sets/rounds and plan note in the template builder.
private struct TemplateItemPlanSheet: View {
    let name: String
    let initial: JSONValue?
    let save: (JSONValue) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var notes = ""
    @State private var setsCount = 3

    var body: some View {
        WebModal(title: "Plan: \(name)", primary: "Save Plan", primaryAction: {
            var obj = initial?.object ?? [:]
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            obj["notes"] = trimmed.isEmpty ? .null : .string(trimmed)
            var sets = obj["sets"]?.array ?? []
            if sets.count < setsCount {
                while sets.count < setsCount { sets.append(["metrics": .array([])]) }
            } else if sets.count > setsCount {
                sets = Array(sets.prefix(setsCount))
            }
            obj["sets"] = .array(sets)
            save(.object(obj))
        }) {
            VStack(alignment: .leading, spacing: 14) {
                Stepper("Planned sets: \(setsCount)", value: $setsCount, in: 1...20)
                    .font(Metric.font("sm", weight: .semibold))
                ModalField(label: "Plan note", hint: "Shown at the top of the activity card during the session") {
                    WebTextField(placeholder: "e.g. Focus on tempo, pause 2s at bottom", text: $notes, multiline: true)
                }
            }
        }
        .onAppear {
            notes = initial?["notes"]?.string ?? ""
            setsCount = max(1, initial?["sets"]?.array?.count ?? 3)
        }
    }
}

private enum TemplateWeb {
    static let colorWidth: CGFloat = 44 // web: client/src/components/modals/TemplateBuilderModal.module.css .colorInput
    static let colorHeight: CGFloat = 36 // web: client/src/components/modals/TemplateBuilderModal.module.css .colorInput
    static let actionHeight: CGFloat = 44 // web: client/src/components/modals/TemplateBuilderModal.module.css .addSectionBtn
    static let hairline: CGFloat = 1 // web: client/src/components/modals/TemplateBuilderModal.module.css .durationSummary
    static let bodyPadX: CGFloat = 20 // web: client/src/components/modals/TemplateBuilderModal.module.css .formContainer (36px total - 16px ModalBody)
}
