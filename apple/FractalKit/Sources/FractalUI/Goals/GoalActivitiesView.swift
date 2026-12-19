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
                                .frame(width: 14, height: 14)
                                .contentShape(Rectangle().inset(by: -15))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("")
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
    @State private var pendingRemoval: JSONValue?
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
        .alert("Remove Activity?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Remove Activity", role: .destructive) {
                if let activity = pendingRemoval { remove(activity, groups: groups) }
            }
        } message: {
            Text("This goal completes on this activity. Once it’s unlinked, its sessions stop counting toward the goal unless you link them one by one.")
        }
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
            show(try await model.remove(activity, groups: groups))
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
                    Button {
                        let conditionActivity = GoalDetailModel.field(goalModel.goal, "condition")?["activity_definition_id"]?.string
                        if let conditionActivity, conditionActivity == activity["id"]?.string {
                            pendingRemoval = activity
                        } else {
                            remove(activity, groups: groups)
                        }
                    } label: {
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

/// @web goalDetail/ActivityAssociator
/// Native `ActivityAssociator` inside Goal Detail → Activities: group browsing, search,
/// "+ Create New Activity Definition", "+ Copy Existing Activity Definition", "+ Create New Group",
/// and Cancel / Clear / Add Selected footer.
struct GoalActivitiesPicker: View {
    let model: GoalActivitiesModel
    let goalModel: GoalDetailModel
    @Binding var selectedIds: Set<String>
    let run: (@escaping () async throws -> Void) -> Void
    @Environment(AppModel.self) private var app
    @State private var creatingActivity = false
    @State private var copySeed: JSONValue? = nil
    @State private var creatingGroup = false
    @State private var newGroupName = ""

    private enum Layout {
        static let dividerHeight: CGFloat = 1 // web: client/src/components/atoms/Modal.module.css .header
    }

    var body: some View {
        let associated = Set(model.activities.compactMap { $0["id"]?.string })
        let available = goalModel.activities.values.filter { !associated.contains($0["id"]?.string ?? "") }

        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text("Available Activities & Groups")
                .font(Metric.font("sm", weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)

            if creatingGroup {
                HStack(spacing: Metric.spacing("sm")) {
                    TextField("New group name", text: $newGroupName)
                        .font(Metric.font("sm"))
                        .padding(.horizontal, Metric.spacing("sm"))
                        .frame(height: ComponentSpecs.inputSm.root.height)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border))
                    Button("Create") {
                        let trimmed = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        run {
                            let created = try await OnlineAction.send(app, "POST", "\(goalModel.rootId)/activity-groups",
                                                                      body: ["name": .string(trimmed)])
                            if let id = created?["id"]?.string { try await model.linkGroup(id) }
                            Haptics.add()
                            newGroupName = ""; creatingGroup = false
                            await app.syncNow()
                        }
                    }
                    .font(Metric.font("xs", weight: .bold))
                    .foregroundStyle(Palette.brand)
                    .buttonStyle(.plain)
                }
            }

            FGActivitySelector(
                activities: available,
                groups: goalModel.groups,
                selectedActivityIds: $selectedIds,
                allowGroupSelection: true,
                groupSelectionLabel: "Link Group",
                groupSelectedLabel: "Linked",
                columns: 1,
                onCreateActivity: { creatingActivity = true },
                onCopyActivity: { activity in copySeed = activity },
                onCreateGroup: { creatingGroup.toggle() }
            )
        }
        .padding(Metric.spacing("lg"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: Layout.dividerHeight))
        .padding(.top, Metric.spacing("sm"))
        .fgModal(isPresented: $creatingActivity) {
            let actModel = ActivitiesModel(app: app, rootId: goalModel.rootId)
            ActivityBuilderSheet(model: actModel, editing: nil, seed: nil, copy: false)
                .task { await actModel.observe() }
        }
        .fgModal(isPresented: Binding(get: { copySeed != nil }, set: { if !$0 { copySeed = nil } })) {
            if let activity = copySeed {
                let actModel = ActivitiesModel(app: app, rootId: goalModel.rootId)
                ActivityBuilderSheet(model: actModel, editing: nil, seed: activity, copy: true)
                    .task { await actModel.observe() }
            }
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
