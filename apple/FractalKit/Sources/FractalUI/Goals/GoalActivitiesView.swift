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
                        .accessibilityLabel("Inherit activities from the parent goal")
                        .accessibilityAddTraits(inherits ? .isSelected : [])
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
            } else if tree.roots.isEmpty && tree.ungrouped.isEmpty {
                Text("No activities associated yet. Click below to browse and add activities.")
                    .font(Metric.font("sm")).foregroundStyle(Palette.textMuted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).padding(Metric.spacing("xl"))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            } else {
                ForEach(tree.roots) { node in groupContainer(node, groups: groups, nested: false, linkedAncestor: false) }
                if !tree.ungrouped.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("UNGROUPED").font(Metric.font("sm", weight: .medium)).tracking(0.5).foregroundStyle(Palette.textMuted)
                        grid(tree.ungrouped, groups: groups)
                    }
                    .padding(.vertical, 15).padding(.horizontal, 17)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
                    .padding(.bottom, Metric.spacing("sm"))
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

    private func toggle(_ id: String, _ isCollapsed: Bool) {
        if isCollapsed { collapsed.remove(id) } else { collapsed.insert(id) }
    }

    private func remove(_ activity: JSONValue, groups: [JSONValue]) {
        run { show(try await model.remove(activity, groups: groups)) }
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
                        Text(linked ? "Linked" : "Unlinked").font(Metric.font(size: 10))
                            .foregroundStyle(linked ? Palette.textSecondary : Palette.textMuted)
                        GroupSwitch(on: linked, color: Color(hex: color),
                                    thumb: Color(hex: ThemeColors.textColor(on: color))) {
                            let id = node.id, name = node.name
                            run {
                                if linked {
                                    try await model.unlinkGroup(id, groups: groups)
                                    show("Unlinked activity group \"\(name)\"")
                                } else {
                                    try await model.linkGroup(id)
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
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        ForEach(node.children) { child in
                            groupContainer(child, groups: groups, nested: true, linkedAncestor: linked || linkedAncestor)
                        }
                    }
                    .padding(.leading, Metric.spacing("sm"))
                }
                if !node.activities.isEmpty { grid(node.activities, groups: groups) }
            }
        }
        .padding(.vertical, 15).padding(.horizontal, 17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1))
        .padding(.bottom, nested ? 0 : 8))
    }

    /// .activityGrid: one column on phones (≤480), else cards at least 180 wide.
    @ViewBuilder private func grid(_ activities: [JSONValue], groups: [JSONValue]) -> some View {
        let columns = viewport.atMost(480) ? [GridItem(.flexible(), spacing: Metric.spacing("sm"))] : [GridItem(.adaptive(minimum: 180), spacing: Metric.spacing("sm"))]
        LazyVGrid(columns: columns, alignment: .leading, spacing: Metric.spacing("sm")) {
            ForEach(activities, id: \.self) { activity in miniCard(activity, groups: groups) }
        }
    }

    /// ActivityMiniCard: the name (an arrow when only inherited), × for a direct association, and where it
    /// also comes from.
    private func miniCard(_ activity: JSONValue, groups: [JSONValue]) -> some View {
        let direct = GoalActivitiesModel.isDirect(activity)
        let fromChildren = activity["inherited_from_children"]?.bool == true
        let fromParent = activity["inherited_from_parent"]?.bool == true
        let inheritedOnly = !direct && (fromChildren || fromParent)
        let protected = model.protectedByGroup(activity, groups: groups)
        let sources = activity["inherited_source_goal_names"]?.array?.compactMap(\.string) ?? []
        let childLabel = sources.count > 1 ? "↑ Also inherited from \(sources.count) child goals"
            : sources.first.map { "↑ Also inherited from \($0)" } ?? "↑ Also inherited from a child goal"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                HStack(spacing: 6) {
                    if inheritedOnly {
                        Image(systemName: fromParent ? "arrow.down" : "arrow.up").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Palette.textSecondary).opacity(0.7)
                    }
                    Text(activity["name"]?.string ?? "").font(Metric.font("sm", weight: .semibold))
                        .foregroundStyle(inheritedOnly ? Palette.textSecondary : Palette.textPrimary)
                        .lineHeight(13, 16.9).lineLimit(1).truncationMode(.tail)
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
                    .accessibilityLabel(fromChildren ? "Remove direct association" : "Remove association")
                }
            }
            if protected { note("Included via linked group", fill: Palette.input) }
            if direct && fromChildren { note(childLabel, fill: Color.black.opacity(0.04)) }
            if direct && fromParent { note("↓ Also inherited from parent goal", fill: Color.black.opacity(0.04)) }
            if inheritedOnly { note(fromParent ? "↓ inherited from parent" : "↑ inherited from child", fill: Color.black.opacity(0.04)) }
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
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var selectedIds: Set<String> = []
    @State private var creatingActivity = false
    @State private var copySeed: JSONValue? = nil
    @State private var creatingGroup = false
    @State private var newGroupName = ""

    private enum Layout {
        static let dividerHeight: CGFloat = 1 // web: client/src/components/atoms/Modal.module.css .header
        static let buttonRadius: CGFloat = 6 // web: client/src/components/activityPicker/ActivityPicker.module.css .footerButton
        static let disabledOpacity: Double = 0.5 // web: client/src/components/atoms/Button.module.css .button
    }

    var body: some View {
        let associated = Set(model.activities.compactMap { $0["id"]?.string })
        let available = goalModel.activities.values.filter { !associated.contains($0["id"]?.string ?? "") }

        VStack(alignment: .leading, spacing: 0) {
            Text("Available Activities & Groups")
                .font(Metric.font("sm", weight: .bold))
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Metric.spacing("lg"))
                .padding(.vertical, Metric.spacing("md"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: Layout.dividerHeight) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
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
            }

            HStack(spacing: Metric.spacing("sm")) {
                footerButton("Cancel", primary: false, action: close)
                footerButton("Clear", primary: false) { selectedIds = [] }
                    .disabled(selectedIds.isEmpty)
                    .opacity(selectedIds.isEmpty ? Layout.disabledOpacity : 1)
                footerButton("Add Selected", primary: true) {
                    let ids = Array(selectedIds)
                    guard !ids.isEmpty else { return }
                    run {
                        try await model.associate(ids)
                        model.show("Added \(ids.count) item\(ids.count == 1 ? "" : "s")")
                        close()
                    }
                }
                .disabled(selectedIds.isEmpty)
                .opacity(selectedIds.isEmpty ? Layout.disabledOpacity : 1)
            }
            .padding(Metric.spacing("md"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: Layout.dividerHeight) }
        }
        .background(Palette.card)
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

    private func footerButton(_ label: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(Metric.font("md", weight: .semibold))
                .foregroundStyle(primary ? AnyShapeStyle(Color.white) : AnyShapeStyle(Palette.textPrimary))
                .frame(maxWidth: .infinity, minHeight: ComponentSpecs.buttonSecondarySm.root.height)
                .background(primary ? Palette.brand : Palette.card, in: RoundedRectangle(cornerRadius: Layout.buttonRadius))
                .overlay(RoundedRectangle(cornerRadius: Layout.buttonRadius).strokeBorder(primary ? Palette.brand : Palette.border, lineWidth: Layout.dividerHeight))
        }
        .buttonStyle(.plain)
    }
}

/// The Switch atom at its touch size (48×28), filled with the goal's colour when on.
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
                    Circle().fill(on ? AnyShapeStyle(thumb) : AnyShapeStyle(Palette.textSecondary)).frame(width: 20, height: 20).padding(Metric.spacing("xs"))
                }
                .frame(width: 48, height: 28)
                .animation(.easeOut(duration: 0.16), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
