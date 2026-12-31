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
        // .editor: the trigger first (triggerFirst), then the chosen tags, 6pt apart.
        FlowLayout(spacing: TagPickerWeb.rowGap, lineSpacing: TagPickerWeb.rowGap) {
            if editable {
                AddTagButton { picking = true }
            }
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in TagChip(tag: tag) }
        }
        // useAnchoredPortalPosition: under the trigger, 380 wide at most, 16 from the screen's edges.
        .fgDropdown(isPresented: $picking, width: TagPickerWeb.width, margin: TagPickerWeb.margin) {
            TagPicker(model: model, instance: instance, setId: setId, assigned: tags, inherited: inherited, run: run,
                      close: { picking = false })
        }
    }
}

/// Shared "+ Tag" trigger button used across SessionTagEditor, CircuitTagRow, and PlanTagEditor.
/// Matches mobile web's `.addTag` button: green "+" (`color-brand-success`) and "Tag", 26pt tall.
/// @web sessionDetail/ActivityTagEditor
struct AddTagButton: View {
    var accessibilityLabel = "Add tag"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Metric.spacing("xs")) {
                FGText("+", size: .lg, tone: .success, weight: .semibold)
                FGText("Tag", size: .xxs, tone: .secondary, weight: .medium)
            }
            .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("sm"))
            .frame(height: TagPickerWeb.addTagHeight)
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: TagPickerWeb.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// .choice.selected: an assigned tag, a pill in its colour (22%) with its colour's outline.
struct TagChip: View {
    let tag: JSONValue

    var body: some View {
        let color = tag["color"]?.string.map { Color(hex: $0) }
        FGText("\(tag["name"]?.string ?? "")\(tag["archived"]?.bool == true ? " (archived)" : "")", size: .xxs)
            .lineLimit(1).truncationMode(.tail)
            .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("sm"))
            .frame(maxWidth: TagPickerWeb.chipMaxWidth)
            .fixedSize(horizontal: true, vertical: false)
            .background(color.map { AnyShapeStyle($0.opacity(TagPickerWeb.selectedTint)) } ?? AnyShapeStyle(ColorMix("color-brand-primary", 22, "transparent")),
                        in: Capsule())
            .overlay(Capsule().strokeBorder(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Palette.border), lineWidth: 1))
    }
}

/// ActivityTagEditor.module.css's picker sizes.
enum TagPickerWeb {
    static let width: CGFloat = 380 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .picker
    static let margin: CGFloat = 16 // web: client/src/components/sessionDetail/ActivityTagEditor.jsx useAnchoredPortalPosition margin
    static let chipMaxWidth: CGFloat = 180 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .choice
    static let closeSide: CGFloat = 24 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerClose
    static let closeGlyph: CGFloat = 10 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerClose
    static let optionsMaxHeight: CGFloat = 190 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerOptions
    /// Four rows of it, so a tag being edited under them fits over the keyboard (the web's whole picker scrolls instead).
    static let optionsTypingHeight: CGFloat = 120 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerOption
    static let optionMinHeight: CGFloat = 30 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerOption
    static let fieldMinHeight: CGFloat = 35 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerSearch
    static let emptyPadV: CGFloat = 9.5 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerEmpty
    static let dot: CGFloat = 7 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerOptionDot
    static let groupHeadingSize: CGFloat = 9 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .pickerGroup
    static let rowGap: CGFloat = 6 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .editor
    static let addTagHeight: CGFloat = 26 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .addTag
    static let hairline: CGFloat = 1 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .addTag border
    static let selectedTint: Double = 0.22 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .selected
    static let shadowOpacity: Double = 0.32 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .picker
    static let colorWidth: CGFloat = 42 // web: client/src/components/sessionDetail/ActivityTagEditor.module.css .inlineManager
    static let mark: CGFloat = 13 // web: client/src/components/atoms/Input.jsx (the browser's checkbox)
    static let radioDot: CGFloat = 5 // web: client/src/components/atoms/Input.jsx (the browser's radio)
    static let defaultColor = "#64748B"
}

/// ActivityTagEditor's picker: "Choose tags", a search past five tags, each family's tags (then "Other tags"),
/// "Create a tag", and a tag's Edit, Archive and Delete once its row is in hand.
struct TagPicker: View {
    let model: SessionDetailModel
    var instance: JSONValue? = nil
    var setId: String? = nil
    let assigned: [JSONValue]
    var inherited: [JSONValue] = []
    let run: (@escaping () async throws -> Void) -> Void
    /// The tag, whether it's now assigned, and the single-select siblings it replaced.
    var onCircuitToggle: ((JSONValue, Bool, [String]) -> Void)? = nil
    var onCircuitCreate: ((String) -> Void)? = nil
    let close: () -> Void
    @State private var catalog: CachedRead?
    @State private var selected: [String] = []
    @State private var created: [JSONValue] = []
    @State private var search = ""
    @State private var name = ""
    /// The row last touched: its Edit, Archive and Delete show (the web's :focus-within).
    @State private var focused: String?
    @State private var editing: JSONValue?
    @State private var editName = ""
    @State private var editColor = TagPickerWeb.defaultColor
    @State private var archiving: JSONValue?
    @State private var deleting: (tag: JSONValue, usage: Int)?
    @State private var confirmation = ""

    private var families: [JSONValue] { catalog?.value?["families"]?.array ?? [] }
    private var allTags: [JSONValue] {
        var seen = Set<String>()
        // The catalog's copy first: a circuit's assigned tags don't say which family they're in.
        return ((catalog?.value?["tags"]?.array ?? []) + created + assigned).filter { seen.insert($0["id"]?.string ?? "").inserted }
    }

    /// groupTagsForPicker: families in order, then "Other tags" ("Tags" with no families); archived tags only
    /// when assigned.
    private var groups: [(key: String, label: String, single: Bool, tags: [JSONValue])] {
        let inheritedIds = Set(inherited.compactMap { $0["id"]?.string })
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        let visible = allTags.filter { tag in
            let id = tag["id"]?.string ?? ""
            return (tag["archived"]?.bool != true || selected.contains(id)) && !inheritedIds.contains(id)
                && (needle.isEmpty || (tag["name"]?.string ?? "").lowercased().contains(needle))
        }
        let order = { (a: JSONValue, b: JSONValue) -> Bool in
            let (x, y) = (a["sort_order"]?.number ?? 0, b["sort_order"]?.number ?? 0)
            if x != y { return x < y }
            return (a["name"]?.string ?? "").localizedCompare(b["name"]?.string ?? "") == .orderedAscending
        }
        let sorted = families.sorted(by: order)
        let familyIds = Set(sorted.compactMap { $0["id"]?.string })
        var result = sorted.map { family in
            (key: family["id"]?.string ?? "", label: family["name"]?.string ?? "", single: family["single_select"]?.bool == true,
             tags: visible.filter { $0["family_id"]?.string == family["id"]?.string }.sorted(by: order))
        }
        result.append((key: "other", label: sorted.isEmpty ? "Tags" : "Other tags", single: false,
                       tags: visible.filter { !familyIds.contains($0["family_id"]?.string ?? "") }.sorted(by: order)))
        return result.filter { !$0.tags.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: .zero) {
            HStack(spacing: Metric.spacing("sm")) {
                Text("CHOOSE TAGS").font(Metric.font("2xs", weight: .bold)).tracking(0.44).foregroundStyle(Palette.textSecondary)
                Spacer(minLength: 0)
                Button(action: close) {
                    CloseGlyph().stroke(Palette.textMuted, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        .frame(width: TagPickerWeb.closeGlyph, height: TagPickerWeb.closeGlyph)
                        .frame(width: TagPickerWeb.closeSide, height: TagPickerWeb.closeSide).contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("Close tag picker")
            }
            .padding(.top, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("2xs")).padding(.bottom, Metric.spacing("sm"))
            let assignable = allTags.filter { $0["archived"]?.bool != true }.count - inherited.count
            if assignable > 5 {
                pickerField("Search tags", text: $search).padding(.bottom, TagPickerWeb.rowGap)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    let groups = groups
                    ForEach(Array(groups.enumerated()), id: \.element.key) { index, group in
                        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                            HStack(alignment: .firstTextBaseline, spacing: TagPickerWeb.rowGap) {
                                Text(group.label.uppercased()).font(Metric.font(size: TagPickerWeb.groupHeadingSize, weight: .bold))
                                    .tracking(0.72).foregroundStyle(Palette.textMuted)
                                if group.single {
                                    Text("Single select").font(Metric.font(size: TagPickerWeb.groupHeadingSize, weight: .medium))
                                        .foregroundStyle(Palette.textMuted)
                                }
                            }
                            .padding(.horizontal, Metric.spacing("sm")).padding(.bottom, Metric.spacing("2xs"))
                            .accessibilityAddTraits(.isHeader)
                            ForEach(Array(group.tags.enumerated()), id: \.offset) { _, tag in option(tag, single: group.single) }
                        }
                        .padding(.top, index > 0 ? Metric.spacing("sm") : 0)
                        .overlay(alignment: .top) { if index > 0 { Rectangle().fill(Palette.border).frame(height: 1) } }
                        .padding(.top, index > 0 ? Metric.spacing("sm") : 0)
                    }
                    if groups.isEmpty {
                        FGText(search.isEmpty ? "No existing tags" : "No matching tags", size: .xs, tone: .muted)
                            .padding(.vertical, TagPickerWeb.emptyPadV).padding(.horizontal, Metric.spacing("sm"))
                    }
                }
                .padding(.top, Metric.spacing("2xs")).padding(.bottom, Metric.spacing("sm"))
            }
            .frame(maxHeight: KeyboardAssist.shared.visible && (editing != nil || deleting != nil)
                   ? TagPickerWeb.optionsTypingHeight : TagPickerWeb.optionsMaxHeight)
            .fixedSize(horizontal: false, vertical: true)
            creator
            managers
        }
        .padding(Metric.spacing("sm"))
        .background(ThemeColor("color-bg-secondary"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .shadow(color: .black.opacity(TagPickerWeb.shadowOpacity), radius: 15, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Choose \(setId == nil ? "activity" : "set") tags")
        .task {
            selected = assigned.compactMap { $0["id"]?.string }
            let read = model.makeTagCatalog()
            catalog = read
            await read.load()
        }
    }

    /// .pickerOptionRow: the checkbox (a radio in a single-select family) in the tag's colour, its dot and name;
    /// Edit, Archive and Delete while the row is in hand.
    private func option(_ tag: JSONValue, single: Bool) -> some View {
        let id = tag["id"]?.string ?? ""
        let on = selected.contains(id)
        let color = tag["color"]?.string.map { Color(hex: $0) } ?? Palette.success.color(dark: false)
        return HStack(spacing: TagPickerWeb.rowGap) {
            Button { focused = id; toggle(tag) } label: {
                HStack(spacing: Metric.spacing("sm")) {
                    PickerMark(on: on, single: single, color: color)
                    Circle().fill(color).frame(width: TagPickerWeb.dot, height: TagPickerWeb.dot)
                    FGText("\(tag["name"]?.string ?? "")\(tag["archived"]?.bool == true ? " (archived)" : "")", size: .xs,
                           tone: focused == id ? .primary : .secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
                .frame(minHeight: TagPickerWeb.optionMinHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityLabel(tag["name"]?.string ?? "")
            if focused == id {
                HStack(spacing: Metric.spacing("xs")) {
                    manageButton("Edit", tone: .brand) { beginEdit(tag) }.accessibilityLabel("Edit \(tag["name"]?.string ?? "")")
                    manageButton("Archive", tone: .brand) { archiving = tag; editing = nil; deleting = nil }
                        .accessibilityLabel("Archive \(tag["name"]?.string ?? "")")
                    manageButton("Delete", tone: .danger) { prepareDelete(tag) }.accessibilityLabel("Delete \(tag["name"]?.string ?? "")")
                }
                .padding(.trailing, Metric.spacing("xs"))
            }
        }
        .background(focused == id ? AnyShapeStyle(ThemeColor("color-bg-card-hover")) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
    }

    private func manageButton(_ title: String, tone: FGText.Tone, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FGText(title, size: .xxs, tone: tone).padding(Metric.spacing("2xs")).contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
    }

    /// .creator: "Create a tag" and Create (Add, Added or Restore when the name is taken), with its hint.
    @ViewBuilder private var creator: some View {
        let match = TagNames.find(allTags, named: name) { $0["name"]?.string }
        HStack(spacing: TagPickerWeb.rowGap) {
            pickerField("Create a tag", text: $name).onSubmit(create).accessibilityLabel("New tag name")
            Button(match == nil ? "Create" : match?["archived"]?.bool == true ? "Restore"
                   : selected.contains(match?["id"]?.string ?? "") ? "Added" : "Add", action: create)
                .buttonStyle(.fg(.primary, size: .sm))
                .disabled(TagNames.canonical(name).isEmpty)
        }
        .padding(.top, Metric.spacing("sm"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        if let match {
            let matchName = match["name"]?.string ?? ""
            FGText(match["archived"]?.bool == true ? "“\(matchName)” is archived. Restore it to use it again."
                 : "“\(matchName)” already exists\(selected.contains(match["id"]?.string ?? "") ? " and is assigned." : ". Add it instead of creating a copy.")", size: .xxs, tone: .muted)
                .padding(.top, TagPickerWeb.rowGap).padding(.horizontal, Metric.spacing("2xs")).padding(.bottom, Metric.spacing("2xs"))
        }
    }

    /// .inlineManager: editing, archiving or deleting a tag, under the creator.
    @ViewBuilder private var managers: some View {
        if let tag = editing {
            manager {
                FGText("Edit tag", size: .xxs, tone: .secondary, weight: .bold)
                HStack(spacing: Metric.spacing("sm")) {
                    pickerField("", text: $editName).accessibilityLabel("Edit tag name")
                    ColorPicker("Edit tag color", selection: Binding(get: { Color(hex: editColor) },
                                                                      set: { editColor = $0.hexString ?? editColor }), supportsOpacity: false)
                        .labelsHidden().frame(width: TagPickerWeb.colorWidth)
                }
                HStack(spacing: TagPickerWeb.rowGap) {
                    Button("Save") { saveEdit(tag) }.buttonStyle(.fg(.primary, size: .sm)).disabled(TagNames.canonical(editName).isEmpty)
                    Button("Cancel") { editing = nil }.buttonStyle(.fg(.secondary, size: .sm))
                }
            }
        }
        if let tag = archiving {
            manager {
                FGText("Archive “\(tag["name"]?.string ?? "")”?", size: .xxs, tone: .secondary, weight: .bold)
                FGText("Existing assignments remain visible, but this tag cannot be newly assigned.", size: .xxs, tone: .secondary)
                HStack(spacing: TagPickerWeb.rowGap) {
                    Button("Archive") {
                        run { try await model.archiveTag(tag); Haptics.destructive(); archiving = nil; await catalog?.load() }
                    }.buttonStyle(.fg(.danger, size: .sm))
                    Button("Cancel") { archiving = nil }.buttonStyle(.fg(.secondary, size: .sm))
                }
            }
        }
        if let (tag, usage) = deleting {
            let tagName = tag["name"]?.string ?? ""
            manager {
                FGText("Delete “\(tagName)” permanently?", size: .xxs, tone: .secondary, weight: .bold)
                FGText("\(usage) linked item\(usage == 1 ? "" : "s") will lose this tag.", size: .xxs, tone: .secondary)
                if usage > 0 { pickerField("Type \(tagName)", text: $confirmation).accessibilityLabel("Type \(tagName) to confirm") }
                HStack(spacing: TagPickerWeb.rowGap) {
                    Button("Delete") {
                        run {
                            try await model.deleteTag(tag, confirmation: confirmation.isEmpty ? tagName : confirmation)
                            Haptics.destructive()
                            deleting = nil
                            await catalog?.load()
                        }
                    }
                    .buttonStyle(.fg(.danger, size: .sm))
                    .disabled(usage > 0 && confirmation.trimmingCharacters(in: .whitespaces).lowercased() != tagName.trimmingCharacters(in: .whitespaces).lowercased())
                    Button("Cancel") { deleting = nil }.buttonStyle(.fg(.secondary, size: .sm))
                }
            }
        }
    }

    private func manager(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) { content() }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Metric.spacing("sm"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
            .padding(.top, Metric.spacing("sm"))
    }

    /// .pickerSearch / .creator input: 32pt, the input's background, xs text.
    private func pickerField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField("", text: text, prompt: Text(placeholder).foregroundStyle(Palette.textMuted))
            .font(Metric.font("xs")).foregroundStyle(Palette.textPrimary)
            .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: TagPickerWeb.fieldMinHeight)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
            .accessibilityLabel(placeholder)
    }

    private func beginEdit(_ tag: JSONValue) {
        editing = tag
        editName = tag["name"]?.string ?? ""
        editColor = tag["color"]?.string ?? TagPickerWeb.defaultColor
        archiving = nil
        deleting = nil
    }

    private func saveEdit(_ tag: JSONValue) {
        let (typed, color) = (editName, editColor)
        run {
            try await model.updateTag(tag, name: typed, color: color)
            editing = nil
            await catalog?.load()
        }
    }

    private func prepareDelete(_ tag: JSONValue) {
        run {
            let usage = try await model.tagUsage(tag)
            confirmation = ""
            editing = nil
            archiving = nil
            deleting = (tag, usage)
        }
    }

    private func save() {
        guard let instance else { return }
        let byId = Dictionary(allTags.compactMap { tag in tag["id"]?.string.map { ($0, tag) } }, uniquingKeysWith: { first, _ in first })
        let tags = selected.compactMap { byId[$0] }
        run { try await model.setTags(instance, setId: setId, tags: tags) }
    }

    private func toggle(_ tag: JSONValue) {
        let id = tag["id"]?.string ?? ""
        let before = selected
        selected = SessionDetailModel.toggle(selected, tag: tag, families: families, catalog: allTags)
        Haptics.tick()
        if let onCircuitToggle {
            onCircuitToggle(tag, selected.contains(id), before.filter { $0 != id && !selected.contains($0) })
        } else {
            save()
        }
    }

    private func create() {
        let typed = name
        guard !TagNames.canonical(typed).isEmpty else { return }
        let match = TagNames.find(allTags, named: typed) { $0["name"]?.string }
        name = ""
        if let onCircuitCreate {
            // A name already in the catalog picks that tag, so a single-select sibling gives way at once.
            if let match, match["archived"]?.bool != true {
                if !selected.contains(match["id"]?.string ?? "") { toggle(match) }
                return
            }
            Haptics.add()
            onCircuitCreate(typed)
            return
        }
        run {
            guard let tag = try await model.createTag(typed, existing: match), let id = tag["id"]?.string else { return }
            Haptics.add()
            if !created.contains(where: { $0["id"]?.string == id }) { created.append(tag) }
            if !selected.contains(id) {
                selected = SessionDetailModel.toggle(selected, tag: tag, families: families, catalog: allTags)
                save()
            }
        }
    }
}

/// The browser's checkbox or radio with `accent-color` set to the tag's colour.
private struct PickerMark: View {
    let on: Bool
    let single: Bool
    let color: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: single ? 6.5 : 2.5)
        ZStack {
            shape.fill(on ? AnyShapeStyle(color) : AnyShapeStyle(Palette.input))
            shape.strokeBorder(on ? AnyShapeStyle(color) : AnyShapeStyle(ThemeColor("color-border-hover")), lineWidth: 1)
            if on {
                if single { Circle().fill(.white).frame(width: TagPickerWeb.radioDot, height: TagPickerWeb.radioDot) }
                else { FGIcon(WebIcons.check, size: 10, strokeWidth: 3).foregroundStyle(.white) }
            }
        }
        .frame(width: TagPickerWeb.mark, height: TagPickerWeb.mark)
        .accessibilityHidden(true)
    }
}
