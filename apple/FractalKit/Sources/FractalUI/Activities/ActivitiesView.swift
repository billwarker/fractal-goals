import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/ManageActivities.jsx at phone width: Activities | Activity Circuits, search, collapse all,
/// Manage Metrics, Manage Tags and + Create in a row that scrolls sideways; the groups nested as cards
/// with their activities (or circuits), then those in no group.
struct ActivitiesView: View {
    @State var model: ActivitiesModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var view = "activities"
    @State private var search = ""
    @State private var collapsed: Set<String> = []
    @State private var sheet: ActivitySheet?
    /// ManageActivitiesCreateMenu.module.css `.chevron { font-size: 10px }`.
    private static let chevronSize: CGFloat = 10
    @State private var creating = false
    @State private var deleting: Deleting?
    @State private var failure: String?

    enum Deleting: Identifiable {
        case activity(JSONValue), group(JSONValue), circuit(JSONValue)
        var id: String {
            switch self {
            case .activity(let item): "a:\(item["id"]?.string ?? "")"
            case .group(let item): "g:\(item["id"]?.string ?? "")"
            case .circuit(let item): "c:\(item["id"]?.string ?? "")"
            }
        }
    }

    private var circuitsView: Bool { view == "circuits" }

    var body: some View {
        let items = circuitsView ? model.circuitList : model.activities
        let catalogue = ActivitiesModel.catalogue(items: items, groups: model.groups, search: search, includeEmptyGroups: !circuitsView)
        VStack(spacing: 0) {
            AppHeader(model: app.header(rootId: model.rootId), current: nil, path: $path)
            toolbar.hiddenPageHeading("Manage Activities")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let failure { Text(failure).font(Metric.font("sm")).foregroundStyle(Palette.danger) }
                    if let notice = model.circuits.staleNotice, circuitsView {
                        Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                    if !model.loaded {
                        // LoadingState (variant page), inside the grid: the toolbar and the paper stay drawn.
                        FGLoadingState(label: "Loading activities…", variant: .page)
                    } else {
                        ForEach(catalogue.rootGroups, id: \.self) { group in groupCard(group, catalogue: catalogue, level: 0) }
                        ungrouped(catalogue, items: items)
                    }
                }
                .padding(.horizontal, Metric.spacing("md")).padding(.vertical, Metric.spacing("lg"))
            }
            .gridPaper()
            .refreshable { await model.refresh() }
        }
        .background(Palette.appBackground)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .fgModal(item: $sheet) { sheet in ActivitySheetView(sheet: sheet, model: model, onCircuitCreated: { _ in view = "circuits" }) }
        // The web's DeleteConfirmModal, not a system alert.
        .fgModal(item: $deleting) { target in
            DeleteConfirmView(title: deleteTitle(target), message: deleteMessage(target), confirmText: deleteButton(target)) {
                delete(target)
                return true
            }
        }
    }

    private var toolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metric.spacing("md")) {
                ToggleTabs(items: [("activities", "Activities"), ("circuits", "Activity Circuits")],
                           value: Binding(get: { view }, set: { view = $0; search = "" }), compact: true)
                HStack(spacing: Metric.spacing("sm")) {
                    Text("Search").font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    TextField(circuitsView ? "Groups or activity circuits" : "Groups or activities", text: $search)
                        .font(Metric.font("sm")).frame(width: 170)
                        .padding(.horizontal, 10).frame(height: 44)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
                if !model.groups.isEmpty {
                    let ids = Set(model.groups.compactMap { $0["id"]?.string })
                    let all = ids.isSubset(of: collapsed)
                    HeaderButton(title: all ? "Expand All" : "Collapse All") { collapsed = all ? [] : ids }
                }
                HeaderButton(title: "Manage Metrics") { sheet = .metrics }
                HeaderButton(title: "Manage Tags") { sheet = .tags }
                // ManageActivitiesCreateMenu: the primary header button, and its menu of what to create.
                Button { creating.toggle() } label: {
                    HStack(spacing: 2) {
                        Text("+ Create")
                        // ManageActivitiesCreateMenu.module.css .chevron.
                        Text("▾").font(Metric.font(size: Self.chevronSize)).foregroundStyle(Palette.textMuted)
                    }
                }
                .buttonStyle(.fgHeader(.primary))
                .accessibilityLabel("Create")
                // useAnchoredPortalPosition's defaults: 280pt, right edges aligned, 8pt from the screen's.
                .fgDropdown(isPresented: $creating, width: 280, align: .right, margin: 8) {
                    FGDropdownMenu {
                        FGDropdownMenuItem("Activity", detail: "Create a reusable activity definition.", first: true) {
                            creating = false; sheet = .activity(nil, copy: false)
                        }
                        FGDropdownMenuItem("Activity Group", detail: "Organize activities and circuits.") {
                            creating = false; sheet = .group(nil)
                        }
                        FGDropdownMenuItem("Activity Circuit", detail: "Repeat an ordered sequence of activities.") {
                            creating = false; sheet = .circuit(nil, copy: false)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Metric.spacing("md"))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Metric.spacing("md"))
        .background(Palette.appBackground)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    // MARK: Groups

    private func groupCard(_ group: JSONValue, catalogue: ActivitiesModel.Catalogue, level: Int) -> AnyView {
        let id = group["id"]?.string ?? ""
        let isCollapsed = !catalogue.hasSearch && collapsed.contains(id)
        let children = catalogue.children(of: id)
        let items = catalogue.items(in: id)
        let siblings = model.groups.filter { $0["parent_id"]?.string == nil }
            .sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        let index = siblings.firstIndex { $0["id"]?.string == id }
        return AnyView(VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                HStack(alignment: .top, spacing: ActivitiesWeb.headerGap) {
                    Button { if collapsed.contains(id) { collapsed.remove(id) } else { collapsed.insert(id) } } label: {
                        Text(isCollapsed ? "+" : "-").font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                            .frame(width: ActivitiesWeb.collapseSize, height: ActivitiesWeb.collapseSize)
                            .background(Palette.textPrimary.opacity(ActivitiesWeb.collapseTint), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    .buttonStyle(BareButtonStyle())
                    .accessibilityLabel(isCollapsed ? "Expand \(group["name"]?.string ?? "")" : "Collapse \(group["name"]?.string ?? "")")
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Text(group["name"]?.string ?? "").font(Metric.font(size: level == 0 ? ActivitiesWeb.rootTitleSize : ActivitiesWeb.nestedTitleSize))
                            .foregroundStyle(Palette.textPrimary)
                        if let description = group["description"]?.string, !description.isEmpty {
                            Text(description).font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Metric.spacing("xs")) {
                    if level == 0 {
                        moveButton("↑", disabled: index == 0) { move(group, up: true) }
                        moveButton("↓", disabled: index == siblings.count - 1) { move(group, up: false) }
                    }
                    Button("Edit") { sheet = .group(group) }.buttonStyle(GroupButtonStyle())
                    Button { deleting = .group(group) } label: {
                        FGIcon(WebIcons.trash, size: ActivitiesWeb.groupTrashIcon)
                    }
                    .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: ActivitiesWeb.groupActionSize))
                    .accessibilityLabel("Delete")
                }
            }
            if !isCollapsed {
                ForEach(children, id: \.self) { child in groupCard(child, catalogue: catalogue, level: level + 1) }
                if !items.isEmpty {
                    ForEach(items, id: \.self) { item in card(item) }
                } else if children.isEmpty {
                    emptyGroup("No \(circuitsView ? "activity circuits" : "activities") in this group")
                }
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: level == 0 ? 0 : 8))
        .overlay { if level > 0 { RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1) } })
    }

    private func moveButton(_ label: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FGText(label, size: .sm, tone: .primary)
                .frame(width: ActivitiesWeb.groupActionSize, height: ActivitiesWeb.groupActionSize)
        }
        .buttonStyle(BareButtonStyle()).disabled(disabled).opacity(disabled ? ActivitiesWeb.disabledOpacity : 1)
        .accessibilityLabel(label == "↑" ? "Move group up" : "Move group down")
    }

    private func emptyGroup(_ text: String) -> some View {
        Text(text).font(Metric.font("md")).foregroundStyle(Palette.textMuted).frame(maxWidth: .infinity).padding(15)
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
    }

    @ViewBuilder private func ungrouped(_ catalogue: ActivitiesModel.Catalogue, items all: [JSONValue]) -> some View {
        let items = catalogue.items(in: ActivitiesModel.Catalogue.ungrouped)
        let heading = circuitsView ? !items.isEmpty : !catalogue.rootGroups.isEmpty
        VStack(alignment: .leading, spacing: 14) {
            if heading {
                Text("Ungrouped \(circuitsView ? "Activity Circuits" : "Activities")").font(Metric.font("lg", weight: .medium))
                    .foregroundStyle(Palette.textMuted)
            }
            ForEach(items, id: \.self) { item in card(item) }
            if catalogue.hasSearch && catalogue.resultCount == 0 && items.isEmpty {
                Text("No groups or \(circuitsView ? "activity circuits" : "activities") match \"\(search.trimmingCharacters(in: .whitespaces))\"")
                    .font(Metric.font("md")).foregroundStyle(Palette.textMuted).frame(maxWidth: .infinity).padding(30)
            }
            if !catalogue.hasSearch && all.isEmpty && catalogue.rootGroups.isEmpty {
                emptyState
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: Metric.spacing("md")) {
            Text(circuitsView ? "Build your first activity circuit" : "Define the practice that moves a goal")
                .font(Metric.font("xl", weight: .semibold)).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.center)
            Text(circuitsView ? "Activity circuits repeat an ordered sequence without double-counting activity time."
                 : "Activities describe what you do. Add a metric when you want sessions to produce measurable evidence.")
                .font(Metric.font("md")).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
            HeaderButton(title: circuitsView ? "Create your first activity circuit" : "Create your first activity", variant: .primary) {
                sheet = circuitsView ? .circuit(nil, copy: false) : .activity(nil, copy: false)
            }
        }
        .padding(30).frame(maxWidth: .infinity)
    }

    // MARK: Cards

    @ViewBuilder private func card(_ item: JSONValue) -> some View {
        if circuitsView { circuitCard(item) } else { activityCard(item) }
    }

    /// ActivityCard: name, description, usage; Sets, Splits, No Metrics, Yield and each metric; Duplicate and Delete.
    private func activityCard(_ activity: JSONValue) -> some View {
        let metrics = activity["metric_definitions"]?.array ?? []
        let multiplicative = metrics.filter { $0["is_multiplicative"]?.bool != false }.count
        let open = { sheet = .activity(activity, copy: false) }
        return CatalogueCard(name: activity["name"]?.string ?? "", description: activity["description"]?.string, open: open,
                             usage: CatalogueFormat.usage(model.usage(activity: activity["id"]?.string ?? ""))) {
            if activity["has_sets"]?.bool == true { Indicator(text: "Sets", color: ThemeColor("color-mode-sets")) }
            if activity["has_splits"]?.bool == true { Indicator(text: "Splits", color: ThemeColor("color-mode-splits")) }
            if metrics.isEmpty { Indicator(text: "No Metrics", color: Palette.textMuted) }
            if multiplicative > 1 { Indicator(text: "Yield", color: ThemeColor("color-mode-multi")) }
            ForEach(metrics, id: \.self) { metric in
                Indicator(text: "\(metric["name"]?.string ?? "") (\(metric["unit"]?.string ?? ""))", color: Palette.success, filled: true)
            }
        } actions: {
            Button("Duplicate") { sheet = .activity(activity, copy: true) }.buttonStyle(GhostButtonStyle())
            Button { deleting = .activity(activity) } label: {
                FGIcon(WebIcons.trash, size: ActivitiesWeb.cardTrashIcon)
            }
            .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: ActivitiesWeb.cardActionSize))
            .accessibilityLabel("Delete")
        }
        // Tapping the card opens it; VoiceOver opens it from its name (the card's own buttons keep theirs).
        .onTapGesture(perform: open)
        .contextMenu { moveMenu(activity) }
    }

    /// Dragging a card onto a group, on the web: here, the card's menu (press and hold) names the groups.
    @ViewBuilder private func moveMenu(_ activity: JSONValue) -> some View {
        let current = activity["group_id"]?.string
        let id = activity["id"]?.string ?? ""
        Section("Move to group") {
            if current != nil { Button("Ungrouped") { run { try await model.move(activity: id, toGroup: nil); Haptics.tick() } } }
            ForEach(model.groupChoices.filter { $0.id != current }, id: \.id) { choice in
                Button(choice.label) { run { try await model.move(activity: id, toGroup: choice.id); Haptics.tick() } }
            }
        }
    }

    /// CircuitDefinitionCard: name, description, usage, Circuit and its activities in order; Duplicate and Delete.
    private func circuitCard(_ circuit: JSONValue) -> some View {
        let open = { sheet = .circuit(circuit, copy: false) }
        return CatalogueCard(name: circuit["name"]?.string ?? "", description: circuit["description"]?.string, open: open,
                      usage: CatalogueFormat.usage(circuit["instantiation_summary"])) {
            Indicator(text: "Circuit", color: Palette.brand)
            ForEach(Array((circuit["slots"]?.array ?? []).enumerated()), id: \.offset) { index, slot in
                Indicator(text: "\(index + 1). \(slot["activity"]?["name"]?.string ?? "Activity")", color: Palette.textSecondary)
            }
        } actions: {
            Button("Duplicate") { sheet = .circuit(circuit, copy: true) }.buttonStyle(GhostButtonStyle())
            Button { deleting = .circuit(circuit) } label: {
                FGIcon(WebIcons.trash, size: ActivitiesWeb.cardTrashIcon)
            }
            .buttonStyle(.fgIcon(.subtle, size: .sm, dimension: ActivitiesWeb.cardActionSize))
            .accessibilityLabel("Delete")
        }
        // Tapping the card opens it; VoiceOver opens it from its name (the card's own buttons keep theirs).
        .onTapGesture(perform: open)
    }

    // MARK: Writes

    private func move(_ group: JSONValue, up: Bool) {
        run { try await model.move(group: group["id"]?.string ?? "", up: up); Haptics.tick() }
    }

    private func delete(_ target: Deleting) {
        run {
            switch target {
            case .activity(let item): try await model.delete(activity: item["id"]?.string ?? "")
            case .group(let item): try await model.delete(group: item["id"]?.string ?? "")
            case .circuit(let item): try await model.archive(circuit: item["id"]?.string ?? "")
            }
        }
    }

    private func deleteTitle(_ target: Deleting) -> String {
        switch target {
        case .group: "Delete Activity Group"
        case .circuit: "Delete Circuit"
        case .activity: "Delete Activity"
        }
    }

    private func deleteButton(_ target: Deleting) -> String { if case .group = target { "Delete Group" } else { "Delete" } }

    private func deleteMessage(_ target: Deleting) -> String {
        switch target {
        case .activity(let item): "Are you sure you want to delete \"\(item["name"]?.string ?? "")\"? This cannot be undone."
        case .group(let item): "Are you sure you want to delete \"\(item["name"]?.string ?? "")\"? Nested groups will be deleted. Activities will become ungrouped."
        case .circuit(let item): "Delete \"\(item["name"]?.string ?? "")\"? Sessions that ran it keep their results."
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { failure = nil; try await action() } catch { failure = OnlineAction.message(error) } }
    }
}

/// ActivityCard.module.css's tile.
struct CatalogueCard<Indicators: View, Actions: View>: View {
    let name: String
    let description: String?
    /// Opens the item: the card's tap, and VoiceOver's on its name (not on the whole card, whose buttons keep
    /// their own actions).
    let open: () -> Void
    let usage: String
    @ViewBuilder let indicators: Indicators
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            VStack(alignment: .leading, spacing: 3) {
                // .cardTitle is the card's heading.
                Text(name).font(Metric.font("base", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityAction(.default, open)
                if let description, !description.isEmpty {
                    Text(description).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                }
                Text(usage).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
            }
            FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: 4) { indicators }
            Rectangle().fill(Palette.border).frame(height: 1).padding(.top, Metric.spacing("2xs"))
            HStack(spacing: Metric.spacing("sm")) {
                Spacer(minLength: 0)
                actions
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

/// `.indicator`: a pill naming a mode or metric.
struct Indicator: View {
    let text: String
    let color: ThemeColor
    var filled = false

    var body: some View {
        Text(text).font(Metric.font("2xs", weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, Metric.spacing("xs"))
            .background(filled ? Palette.cardAlt : Palette.input, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
    }
}

/// `.ghostAction`: Duplicate under a card.
struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, Metric.spacing("md")).frame(minHeight: ActivitiesWeb.cardActionSize)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ActivitiesWeb.hairline))
            .opacity(configuration.isPressed ? ActivitiesWeb.pressedOpacity : 1)
    }
}

/// `.editGroupBtn`: compact 28pt group header button on mobile.
struct GroupButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Metric.font("xs")).foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, Metric.spacing("sm")).frame(minHeight: ActivitiesWeb.groupActionSize)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .opacity(configuration.isPressed ? ActivitiesWeb.pressedOpacity : 1)
    }
}

private enum ActivitiesWeb {
    static let headerGap: CGFloat = 10 // web: client/src/pages/ManageActivities.module.css .inlineBlock2
    static let collapseSize: CGFloat = 24 // web: client/src/pages/ManageActivities.module.css .inlineBlock3
    static let collapseTint: Double = 0.05 // web: client/src/pages/ManageActivities.module.css .inlineBlock3
    static let rootTitleSize: CGFloat = 20 // web: client/src/pages/ManageActivities.module.css .groupTitleRoot
    static let nestedTitleSize: CGFloat = 18 // web: client/src/pages/ManageActivities.module.css .groupTitleNested
    static let groupActionSize: CGFloat = 28 // web: client/src/pages/ManageActivities.module.css .deleteGroupBtn / .moveBtn
    static let groupTrashIcon: CGFloat = 13 // web: client/src/pages/ManageActivities.jsx TrashIcon
    static let cardActionSize: CGFloat = 36 // web: client/src/components/ActivityCard.module.css .ghostAction / .deleteAction
    static let cardTrashIcon: CGFloat = 14 // web: client/src/components/ActivityCard.jsx TrashIcon
    static let disabledOpacity: Double = 0.3 // web: client/src/pages/ManageActivities.module.css .moveBtn:disabled
    static let pressedOpacity: Double = 0.7 // web: client/src/components/ActivityCard.module.css .ghostAction
    static let hairline: CGFloat = 1 // web: client/src/components/ActivityCard.module.css .ghostAction border
}
