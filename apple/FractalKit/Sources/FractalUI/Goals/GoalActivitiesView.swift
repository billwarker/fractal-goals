import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The Activities tab's counts (ActivityAssociator.jsx's embedded header): Total | Direct | Children |
/// Parent, with the parent-inheritance checkbox, over the goal's colour.
struct GoalActivitiesCounts: View {
    let model: GoalActivitiesModel
    let hasParent: Bool
    let inherits: Bool
    let color: Color
    let setInherits: (Bool) -> Void

    private static let checkSize: CGFloat = 14 // web: client/src/components/goalDetail/ActivityAssociator.module.css .inheritCheckboxInput

    var body: some View {
        let counts = model.counts
        let items: [(Int, String)] = [(counts.total, "Total"), (counts.direct, "Direct"), (counts.children, "Children"),
                                      (counts.parent, "Parent")]
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 5) {
                    Text("\(item.0)").foregroundStyle(color)
                    Text(item.1).foregroundStyle(Palette.textPrimary)
                    if index == 3 && hasParent {
                        Button { setInherits(!inherits) } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(inherits ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(inherits ? Palette.brand : Palette.textMuted, lineWidth: 1))
                                .overlay {
                                    if inherits { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white) }
                                }
                                .frame(width: Self.checkSize, height: Self.checkSize)
                                .contentShape(Rectangle().inset(by: -15))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Inherit the parent goal’s activities")
                        .accessibilityAddTraits(inherits ? [.isToggle, .isSelected] : .isToggle)
                    }
                }
                .font(Metric.font("2xs", weight: .bold))
                .frame(minHeight: 20)
                .padding(.leading, index == 0 ? 0 : 12)
                .padding(.trailing, index == items.count - 1 ? 0 : 12)
                .overlay(alignment: .trailing) {
                    if index < items.count - 1 { Rectangle().fill(ColorMix("color-border", 72, "transparent")).frame(width: 1) }
                }
                .opacity(0.9)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// ActivityAssociator.jsx (embedded): the goal's activities in their group containers, each group's
/// link switch, removing a direct association, and the picker from the footer's "+ Associate Activities".
/// @web goalDetail/ActivityAssociator
struct GoalActivitiesView: View {
    let model: GoalActivitiesModel
    let goalModel: GoalDetailModel
    let color: String
    let run: (@escaping () async throws -> Void) -> Void
    @State private var collapsed: Set<String> = []
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport

    var body: some View {
        let groups = goalModel.groups
        let tree = model.tree(groups: groups)
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            if let stale = model.stale ? "Showing what this phone kept. Connect to refresh." : nil { Text(stale).font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            if let notice = model.notice {
                Text(notice).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                    .transition(.opacity)
            }
            if !model.loaded {
                EmptyView()
            } else if tree.roots.isEmpty && tree.ungrouped.isEmpty && model.oneOffActivities.isEmpty {
                Text("No activities associated yet. Click below to browse and add activities.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(Metric.spacing("xl"))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            } else {
                ForEach(tree.roots) { node in groupContainer(node, groups: groups, nested: false, linkedAncestor: false) }
                if !tree.ungrouped.isEmpty { listBox("UNGROUPED", tree.ungrouped, groups: groups) }
                // OneOffActivitiesSection.jsx: one-off links on the goal or a descendant, read-only, in the same box.
                if !model.oneOffActivities.isEmpty {
                    listBox("LOGGED ONE-OFF", model.oneOffActivities, groups: groups, oneOff: true)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Logged one-off")
                }
            }
        }
        .padding(.top, 10)
        .task { await model.load() }
    }

    private func show(_ text: String) { model.show(text) }

    /// .ungroupedContainer: a titled box of mini cards (Ungrouped, and "Logged one-off").
    private func listBox(_ title: String, _ activities: [JSONValue], groups: [JSONValue], oneOff: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Metric.font("sm", weight: .medium)).tracking(0.5).foregroundStyle(Palette.textMuted)
                .accessibilityAddTraits(.isHeader)
            grid(activities, groups: groups, oneOff: oneOff)
        }
        .padding(.vertical, 15).padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .padding(.bottom, Metric.spacing("sm"))
    }

    /// toLocaleDateString(undefined, { month: 'short', day: 'numeric' }).
    static func linkedDate(_ iso: String) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let date = formatter.date(from: iso) ?? plain.date(from: iso) else { return iso }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Whether every activity under a group reaches the goal only by inheritance.
    private static func holdsOnlyInherited(_ node: GoalActivitiesModel.GroupNode) -> Bool {
        node.activities.allSatisfy { $0["has_direct_association"]?.bool == false } && node.children.allSatisfy(holdsOnlyInherited)
    }

    private func toggle(_ id: String, _ isCollapsed: Bool) {
        if isCollapsed { collapsed.remove(id) } else { collapsed.insert(id) }
    }

    private func remove(_ activity: JSONValue, groups: [JSONValue]) {
        run {
            // A draft's threshold isn't saved yet, and is checked when the goal is.
            let condition = model.isDraft ? nil : GoalDetailModel.field(goalModel.goal, "condition")?["activity_definition_id"]?.string
            show(try await model.remove(activity, groups: groups, conditionActivityId: condition))
            Haptics.remove()
        }
    }

    /// ActivityGroupContainer: "−"/"+", the name and count, the link switch, then subgroups and activities.
    private func groupContainer(_ node: GoalActivitiesModel.GroupNode, groups: [JSONValue], nested: Bool, linkedAncestor: Bool) -> AnyView {
        let isCollapsed = collapsed.contains(node.id)
        let linked = model.isLinked(node.id)
        return AnyView(VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: Metric.spacing("sm")) {
                Text(isCollapsed ? "+" : "−").font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                    .frame(width: 22, height: 22)
                    .background(ThemeColor("color-bg-hover"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                Text(node.name).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    // VoiceOver folds the group by its name; the row's switch keeps its own action.
                    .accessibilityAddTraits(.isButton)
                    .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
                    .accessibilityAction(.default) { toggle(node.id, isCollapsed) }
                Text("(\(node.totalCount))").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                Spacer(minLength: 6)
                if linked || !linkedAncestor {
                    HStack(spacing: 6) {
                        // Shown only because a child or the parent tracks its activities: "Inherited".
                        Text(linked ? "Linked" : node.totalCount > 0 && Self.holdsOnlyInherited(node) ? "Inherited" : "Unlinked").font(Metric.font(size: 10))
                            .foregroundStyle(linked ? Palette.textSecondary : Palette.textMuted)
                            .fixedSize()
                        GroupSwitch(on: linked, color: Color(hex: color),
                                    thumb: Color(hex: ThemeColors.textColor(on: color))) {
                            let id = node.id, name = node.name
                            run {
                                if linked {
                                    try await model.unlinkGroup(id, groups: groups)
                                    Haptics.remove()
                                    show("Unlinked activity group \"\(name)\"")
                                } else {
                                    try await model.linkGroup(id)
                                    Haptics.add()
                                    show("Linked activity group \"\(name)\"")
                                }
                            }
                        }
                        .accessibilityLabel("Link group \"\(node.name)\" to this goal")
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { toggle(node.id, isCollapsed) }
            if !isCollapsed {
                if !node.children.isEmpty {
                    // Subgroups keep the outer card's width: no indent, each a band across it.
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(node.children) { child in
                            groupContainer(child, groups: groups, nested: true, linkedAncestor: linked || linkedAncestor)
                        }
                    }
                }
                if !node.activities.isEmpty { grid(node.activities, groups: groups) }
            }
        }
        .padding(.vertical, GroupWeb.padV).padding(.horizontal, GroupWeb.padH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(GroupBox(nested: nested)))
    }

    /// .activityGrid: one column on phones (≤480), else cards at least 180 wide.
    @ViewBuilder private func grid(_ activities: [JSONValue], groups: [JSONValue], oneOff: Bool = false) -> some View {
        let columns = viewport.atMost(480) ? [GridItem(.flexible(), spacing: Metric.spacing("sm"))] : [GridItem(.adaptive(minimum: 180), spacing: Metric.spacing("sm"))]
        LazyVGrid(columns: columns, alignment: .leading, spacing: Metric.spacing("sm")) {
            ForEach(activities, id: \.self) { activity in miniCard(activity, groups: groups, oneOff: oneOff) }
        }
    }

    /// ActivityMiniCard: the name (an arrow when only inherited), × for a direct association, and where it
    /// also comes from.
    /// `oneOff`: a "Logged one-off" card, dashed like an inherited one, with its one-off caption and no ×.
    private func miniCard(_ activity: JSONValue, groups: [JSONValue], oneOff: Bool = false) -> some View {
        let direct = !oneOff && GoalActivitiesModel.isDirect(activity)
        let fromChildren = activity["inherited_from_children"]?.bool == true
        let fromParent = activity["inherited_from_parent"]?.bool == true
        let inheritedOnly = oneOff || (!direct && (fromChildren || fromParent))
        let protected = !oneOff && model.protectedByGroup(activity, groups: groups)
        let sources = activity["inherited_source_goal_names"]?.array?.compactMap(\.string) ?? []
        let childLabel = sources.count > 1 ? "↑ Also inherited from \(sources.count) child goals"
            : sources.first.map { "↑ Also inherited from \($0)" } ?? "↑ Also inherited from a child goal"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                HStack(spacing: 6) {
                    if inheritedOnly && !oneOff {
                        Image(systemName: fromParent ? "arrow.down" : "arrow.up").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Palette.textSecondary).opacity(0.7)
                    }
                    Text(activity["name"]?.string ?? "").font(Metric.font("sm", weight: .semibold))
                        .foregroundStyle(inheritedOnly ? Palette.textSecondary : Palette.textPrimary)
                        .lineHeight(13, 16.9).lineLimit(1).truncationMode(.tail)
                        .accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if direct && !protected {
                    Button { remove(activity, groups: groups) } label: {
                        SessionCardView.CloseMark().stroke(Palette.textMuted, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                            .frame(width: 10, height: 10).padding(Metric.spacing("2xs"))
                            .contentShape(Rectangle().inset(by: -15))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(activity["name"]?.string ?? "activity")")
                }
            }
            if protected { note("Included via linked group", fill: Palette.input) }
            if direct && fromChildren { note(childLabel, fill: Color.black.opacity(0.04)) }
            if direct && fromParent { note("↓ Also inherited from parent goal", fill: Color.black.opacity(0.04)) }
            if let badge = oneOff ? GoalActivitySources.oneOffCaption(activity, formatDate: Self.linkedDate)
                : inheritedOnly ? GoalActivitySources.inheritedCaption(activity) : nil {
                note(badge, fill: Color.black.opacity(0.04))
            }
        }
        .padding(.vertical, 11).padding(.horizontal, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: inheritedOnly ? [4, 3] : [])))
        .opacity(inheritedOnly ? 0.75 : 1)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String, fill: some ShapeStyle) -> some View {
        Text(text).font(Metric.font(size: 9)).foregroundStyle(Palette.textMuted)
            .padding(.vertical, 1).padding(.horizontal, 5)
            .background(fill, in: RoundedRectangle(cornerRadius: 3))
    }
}

/// What is ticked in the activity picker, until it is added.
struct ActivityPickerSelection: Equatable {
    var activities: Set<String> = []
    var groups: Set<String> = []
    var count: Int { activities.count + groups.count }

    /// formatActivityPickerSelectionSummary.
    var summary: String {
        guard count > 0 else { return "None selected" }
        return [activities.isEmpty ? nil : "\(activities.count) \(activities.count == 1 ? "activity" : "activities")",
                groups.isEmpty ? nil : "\(groups.count) group\(groups.count == 1 ? "" : "s")"].compactMap { $0 }.joined(separator: ", ")
    }
}

/// ActivityAssociator's discovery area: "Available Activities & Groups", starting from the parent goal's, with
/// search, folders, and making or copying an activity. On a goal its buttons are the panel's footer (GoalDetailView);
/// creating one, they close its card and it folds away.
/// @web goalDetail/ActivityAssociator
struct GoalActivitiesPicker: View {
    let model: GoalActivitiesModel
    let goalModel: GoalDetailModel
    @Binding var selection: ActivityPickerSelection
    /// Folded to its heading; nil when it can't be.
    var minimized: Binding<Bool>?
    /// Whether its buttons close its card; otherwise they are the panel's footer.
    var ownFooter = false
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(AppModel.self) private var app
    @State private var building: Building?
    @State private var creatingGroup = false
    @State private var newGroupName = ""
    @State private var showAll = false

    private struct Building: Identifiable {
        let id = UUID()
        let seed: JSONValue?
    }

    private enum Layout {
        static let hairline: CGFloat = 1 // web: client/src/components/activityPicker/ActivityPicker.module.css .panel
        static let card = "activity-picker-card"
        static let chevronBox: CGFloat = 28 // web: client/src/components/activityPicker/ActivityPicker.module.css .collapseButton
        static let rowGap: CGFloat = 14 // web: client/src/components/activityPicker/ActivityPicker.module.css .stickyHeader
        static let chevronSize: CGFloat = 16 // web: client/src/components/activityPicker/ActivityPickerHeader.jsx
    }

    var body: some View {
        let scope = model.parentScope
        let linked = Set(model.activities.filter(GoalActivitiesModel.isDirect).compactMap { $0["id"]?.string })
        // What the filter would show: the parent's activities (and groups) this goal doesn't have yet.
        let offered = goalModel.activities.keys.filter { scope.activityIds.contains($0) && !linked.contains($0) }.count
        let offers = offered > 0 || scope.groupIds.contains { !model.isLinked($0) }
        let filtered = offers && !showAll
        let activities = goalModel.activities.values.filter { activity in
            let id = activity["id"]?.string ?? ""
            return !linked.contains(id) && (!filtered || scope.activityIds.contains(id))
        }
        let groups = goalModel.groups.filter { group in
            let id = group["id"]?.string ?? ""
            return !model.isLinked(id) && (!filtered || scope.groupIds.contains(id))
        }
        let open = minimized?.wrappedValue != true

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Layout.rowGap) {
                heading(offered: offers ? offered : nil, filtered: filtered, open: open)
                if open, creatingGroup { groupCreator }
                FGActivitySelector(
                    activities: Array(activities), groups: groups,
                    selectedActivityIds: $selection.activities,
                    groupSelectionLabel: "Link Group", groupSelectedLabel: "Linked",
                    onCreateActivity: { building = Building(seed: nil) },
                    onCopyActivity: { building = Building(seed: $0) },
                    onCreateGroup: { creatingGroup.toggle() },
                    footerInset: Metric.spacing("lg"),
                    selectedGroupIds: $selection.groups,
                    folded: minimized
                )
            }
            .padding(Metric.spacing("lg"))
            if open, ownFooter { footer }
        }
        .coordinateSpace(.named(Layout.card))
        .clipShape(RoundedRectangle(cornerRadius: Metric.radius("md")))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: Layout.hairline))
        .fgModal(item: $building) { build in
            let library = ActivitiesModel(app: app, rootId: goalModel.rootId)
            ActivityBuilderSheet(model: library, editing: nil, seed: build.seed, copy: build.seed != nil, onCreated: { activity in
                run {
                    try await model.adopt(activity: activity)
                    model.show("Added “\(activity["name"]?.string ?? "")”")
                }
            })
            .task { await library.observe() }
        }
    }

    /// Links what is ticked, and says so.
    static func add(_ selection: Binding<ActivityPickerSelection>, to model: GoalActivitiesModel,
                    run: (@escaping () async throws -> Void) -> Void, then done: @escaping () -> Void = {}) {
        let chosen = selection.wrappedValue
        guard chosen.count > 0 else { return }
        run {
            model.show(try await model.associate(Array(chosen.activities), groupIds: Array(chosen.groups)))
            Haptics.add()
            selection.wrappedValue = .init()
            done()
        }
    }

    /// The title with the chevron in the corner, and the filter on a row of its own.
    private func heading(offered: Int?, filtered: Bool, open: Bool) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                title
                Spacer(minLength: 0)
                chevron(open)
            }
            if let offered { filterToggle(offered, filtered) }
        }
    }

    /// The picker's own buttons, closing its card. They stay in reach at the bottom of the scroller while the list
    /// runs on below it, as the web's sticky footer does.
    private var footer: some View {
        let nothing = selection.count == 0
        let fold = { selection = .init(); minimized?.wrappedValue = true }
        return ActivityPickerFooter(
            summary: selection.summary, clearTitle: "Clear", clearDisabled: nothing, clear: { selection = .init() },
            cancel: fold, confirmTitle: "Add Selected (\(selection.count))", confirmDisabled: nothing,
            confirm: { Self.add($selection, to: model, run: run) { minimized?.wrappedValue = true } })
            .background(Palette.card)
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: Layout.hairline) }
            .visualEffect { content, proxy in
                let overrun = (proxy.bounds(of: .scrollView)?.maxY ?? proxy.size.height) - proxy.size.height
                // No higher than the card's own top.
                let highest = -proxy.frame(in: .named(Layout.card)).minY
                return content.offset(y: min(0, max(overrun, highest)))
            }
    }

    private var title: some View {
        FGText("Available Activities & Groups", size: .sm, weight: .bold).accessibilityAddTraits(.isHeader)
    }

    private func filterToggle(_ offered: Int, _ filtered: Bool) -> some View {
        Button { showAll = filtered } label: {
            HStack(spacing: Metric.spacing("sm")) {
                PickerCheck(checked: filtered)
                FGText("Parent activities (\(offered))", size: .xs, tone: .secondary).fixedSize()
            }
            .contentShape(Rectangle().inset(by: -Metric.spacing("sm")))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(filtered ? [.isToggle, .isSelected] : .isToggle)
    }

    @ViewBuilder private func chevron(_ open: Bool) -> some View {
        if let minimized {
            Button { minimized.wrappedValue = open } label: {
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .font(.system(size: Layout.chevronSize, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: Layout.chevronBox, height: Layout.chevronBox)
                    .contentShape(Rectangle().inset(by: -Metric.spacing("sm"))) // a 44pt target
            }
            .buttonStyle(.plain)
            .accessibilityLabel(open ? "Minimize activity selector" : "Expand activity selector")
        }
    }

    private var groupCreator: some View {
        HStack(spacing: Metric.spacing("sm")) {
            FGTextField("New group name", text: $newGroupName, placeholder: "New group name", size: .sm, labelHidden: true)
            Button("Create Group") {
                let name = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
                run {
                    guard try await model.createGroup(named: name) != nil else { return }
                    Haptics.add()
                    model.show("Created group \"\(name)\"")
                    newGroupName = ""
                    creatingGroup = false
                }
            }
            .buttonStyle(.fg(.primary, size: .sm))
            .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }
}

/// The Switch atom at its touch size (48×28), filled with the goal's colour when on.
/// .groupContainer: a card; nested (.groupContainerNested), a band across its parent's full width (out through
/// the parent's padding) under a hairline, so deeper groups don't narrow.
private struct GroupBox: ViewModifier {
    let nested: Bool

    func body(content: Content) -> some View {
        if nested {
            content
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: SidePaneWeb.hairline) }
                .padding(.horizontal, -GroupWeb.padH)
        } else {
            content
                .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline))
                .padding(.bottom, Metric.spacing("sm"))
        }
    }
}

enum GroupWeb {
    static let padV: CGFloat = 14 // web: client/src/components/goalDetail/ActivityAssociator.module.css .groupContainer
    static let padH: CGFloat = 16 // web: client/src/components/goalDetail/ActivityAssociator.module.css .groupContainer (--spacing-lg)
    static let switchWidth: CGFloat = 36 // web: client/src/components/goalDetail/ActivityAssociator.module.css .groupSwitch (touch)
    static let switchHeight: CGFloat = 20 // web: client/src/components/goalDetail/ActivityAssociator.module.css .groupSwitch (touch)
    static let thumb: CGFloat = 16 // web: client/src/components/goalDetail/ActivityAssociator.module.css .groupSwitch > span (touch)
}

private struct GroupSwitch: View {
    let on: Bool
    let color: Color
    let thumb: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Capsule().fill(on ? AnyShapeStyle(color) : AnyShapeStyle(ThemeColor("color-toggle-track")))
                .overlay(Capsule().strokeBorder(on ? AnyShapeStyle(color) : AnyShapeStyle(Palette.textMuted), lineWidth: 1))
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? AnyShapeStyle(thumb) : AnyShapeStyle(Palette.textSecondary)).frame(width: GroupWeb.thumb, height: GroupWeb.thumb)
                        .padding(Metric.spacing("2xs"))
                }
                .frame(width: GroupWeb.switchWidth, height: GroupWeb.switchHeight)
                .frame(minHeight: 44) // still a thumb-sized target
                .contentShape(Rectangle())
                .animation(.easeOut(duration: 0.16), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
