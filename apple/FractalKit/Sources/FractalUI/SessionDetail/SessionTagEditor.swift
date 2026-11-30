import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// ActivityTagEditor: an instance's (or a set's) tags as chips, and while it's chosen, "+ Tag" to pick
/// from the fractal's catalog (one per single-select family) or create one.
struct SessionTagEditor: View {
    let model: SessionDetailModel
    let instance: JSONValue
    var setId: String?
    let tags: [JSONValue]
    var inherited: [JSONValue] = []
    let editable: Bool
    let run: (@escaping () async throws -> Void) -> Void
    @State private var picking = false

    var body: some View {
        FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: 4) {
            if editable {
                Button { picking = true } label: {
                    Text("+ Tag").font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 7).frame(minHeight: 22)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                        .frame(minHeight: 44).contentShape(Rectangle())
                        .padding(.vertical, -11)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add tag")
            }
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in TagChip(tag: tag) }
        }
        .sheet(isPresented: $picking) {
            TagPicker(model: model, instance: instance, setId: setId, assigned: tags, inherited: inherited, run: run)
                .presentationDetents([.medium, .large])
        }
    }
}

struct TagChip: View {
    let tag: JSONValue

    var body: some View {
        let color = tag["color"]?.string.map { Color(hex: $0) } ?? Palette.brand.color(dark: false)
        HStack(spacing: Metric.spacing("xs")) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text("\(tag["name"]?.string ?? "")\(tag["archived"]?.bool == true ? " (archived)" : "")")
                .font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.textPrimary).lineLimit(1)
        }
        .padding(.horizontal, 7).frame(minHeight: 22)
        .background(color.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 1))
    }
}

/// The tag picker: families with their tags, then "Create a tag".
struct TagPicker: View {
    let model: SessionDetailModel
    let instance: JSONValue
    let setId: String?
    let assigned: [JSONValue]
    let inherited: [JSONValue]
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: CachedRead?
    @State private var selected: [String] = []
    @State private var created: [JSONValue] = []
    @State private var search = ""
    @State private var name = ""

    private var families: [JSONValue] { catalog?.value?["families"]?.array ?? [] }
    private var allTags: [JSONValue] {
        var seen = Set<String>()
        return (assigned + created + (catalog?.value?["tags"]?.array ?? [])).filter { seen.insert($0["id"]?.string ?? "").inserted }
    }

    var body: some View {
        NavigationStack {
            List {
                if let notice = catalog?.staleNotice { Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
                let inheritedIds = Set(inherited.compactMap { $0["id"]?.string })
                let query = TagNames.normalized(search)
                let options = allTags.filter { !inheritedIds.contains($0["id"]?.string ?? "") }
                    .filter { query.isEmpty || TagNames.normalized($0["name"]?.string).contains(query) }
                let groups = [(nil as JSONValue?)] + families.map { Optional($0) }
                ForEach(Array(groups.enumerated()), id: \.offset) { _, family in
                    let familyId = family?["id"]?.string
                    let members = options.filter { $0["family_id"]?.string == familyId }
                    if !members.isEmpty {
                        Section {
                            ForEach(Array(members.enumerated()), id: \.offset) { _, tag in
                                let id = tag["id"]?.string ?? ""
                                Button { toggle(tag) } label: {
                                    HStack {
                                        TagChip(tag: tag)
                                        Spacer()
                                        if selected.contains(id) { Image(systemName: "checkmark").foregroundStyle(Palette.brand) }
                                    }
                                }
                                .accessibilityAddTraits(selected.contains(id) ? .isSelected : [])
                            }
                        } header: {
                            HStack {
                                Text(family?["name"]?.string ?? "Tags")
                                if family?["single_select"]?.bool == true { Text("Single select").foregroundStyle(Palette.textMuted) }
                            }
                        }
                    }
                }
                if options.isEmpty {
                    Text(search.isEmpty ? "No existing tags" : "No matching tags").foregroundStyle(Palette.textMuted)
                }
                Section {
                    let match = TagNames.find(allTags, named: name) { $0["name"]?.string }
                    HStack {
                        TextField("Create a tag", text: $name).onSubmit(create)
                        Button(match == nil ? "Create" : match?["archived"]?.bool == true ? "Restore"
                               : selected.contains(match?["id"]?.string ?? "") ? "Added" : "Add", action: create)
                            .disabled(TagNames.canonical(name).isEmpty)
                    }
                    if let match {
                        Text(match["archived"]?.bool == true ? "“\(match["name"]?.string ?? "")” is archived. Restore it to use it again."
                             : "“\(match["name"]?.string ?? "")” already exists. Add it instead of creating a copy.")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
            }
            .searchable(text: $search, prompt: "Search tags")
            .navigationTitle("Choose tags")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task {
            selected = assigned.compactMap { $0["id"]?.string }
            let read = model.makeTagCatalog()
            catalog = read
            await read.load()
        }
    }

    private func save() {
        let byId = Dictionary(allTags.compactMap { tag in tag["id"]?.string.map { ($0, tag) } }, uniquingKeysWith: { first, _ in first })
        let tags = selected.compactMap { byId[$0] }
        run { try await model.setTags(instance, setId: setId, tags: tags) }
    }

    private func toggle(_ tag: JSONValue) {
        selected = SessionDetailModel.toggle(selected, tag: tag, families: families, catalog: allTags)
        save()
    }

    private func create() {
        let typed = name
        guard !TagNames.canonical(typed).isEmpty else { return }
        let match = TagNames.find(allTags, named: typed) { $0["name"]?.string }
        name = ""
        run {
            guard let tag = try await model.createTag(typed, existing: match), let id = tag["id"]?.string else { return }
            if !created.contains(where: { $0["id"]?.string == id }) { created.append(tag) }
            if !selected.contains(id) { toggle(tag) }
        }
    }
}

/// Which session goals this instance counts toward directly (InstanceGoalLinkControl's choices).
struct GoalLinkPicker: View {
    let model: SessionDetailModel
    let instance: JSONValue
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            List {
                let current = instance["id"]?.string.flatMap(model.instance) ?? instance
                let linked = Set(current["associated_goal_ids"]?.array?.compactMap(\.string) ?? [])
                let ids = Set(["automatic_goal_ids", "manual_goal_ids", "session_goal_ids"]
                    .flatMap { model.goalsView?[$0]?.array?.compactMap(\.string) ?? [] })
                let goals = ids.compactMap { model.goals[$0] }.sorted { ($0["name"]?.string ?? "") < ($1["name"]?.string ?? "") }
                if goals.isEmpty { Text("No session goals yet.").foregroundStyle(Palette.textMuted) }
                ForEach(goals, id: \.self) { goal in
                    let id = goal["id"]?.string ?? ""
                    let on = linked.contains(id)
                    Button { run { try await model.setGoalLink(instance, goalId: id, linked: !on) } } label: {
                        HStack(spacing: 10) {
                            let dark = scheme == .dark
                            GoalIcon(shape: model.levels.icon(for: goal), color: Color(hex: model.levels.color(for: goal, dark: dark)),
                                     secondaryColor: Color(hex: model.levels.secondaryColor(for: goal, dark: dark)), isSmart: false, size: 14)
                                .frame(width: 14, height: 14)
                            Text(goal["name"]?.string ?? "").foregroundStyle(Palette.textPrimary)
                            Spacer()
                            if on { Image(systemName: "checkmark").foregroundStyle(Palette.brand) }
                        }
                    }
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .navigationTitle("Link to goals")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
