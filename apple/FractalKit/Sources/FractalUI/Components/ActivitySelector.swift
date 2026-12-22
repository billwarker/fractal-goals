import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

enum FGActivitySelectionMode {
    case single
    case multiple
}

/// @web activityPicker/ActivityPicker
/// @web common/ActivitySelectorPanel
/// Shared activity-and-group selector matching the web's `ActivityPicker` + `ActivitySelectorPanel`:
/// group browsing (groups first, ungrouped last, drill in & back), cross-group search, whole-group
/// selection ("Use Group" / "Select all" / "Link Group"), optional Activities / Activity Circuits
/// toggle, and optional create/copy actions.
struct FGActivitySelector: View {
    let activities: [JSONValue]
    let groups: [JSONValue]
    var circuits: [JSONValue] = []
    @Binding var selectedActivityIds: Set<String>
    var selectedCircuitIds: Binding<Set<String>>? = nil
    var selectionMode: FGActivitySelectionMode = .multiple
    var allowGroupSelection = true
    var groupSelectionLabel = "Select all"
    var groupSelectedLabel = "All selected"
    var searchPlaceholder = "Search activities..."
    var showTypeToggle = false
    var columns = 1
    var onSelectActivity: ((JSONValue) -> Void)? = nil
    var onSelectCircuit: ((JSONValue) -> Void)? = nil
    var onCreateActivity: (() -> Void)? = nil
    /// ActivitySelectorPanel's create action while circuits are shown ("+ Create New Activity Circuit").
    var onCreateCircuit: (() -> Void)? = nil
    /// "+ Copy Existing Activity Circuit": a circuit chosen in copy mode, to duplicate into a new one.
    var onCopyCircuit: ((JSONValue) -> Void)? = nil
    var onCopyActivity: ((JSONValue) -> Void)? = nil
    var onCreateGroup: (() -> Void)? = nil
    /// The padding around this selector, which the rule over its actions crosses to the panel's edges.
    var footerInset: CGFloat = Metric.spacing("md")
    /// The group it opens in (ActivitySelectorPanel's initialBrowseGroupId: a template section's default group).
    var initialBrowseGroupId: String? = nil
    /// A group's own action in place of selecting its activities ("Set as Default"), and the group it's done for.
    var onSelectGroup: ((JSONValue) -> Void)? = nil
    var selectedGroupId: String? = nil
    /// Groups chosen whole ("Link Group"), alongside single activities rather than in place of them.
    var selectedGroupIds: Binding<Set<String>>? = nil
    /// Close action rendered in the picker header row ("Close activity picker"), matching ActivityPickerHeader.
    var onClose: (() -> Void)? = nil
    var banner: AnyView? = nil
    /// Pins the header and search bar above an internal scroll area for the list and actions.
    var scrollable = false
    var maxScrollHeight: CGFloat? = nil
    var markRegion = true
    /// Folded to its search; typing in it opens the rest (ActivityPicker's `minimized`).
    var folded: Binding<Bool>? = nil

    @State private var search = ""
    @State private var browseGroupId: String? = nil
    @State private var openedInitialGroup = false
    @State private var activeTab = "activities"
    @State private var copyMode = false

    private enum Layout {
        static let searchRadius: CGFloat = 6 // web: client/src/components/activityPicker/ActivityPicker.module.css .searchInput
        static let searchPadX: CGFloat = 14 // web: client/src/components/activityPicker/ActivityPicker.module.css .searchInput
        static let rowRadius: CGFloat = 8 // web: client/src/components/activityPicker/ActivityPicker.module.css .activityRow
        static let cardMinHeight: CGFloat = 74 // web: client/src/components/activityPicker/ActivityPicker.module.css .activityCard
        static let cardMinWidth: CGFloat = 169 // web: client/src/components/activityPicker/ActivityPicker.module.css .grid
        static let rowMinHeight: CGFloat = 44 // web: client/src/components/activityPicker/ActivityPicker.module.css .activityRow
        static let borderWidth: CGFloat = 1 // web: client/src/components/activityPicker/ActivityPicker.module.css .activityRow
        static let sectionTracking: CGFloat = 0.8 // web: client/src/components/activityPicker/ActivityPicker.module.css .sectionLabel
        static let chevronSize: CGFloat = 12 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupChevron
        static let typeTabsWidth: CGFloat = 212 // web: client/src/components/common/ActivitySelectorPanel.module.css .typeToggle
        static let typeTabsHeight: CGFloat = 38 // web: client/src/components/common/ActivitySelectorPanel.module.css .typeToggle
        static let searchHeight: CGFloat = 34 // web: client/src/components/common/ActivitySelectorPanel.module.css .searchInput
        static let actionPairHeight: CGFloat = 51 // web: client/src/components/common/ActivitySelectorPanel.module.css .selectorPrimaryActions
        static let closeIconSize: CGFloat = 16 // web: client/src/components/common/ActivitySelectorPanel.module.css .closeBtn
        static let closeHitSize: CGFloat = 44 // web: client/src/components/common/ActivitySelectorPanel.module.css .closeBtn
        static let groupBrowseMinHeight: CGFloat = 72 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupCard
        static let groupBrowsePadY: CGFloat = 10 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupBrowseButton
        static let groupSelectMinHeight: CGFloat = 32 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupSelectButton
        static let groupSelectFill: Double = 0.08 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupSelectButton
        static let groupSelectActiveFill: Double = 0.20 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupSelectButtonActive
        static let groupSelectedBorderOpacity: Double = 0.70 // web: client/src/components/activityPicker/ActivityPicker.module.css .groupCardSelected
        static let bodyGap: CGFloat = 14 // web: client/src/components/activityPicker/ActivityPicker.module.css .body
        static let dividerHeight: CGFloat = 1 // web: client/src/components/activityPicker/ActivityPicker.module.css .divider
        static let emptyDash: [CGFloat] = [4, 4] // web: client/src/components/activityPicker/ActivityPicker.module.css .emptyState
        static let circuitActivityPadY: CGFloat = 6 // web: client/src/components/common/ActivitySelectorPanel.module.css .circuitActivityItem
    }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let selectingCircuits = showTypeToggle && activeTab == "circuits"
        let currentGroup: JSONValue? = (!selectingCircuits && query.isEmpty)
            ? browseGroupId.flatMap { id in groups.first { $0["id"]?.string == id } }
            : nil
        let showTopRow = showTypeToggle || onClose != nil || currentGroup != nil

        let listContent = VStack(alignment: .leading, spacing: showTypeToggle ? Layout.bodyGap : Metric.spacing("sm")) {
            if selectingCircuits {
                circuitsList(query: query)
            } else if !query.isEmpty {
                let matches = activities
                    .filter { ($0["name"]?.string ?? "").lowercased().contains(query) }
                    .sorted { ($0["name"]?.string ?? "").localizedCompare($1["name"]?.string ?? "") == .orderedAscending }
                if matches.isEmpty {
                    Text("No matching activities.")
                        .font(Metric.font("sm"))
                        .foregroundStyle(Palette.textMuted)
                        .padding(.vertical, Metric.spacing("sm"))
                } else {
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        ForEach(matches, id: \.self) { activityRow($0) }
                    }
                }
            } else {
                browseLevel(parentGroupId: browseGroupId)
            }

            if selectingCircuits {
                if onCreateCircuit != nil || onCopyCircuit != nil {
                    FGPanelFooter(inset: footerInset) {
                        VStack(spacing: Metric.spacing("sm")) {
                            if let onCreateCircuit, onCopyCircuit != nil {
                                HStack(spacing: Metric.spacing("sm")) {
                                    actionButton("+ Create New Activity Circuit", minHeight: Layout.actionPairHeight, action: onCreateCircuit)
                                    actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Circuit", minHeight: Layout.actionPairHeight, active: copyMode) {
                                        copyMode.toggle()
                                    }
                                }
                            } else {
                                if let onCreateCircuit {
                                    actionButton("+ Create New Activity Circuit", action: onCreateCircuit)
                                }
                                if onCopyCircuit != nil {
                                    actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Circuit", active: copyMode) {
                                        copyMode.toggle()
                                    }
                                }
                            }
                        }
                    }
                }
            } else if onCreateActivity != nil || onCopyActivity != nil || onCreateGroup != nil {
                // .primaryActionsFooter
                FGPanelFooter(inset: footerInset) {
                    VStack(spacing: Metric.spacing("sm")) {
                        if let onCreateActivity, onCopyActivity != nil {
                            HStack(spacing: Metric.spacing("sm")) {
                                actionButton("+ Create New Activity Definition", minHeight: Layout.actionPairHeight, action: onCreateActivity)
                                actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Definition", minHeight: Layout.actionPairHeight, active: copyMode) {
                                    copyMode.toggle()
                                }
                            }
                        } else {
                            if let onCreateActivity {
                                actionButton("+ Create New Activity Definition", action: onCreateActivity)
                            }
                            if onCopyActivity != nil {
                                actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Definition", active: copyMode) {
                                    copyMode.toggle()
                                }
                            }
                        }
                        if let onCreateGroup {
                            actionButton("+ Create New Group", action: onCreateGroup)
                        }
                    }
                }
            }
        }
        // ActivityPicker's 14px: the sticky header's bottom padding above the list and the body's below it,
        // 2pt more than this stack's gap and the sheet's inset.
        .padding(.vertical, showTypeToggle ? Metric.spacing("2xs") : 0)

        VStack(alignment: .leading, spacing: showTypeToggle ? Metric.spacing("md") : Metric.spacing("sm")) {
            if let banner { banner }

            if showTopRow {
                HStack(alignment: .center, spacing: Metric.spacing("sm")) {
                    if showTypeToggle {
                        FGToggleTabs(
                            items: [("activities", "Activities"), ("circuits", "Activity Circuits")],
                            selection: $activeTab,
                            minTabHeight: Layout.typeTabsHeight
                        )
                        .frame(width: Layout.typeTabsWidth, alignment: .leading)
                    } else if let currentGroup {
                        FGText(currentGroup["name"]?.string ?? "Group", size: .sm, weight: .bold)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let currentGroup {
                        Button("← Back") {
                            browseGroupId = currentGroup["parent_id"]?.string
                        }
                        .buttonStyle(.fg(.secondary, size: .sm))
                        .accessibilityLabel("Back")
                    }
                    if let onClose {
                        Button(action: onClose) {
                            FGIcon(WebIcons.close, size: Layout.closeIconSize).foregroundStyle(Palette.textSecondary)
                                .frame(width: Layout.closeHitSize, height: Layout.closeHitSize).contentShape(Rectangle())
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Close activity picker")
                    }
                }
                .padding(.bottom, Metric.spacing("2xs"))
            }

            if showTypeToggle, let currentGroup {
                FGText(currentGroup["name"]?.string ?? "Group", size: .sm, weight: .bold)
            }

            // ActivitySelectorPanel's placeholder for the open tab.
            let placeholder = selectingCircuits ? "Search activity circuits..." : searchPlaceholder
            TextField("", text: $search, prompt: Text(placeholder).foregroundStyle(Palette.textMuted))
                .inputFont(ComponentSpecs.inputSm.root.fontSize!)
                .padding(.horizontal, Layout.searchPadX)
                .frame(height: showTypeToggle ? Layout.searchHeight : ComponentSpecs.inputSm.parts["field"]!.height)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Layout.searchRadius))
                .overlay(RoundedRectangle(cornerRadius: Layout.searchRadius).strokeBorder(Palette.border, lineWidth: Layout.borderWidth))
                .accessibilityLabel(placeholder)

            if copyMode, folded?.wrappedValue != true {
                HStack {
                    // ActivityPickerHeader: "Copy mode: " and ActivitySelectorPanel's description for the open tab.
                    Text("Copy mode: select an existing activity \(selectingCircuits ? "circuit" : "definition") to duplicate into a new one.")
                        .font(Metric.font("xs"))
                        .foregroundStyle(Palette.textSecondary)
                    Spacer()
                    Button("Cancel Copy Mode") { copyMode = false }
                        .font(Metric.font("xs", weight: .semibold))
                        .foregroundStyle(Palette.brand)
                        .buttonStyle(.plain)
                }
            }

            if folded?.wrappedValue == true {
                EmptyView()
            } else if scrollable {
                ViewThatFits(in: .vertical) {
                    listContent
                        .fixedSize(horizontal: false, vertical: true)
                    if let maxScrollHeight {
                        ScrollView { listContent }
                            .frame(maxHeight: maxScrollHeight)
                    } else {
                        ScrollView { listContent }
                    }
                }
            } else {
                listContent
            }
        }
        // ActivityPicker's root (data-parity-region="activity-picker"), wherever the selector is shown.
        .parityRegion(markRegion ? "activity-picker" : nil)
        .onChange(of: search) { if !search.isEmpty { folded?.wrappedValue = false } }
        .onAppear {
            guard !openedInitialGroup else { return }
            openedInitialGroup = true
            if browseGroupId == nil { browseGroupId = initialBrowseGroupId }
        }
    }

    @ViewBuilder
    private func browseLevel(parentGroupId: String?) -> some View {
        let childGroups = groups
            .filter { ($0["parent_id"]?.string ?? "") == (parentGroupId ?? "") }
            .sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        let knownGroupIds = Set(groups.compactMap { $0["id"]?.string })
        let directActivities = activities
            .filter { activity in
                let gid = activity["group_id"]?.string ?? ""
                if let parentGroupId { return gid == parentGroupId }
                return gid.isEmpty || !knownGroupIds.contains(gid)
            }
            .sorted { ($0["name"]?.string ?? "").localizedCompare($1["name"]?.string ?? "") == .orderedAscending }

        if !childGroups.isEmpty {
            ForEach(childGroups, id: \.self) { group in
                groupRow(group)
            }
        }

        if !directActivities.isEmpty {
            if parentGroupId == nil {
                if showTypeToggle {
                    // ActivityPicker's .sectionHeading: 2xs on the body's line height, 4pt below the gap.
                    FGText("UNGROUPED", size: .xxs, tone: .muted, weight: .bold)
                        .tracking(Layout.sectionTracking)
                        .frame(height: Metric.fontSize("2xs") * Metric.lineHeight("base"))
                        .padding(.top, Metric.spacing("xs"))
                } else {
                    FGText("UNGROUPED", size: .xs, tone: .muted, weight: .bold)
                        .tracking(Layout.sectionTracking)
                        .padding(.vertical, Metric.spacing("sm"))
                }
            }
            if columns > 1 {
                let gridColumns = [GridItem(.adaptive(minimum: Layout.cardMinWidth), spacing: Metric.spacing("sm"))]
                LazyVGrid(columns: gridColumns, spacing: Metric.spacing("sm")) {
                    ForEach(directActivities, id: \.self) { activityRow($0) }
                }
            } else {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    ForEach(directActivities, id: \.self) { activityRow($0) }
                }
            }
        }

        if childGroups.isEmpty && directActivities.isEmpty {
            Text("No activities here yet.")
                .font(Metric.font("sm"))
                .foregroundStyle(Palette.textMuted)
                .padding(.vertical, Metric.spacing("sm"))
        }
    }

    private func groupRow(_ group: JSONValue) -> some View {
        let gid = group["id"]?.string ?? ""
        let name = group["name"]?.string ?? ""
        let groupActIds = activityIds(inGroup: gid)
        let hasChildren = groups.contains { $0["parent_id"]?.string == gid }
        let allSelected = !groupActIds.isEmpty && groupActIds.isSubset(of: selectedActivityIds)
        let done = selectedGroupIds.map { $0.wrappedValue.contains(gid) } ?? (onSelectGroup != nil ? selectedGroupId == gid : allSelected)
        let selectedCount = groupActIds.intersection(selectedActivityIds).count
        let cardHighlighted = done || selectedCount > 0

        return VStack(spacing: 0) {
            Button { browseGroupId = gid } label: {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    FGText(hasChildren ? "\(name) ›" : name, size: .xs, weight: .bold)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: Metric.spacing("sm")) {
                        FGText("\(groupActIds.count) \(groupActIds.count == 1 ? "activity" : "activities")", size: .xxs, tone: .muted)
                        if selectedCount > 0 {
                            FGText("\(selectedCount) selected", size: .xxs, tone: .muted)
                        }
                    }
                }
                .padding(.vertical, Layout.groupBrowsePadY)
                .padding(.horizontal, Metric.spacing("md"))
                .frame(maxWidth: .infinity, minHeight: Layout.groupBrowseMinHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel(name)

            // The group's own action ("Set as Default") when there is one, else selecting its activities.
            if onSelectGroup != nil || selectedGroupIds != nil || (selectionMode == .multiple && allowGroupSelection && !groupActIds.isEmpty) {
                Button {
                    if let selectedGroupIds {
                        if selectedGroupIds.wrappedValue.remove(gid) == nil { selectedGroupIds.wrappedValue.insert(gid) }
                    } else if let onSelectGroup {
                        onSelectGroup(group)
                    } else if allSelected {
                        selectedActivityIds.subtract(groupActIds)
                    } else {
                        selectedActivityIds.formUnion(groupActIds)
                    }
                } label: {
                    FGText(done ? "✓ \(groupSelectedLabel)" : groupSelectionLabel, size: .xxs,
                           tone: done ? .brand : .secondary, weight: .bold)
                        .frame(maxWidth: .infinity, minHeight: Layout.groupSelectMinHeight)
                        .background(Palette.brand.opacity(done ? Layout.groupSelectActiveFill : Layout.groupSelectFill))
                        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: Layout.borderWidth) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .disabled(onSelectGroup != nil && done)
                .accessibilityLabel(done ? groupSelectedLabel : groupSelectionLabel)
            }
        }
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .clipShape(RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(cardHighlighted ? AnyShapeStyle(Palette.brand.opacity(Layout.groupSelectedBorderOpacity)) : AnyShapeStyle(Palette.border),
                          lineWidth: Layout.borderWidth))
    }

    private func activityRow(_ activity: JSONValue) -> some View {
        let id = activity["id"]?.string ?? ""
        let name = activity["name"]?.string ?? ""
        let on = selectedActivityIds.contains(id)

        return Button {
            if copyMode, let onCopyActivity {
                copyMode = false
                onCopyActivity(activity)
            } else if let onSelectActivity {
                onSelectActivity(activity)
            } else if selectionMode == .single {
                if on {
                    selectedActivityIds = []
                } else {
                    selectedActivityIds = [id]
                    selectedCircuitIds?.wrappedValue = []
                }
            } else if on {
                selectedActivityIds.remove(id)
            } else {
                selectedActivityIds.insert(id)
            }
        } label: {
            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                Text(name)
                    .font(Metric.font("sm", weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                // ActivityPickerRows' selection control: a radio when one tap chooses (isSingleSelect).
                if !copyMode {
                    PickerCheck(checked: on, radio: selectionMode == .single || onSelectActivity != nil)
                }
            }
            .padding(.horizontal, Metric.spacing("md"))
            .padding(.vertical, Metric.spacing("md"))
            .frame(maxWidth: .infinity, minHeight: Layout.cardMinHeight, alignment: .topLeading)
            .background(on ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt),
                        in: RoundedRectangle(cornerRadius: Layout.rowRadius))
            .overlay(RoundedRectangle(cornerRadius: Layout.rowRadius).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: Layout.borderWidth))
        }
        .buttonStyle(.plain)
        // ActivityPickerRows' action name.
        .accessibilityLabel(copyMode && onCopyActivity != nil ? "Copy \(name)" : "\(on ? "Deselect" : "Select") \(name)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// ActivitySelectorPanel's CircuitActivityList: the circuit's activities in order, numbered, each in a
    /// bordered row (its description under its name).
    @ViewBuilder
    private func circuitActivities(_ circuit: JSONValue) -> some View {
        let slots = (circuit["slots"]?.array ?? []).sorted { ($0["sort_order"]?.number ?? 0) < ($1["sort_order"]?.number ?? 0) }
        if !slots.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                    let activity = slot["activity"]
                    HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) {
                        FGText("\(index + 1).", size: .xxs, tone: .muted)
                            .monospacedDigit()
                        VStack(alignment: .leading, spacing: .zero) {
                            FGText(activity?["name"]?.string ?? slot["activity_name"]?.string ?? "Unavailable activity",
                                   size: .xxs, tone: .secondary, weight: .bold)
                            if let description = activity?["description"]?.string, !description.isEmpty {
                                FGText(description, size: .xxs, tone: .muted)
                            }
                        }
                    }
                    .padding(.vertical, Layout.circuitActivityPadY)
                    .padding(.horizontal, Metric.spacing("sm"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: Layout.borderWidth))
                }
            }
            // .circuitActivityList's top margin, and the room the web's card keeps under its last row.
            .padding(.top, Metric.spacing("sm"))
            .padding(.bottom, Metric.spacing("sm"))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(circuit["name"]?.string ?? "") activities")
        }
    }

    @ViewBuilder
    private func circuitsList(query: String) -> some View {
        let matches = circuits.filter { query.isEmpty || ($0["name"]?.string ?? "").lowercased().contains(query) }
        if matches.isEmpty {
            // .emptyState: the inherited 16px on the body's line height, inside lg padding and a 1px dashed border.
            Text("No activity circuits found.")
                .font(Metric.font("lg"))
                .foregroundStyle(Palette.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: Metric.fontSize("lg") * Metric.lineHeight("base"))
                .padding(Metric.spacing("lg") + Layout.borderWidth)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                    .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: Layout.borderWidth, dash: Layout.emptyDash)))
        } else {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                // ActivitySelectorPanel's ungroupedLabel for circuits, drawn as the activities' section heading.
                FGText("UNGROUPED ACTIVITY CIRCUITS", size: .xxs, tone: .muted, weight: .bold)
                    .tracking(Layout.sectionTracking)
                    .frame(height: Metric.fontSize("2xs") * Metric.lineHeight("base"))
                    .padding(.top, Metric.spacing("xs"))
                    .padding(.bottom, Metric.spacing("xs") + Metric.spacing("2xs"))
                ForEach(matches, id: \.self) { circuit in
                    let id = circuit["id"]?.string ?? ""
                    let name = circuit["name"]?.string ?? ""
                    let slotCount = circuit["slots"]?.array?.count ?? 0
                    let on = selectedCircuitIds?.wrappedValue.contains(id) ?? false
                    Button {
                        if copyMode, let onCopyCircuit {
                            copyMode = false
                            onCopyCircuit(circuit)
                        } else if let selectedCircuitIds {
                            if selectionMode == .single {
                                if on {
                                    selectedCircuitIds.wrappedValue = []
                                } else {
                                    selectedCircuitIds.wrappedValue = [id]
                                    selectedActivityIds = []
                                }
                            } else if on {
                                selectedCircuitIds.wrappedValue.remove(id)
                            } else {
                                selectedCircuitIds.wrappedValue.insert(id)
                            }
                        } else {
                            onSelectCircuit?(circuit)
                        }
                    } label: {
                        HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                Text(name)
                                    .font(Metric.font("sm", weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary)
                                Text("Circuit • \(slotCount) activit\(slotCount == 1 ? "y" : "ies")")
                                    .font(Metric.font("2xs"))
                                    .foregroundStyle(Palette.textMuted)
                                circuitActivities(circuit)
                            }
                            Spacer(minLength: 0)
                            if !copyMode && selectedCircuitIds != nil {
                                PickerCheck(checked: on, radio: selectionMode == .single)
                            }
                        }
                        // A card like an activity's (.activityCard), now that it lists the circuit's activities.
                        .padding(.horizontal, Metric.spacing("md"))
                        .padding(.vertical, Metric.spacing("md"))
                        .frame(maxWidth: .infinity, minHeight: Layout.rowMinHeight, alignment: .leading)
                        .background(on ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt),
                                    in: RoundedRectangle(cornerRadius: Layout.rowRadius))
                        .overlay(RoundedRectangle(cornerRadius: Layout.rowRadius).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: Layout.borderWidth))
                    }
                    .buttonStyle(.plain)
                    // ActivityPickerRows' action name.
                    .accessibilityLabel(copyMode && onCopyCircuit != nil ? "Copy \(name)" : "Select \(name)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func actionButton(_ label: String, minHeight: CGFloat = Layout.rowMinHeight, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(Metric.font("xs", weight: .bold))
                .foregroundStyle(active ? Palette.brand : Palette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Metric.spacing("sm"))
                .padding(.vertical, Metric.spacing("xs"))
                .frame(maxWidth: .infinity, minHeight: minHeight)
                .background(active ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(Color.clear),
                            in: RoundedRectangle(cornerRadius: Layout.rowRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: Layout.rowRadius).strokeBorder(
                        active ? Palette.brand : Palette.border,
                        style: active ? StrokeStyle(lineWidth: Layout.borderWidth) : StrokeStyle(lineWidth: Layout.borderWidth, dash: [4, 4])
                    )
                )
        }
        .buttonStyle(.plain)
    }

    private func activityIds(inGroup rootGroupId: String) -> Set<String> {
        var groupIds: Set<String> = [rootGroupId]
        var grew = true
        while grew {
            grew = false
            for g in groups {
                if let id = g["id"]?.string, let pid = g["parent_id"]?.string, groupIds.contains(pid), groupIds.insert(id).inserted {
                    grew = true
                }
            }
        }
        return Set(activities.compactMap { act in
            guard let id = act["id"]?.string, let gid = act["group_id"]?.string, groupIds.contains(gid) else { return nil }
            return id
        })
    }
}

/// @web activityPicker/ActivityPickerModal
/// @web common/ActivityFilterModal
/// @web common/FilterPickerModals
/// @web common/MobileSelectorSheet
/// @web common/OptionSelectionModal
/// @web sessions/SessionFilterSelectionModal
/// Card-presented activity picker modal sized to its content up to the viewport (matching
/// `ActivityPickerModal` / `ActivityFilterModal` / `MobileSelectorSheet` on mobile web).
struct FGActivityPickerModal: View {
    static let maxHeightShare: CGFloat = 0.86 // web: client/src/components/common/MobileSelectorSheet.module.css .sheet

    let activities: [JSONValue]
    let groups: [JSONValue]
    var circuits: [JSONValue] = []
    let initial: [String]
    let apply: ([String]) -> Void
    let close: () -> Void
    var title = "Filter By Activity"
    var selectionMode: FGActivitySelectionMode = .multiple
    var allowGroupSelection = true
    var groupSelectionLabel = "Select all"
    var groupSelectedLabel = "All selected"
    var confirmLabel = "Apply"
    var showTypeToggle = false
    /// ActivitySelectorPanel's circuit tab and create/copy actions.
    var onSelectCircuit: ((JSONValue) -> Void)? = nil
    var onCreateActivity: (() -> Void)? = nil
    var onCopyActivity: ((JSONValue) -> Void)? = nil
    var onCreateCircuit: (() -> Void)? = nil
    var onCopyCircuit: ((JSONValue) -> Void)? = nil
    var initialBrowseGroupId: String? = nil
    var banner: AnyView? = nil

    @State private var selected: Set<String> = []
    @State private var selectedCircuits: Set<String> = []
    @State private var seeded = false
    @Environment(\.inFGModal) private var inFGModal

    private enum Layout {
        static let scrimOpacity: Double = 0.5 // web: client/src/components/atoms/ModalBackdrop.module.css .backdrop
        static let dividerHeight: CGFloat = 1 // web: client/src/components/atoms/Modal.module.css .header
        static let buttonRadius: CGFloat = 6 // web: client/src/components/activityPicker/ActivityPicker.module.css .footerButton
        static let closeSize: CGFloat = 36 // web: client/src/components/atoms/IconButton.module.css .md
        static let closeIconSize: CGFloat = 15 // web: client/src/components/atoms/CloseButton.jsx
        static let headerPadding: CGFloat = 18 // web: client/src/components/activityPicker/ActivityPickerModal.module.css .header
        static let footerGap: CGFloat = 10 // web: client/src/components/common/OptionSelectionModal.module.css .footerActions
        static let footerButtonHeight: CGFloat = 34 // web: client/src/components/common/OptionSelectionModal.module.css .footerButton
        static let maxHeightRatio: CGFloat = 0.88 // web: client/src/components/activityPicker/ActivityPickerModal.module.css .sheet
        static let disabledOpacity: Double = 0.5 // web: client/src/components/atoms/Button.module.css .button
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: Metric.radius("lg"),
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: Metric.radius("lg")
        )
        let isMultiple = selectionMode == .multiple
        let totalSelected = selected.count + selectedCircuits.count

        let card: (CGFloat?) -> AnyView = { maxHeight in
            AnyView(WebModal(
                title: showTypeToggle ? "" : title,
                closeLabel: "Close activity picker",
                primary: isMultiple ? "\(confirmLabel) (\(totalSelected))" : nil,
                primaryDisabled: totalSelected == 0 && initial.isEmpty,
                footerFill: true,
                usesModalBody: false,
                customScroll: true,
                pinFooter: isMultiple,
                footerNote: isMultiple ? (totalSelected == 0 ? "None selected" : "\(totalSelected) selected") : nil,
                leadingActionTitle: isMultiple ? "Clear" : nil,
                leadingActionDisabled: totalSelected == 0,
                leadingAction: {
                    selected = []
                    selectedCircuits = []
                },
                onClose: close,
                primaryAction: {
                    if !selected.isEmpty || !initial.isEmpty {
                        apply(Array(selected))
                    }
                    if let onSelectCircuit, !selectedCircuits.isEmpty {
                        for circuit in circuits where selectedCircuits.contains(circuit["id"]?.string ?? "") {
                            onSelectCircuit(circuit)
                        }
                    }
                    close()
                }
            ) {
                FGActivitySelector(
                    activities: activities,
                    groups: groups,
                    circuits: circuits,
                    selectedActivityIds: $selected,
                    selectedCircuitIds: isMultiple && onSelectCircuit != nil ? $selectedCircuits : nil,
                    selectionMode: selectionMode,
                    allowGroupSelection: isMultiple && allowGroupSelection,
                    groupSelectionLabel: groupSelectionLabel,
                    groupSelectedLabel: groupSelectedLabel,
                    showTypeToggle: showTypeToggle,
                    onSelectActivity: isMultiple ? nil : { activity in
                        if let id = activity["id"]?.string {
                            apply([id])
                            close()
                        }
                    },
                    onSelectCircuit: isMultiple ? onSelectCircuit : onSelectCircuit.map { handler in
                        { circuit in
                            handler(circuit)
                            close()
                        }
                    },
                    onCreateActivity: onCreateActivity,
                    onCreateCircuit: onCreateCircuit,
                    onCopyCircuit: onCopyCircuit,
                    onCopyActivity: onCopyActivity,
                    initialBrowseGroupId: initialBrowseGroupId,
                    onClose: showTypeToggle ? close : nil,
                    banner: banner,
                    scrollable: true,
                    maxScrollHeight: maxHeight,
                    markRegion: false
                )
                .padding(.horizontal, Metric.spacing("2xs"))
                // With the type toggle the web's tabs sit 18pt into the sheet, 2pt below this body's top.
                .padding(.top, showTypeToggle ? Metric.spacing("2xs") : 0)
            }
            .parityRegion("activity-picker"))
        }

        Group {
            if inFGModal {
                card(nil)
            } else {
                ZStack {
                    Color.black.opacity(Layout.scrimOpacity).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                    GeometryReader { geo in
                        card(geo.size.height * Layout.maxHeightRatio)
                            .background(Palette.card, in: shape)
                            .overlay(shape.strokeBorder(Palette.border, lineWidth: Layout.dividerHeight))
                            .paritySurface("modal")
                            .padding(Metric.spacing("md"))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .accessibilityAddTraits(.isModal)
                    }
                }
            }
        }
        .onAppear {
            if !seeded {
                selected = Set(initial)
                seeded = true
            }
        }
    }
}
