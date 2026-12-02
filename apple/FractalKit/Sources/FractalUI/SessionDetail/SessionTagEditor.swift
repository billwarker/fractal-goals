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
        .fgModal(isPresented: $picking) {
            TagPicker(model: model, instance: instance, setId: setId, assigned: tags, inherited: inherited, run: run)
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
        WebModal(title: "Choose tags") {
            WebTextField(placeholder: "Search tags", text: $search)
            if let notice = catalog?.staleNotice { FGText(notice, size: .xs, tone: .muted) }
            let inheritedIds = Set(inherited.compactMap { $0["id"]?.string })
            let query = TagNames.normalized(search)
            let options = allTags.filter { !inheritedIds.contains($0["id"]?.string ?? "") }
                .filter { query.isEmpty || TagNames.normalized($0["name"]?.string).contains(query) }
            let groups = [(nil as JSONValue?)] + families.map { Optional($0) }
            ForEach(Array(groups.enumerated()), id: \.offset) { _, family in
                let familyId = family?["id"]?.string
                let members = options.filter { $0["family_id"]?.string == familyId }
                if !members.isEmpty {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        HStack {
                            Text(family?["name"]?.string ?? "Tags").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                            if family?["single_select"]?.bool == true {
                                FGText("Single select", size: .xs, tone: .muted)
                            }
                        }
                        ForEach(Array(members.enumerated()), id: \.offset) { _, tag in
                            let id = tag["id"]?.string ?? ""
                            Button { toggle(tag) } label: {
                                HStack {
                                    TagChip(tag: tag)
                                    Spacer()
                                    if selected.contains(id) { Image(systemName: "checkmark").foregroundStyle(Palette.brand) }
                                }
                                .padding(.vertical, Metric.spacing("xs"))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(BareButtonStyle())
                            .accessibilityAddTraits(selected.contains(id) ? .isSelected : [])
                        }
                    }
                }
            }
            if options.isEmpty {
                Text(search.isEmpty ? "No existing tags" : "No matching tags")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
            }
            let match = TagNames.find(allTags, named: name) { $0["name"]?.string }
            HStack(spacing: Metric.spacing("sm")) {
                WebTextField(placeholder: "Create a tag", text: $name).onSubmit(create)
                Button(match == nil ? "Create" : match?["archived"]?.bool == true ? "Restore"
                       : selected.contains(match?["id"]?.string ?? "") ? "Added" : "Add", action: create)
                    .buttonStyle(.fg(.secondary, size: .sm))
                    .disabled(TagNames.canonical(name).isEmpty)
            }
            if let match {
                Text(match["archived"]?.bool == true ? "“\(match["name"]?.string ?? "")” is archived. Restore it to use it again."
                     : "“\(match["name"]?.string ?? "")” already exists. Add it instead of creating a copy.")
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
            }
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

