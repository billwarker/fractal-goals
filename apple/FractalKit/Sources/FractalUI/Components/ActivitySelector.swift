import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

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
    var allowGroupSelection = true
    var groupSelectionLabel = "Select all"
    var groupSelectedLabel = "All selected"
    var searchPlaceholder = "Search activities..."
    var showTypeToggle = false
    var columns = 2
    var onSelectActivity: ((JSONValue) -> Void)? = nil
    var onSelectCircuit: ((JSONValue) -> Void)? = nil
    var onCreateActivity: (() -> Void)? = nil
    /// ActivitySelectorPanel's create action while circuits are shown ("+ Create New Activity Circuit").
    var onCreateCircuit: (() -> Void)? = nil
    /// "+ Copy Existing Activity Circuit": a circuit chosen in copy mode, to duplicate into a new one.
    var onCopyCircuit: ((JSONValue) -> Void)? = nil
    var onCopyActivity: ((JSONValue) -> Void)? = nil
    var onCreateGroup: (() -> Void)? = nil

    @State private var search = ""
    @State private var browseGroupId: String? = nil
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
    }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let selectingCircuits = showTypeToggle && activeTab == "circuits"

        VStack(alignment: .leading, spacing: showTypeToggle ? Metric.spacing("md") : Metric.spacing("sm")) {
            if showTypeToggle {
                FGToggleTabs(
                    items: [("activities", "Activities"), ("circuits", "Activity Circuits")],
                    selection: $activeTab,
                    minTabHeight: Layout.typeTabsHeight
                )
                .frame(width: Layout.typeTabsWidth, alignment: .leading)
                .padding(.bottom, Metric.spacing("2xs"))
            }

            if let currentGroupId = browseGroupId, !selectingCircuits, query.isEmpty {
                let currentGroup = groups.first { $0["id"]?.string == currentGroupId }
                HStack(spacing: Metric.spacing("sm")) {
                    Button {
                        browseGroupId = currentGroup?["parent_id"]?.string
                    } label: {
                        Text("← Back")
                            .font(Metric.font("xs", weight: .semibold))
                            .foregroundStyle(Palette.brand)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back")
                    Text(currentGroup?["name"]?.string ?? "Group")
                        .font(Metric.font("sm", weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                    Spacer(minLength: 0)
                }
            }

            TextField(searchPlaceholder, text: $search)
                .inputFont(ComponentSpecs.inputSm.root.fontSize!)
                .padding(.horizontal, Layout.searchPadX)
                .frame(height: showTypeToggle ? Layout.searchHeight : ComponentSpecs.inputSm.parts["field"]!.height)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Layout.searchRadius))
                .overlay(RoundedRectangle(cornerRadius: Layout.searchRadius).strokeBorder(Palette.border, lineWidth: Layout.borderWidth))
                .accessibilityLabel(searchPlaceholder)

            if copyMode {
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
                    ForEach(matches, id: \.self) { activityRow($0) }
                }
            } else {
                browseLevel(parentGroupId: browseGroupId)
            }

            if selectingCircuits {
                if onCreateCircuit != nil || onCopyCircuit != nil {
                    VStack(spacing: Metric.spacing("xs")) {
                        if let onCreateCircuit {
                            actionButton("+ Create New Activity Circuit", action: onCreateCircuit)
                        }
                        if onCopyCircuit != nil {
                            actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Circuit") { copyMode.toggle() }
                        }
                    }
                    .padding(.top, Metric.spacing("xs"))
                }
            } else if onCreateActivity != nil || onCopyActivity != nil || onCreateGroup != nil {
                VStack(spacing: Metric.spacing("xs")) {
                    if let onCreateActivity, onCopyActivity != nil {
                        HStack(spacing: Metric.spacing("sm")) {
                            actionButton("+ Create New Activity Definition", minHeight: Layout.actionPairHeight, action: onCreateActivity)
                            actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Definition", minHeight: Layout.actionPairHeight) {
                                copyMode.toggle()
                            }
                        }
                        .padding(.top, Metric.spacing("sm"))
                    } else {
                        if let onCreateActivity {
                            actionButton("+ Create New Activity Definition", action: onCreateActivity)
                        }
                        if onCopyActivity != nil {
                            actionButton(copyMode ? "Cancel Copy Mode" : "+ Copy Existing Activity Definition") {
                                copyMode.toggle()
                            }
                        }
                    }
                    if let onCreateGroup {
                        actionButton("+ Create New Group", action: onCreateGroup)
                    }
                }
                .padding(.top, Metric.spacing("xs"))
            }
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
                FGText("UNGROUPED", size: .xs, tone: .muted, weight: .bold)
                    .tracking(Layout.sectionTracking)
                    .padding(.vertical, Metric.spacing("sm"))
            }
            if columns > 1 {
                let gridColumns = [GridItem(.adaptive(minimum: Layout.cardMinWidth), spacing: Metric.spacing("sm"))]
                LazyVGrid(columns: gridColumns, spacing: Metric.spacing("sm")) {
                    ForEach(directActivities, id: \.self) { activityRow($0) }
                }
            } else {
                ForEach(directActivities, id: \.self) { activityRow($0) }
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
        let allSelected = !groupActIds.isEmpty && groupActIds.isSubset(of: selectedActivityIds)

        return HStack(spacing: Metric.spacing("sm")) {
            Button { browseGroupId = gid } label: {
                HStack(spacing: Metric.spacing("sm")) {
                    Text(name)
                        .font(Metric.font("sm", weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .multilineTextAlignment(.leading)
                    Text("\(groupActIds.count)")
                        .font(Metric.font("2xs"))
                        .foregroundStyle(Palette.textMuted)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: Layout.chevronSize, weight: .semibold))
                        .foregroundStyle(Palette.textMuted)
                }
                .frame(maxWidth: .infinity, minHeight: Layout.rowMinHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)

            if allowGroupSelection && !groupActIds.isEmpty {
                Button(allSelected ? groupSelectedLabel : groupSelectionLabel) {
                    if allSelected {
                        selectedActivityIds.subtract(groupActIds)
                    } else {
                        selectedActivityIds.formUnion(groupActIds)
                    }
                }
                .font(Metric.font("2xs", weight: .semibold))
                .foregroundStyle(allSelected ? Palette.textSecondary : Palette.brand)
                .buttonStyle(.plain)
                .accessibilityLabel(allSelected ? groupSelectedLabel : groupSelectionLabel)
            }
        }
        .padding(.horizontal, Metric.spacing("md"))
        .padding(.vertical, Metric.spacing("xs"))
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Layout.rowRadius))
        .overlay(RoundedRectangle(cornerRadius: Layout.rowRadius).strokeBorder(allSelected ? Palette.brand : Palette.border, lineWidth: Layout.borderWidth))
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
                if !copyMode, onSelectActivity == nil {
                    PickerCheck(checked: on)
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
        .accessibilityLabel(onSelectActivity != nil ? name : "Select \(name)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func circuitsList(query: String) -> some View {
        let matches = circuits.filter { query.isEmpty || ($0["name"]?.string ?? "").lowercased().contains(query) }
        if matches.isEmpty {
            Text("No activity circuits available.")
                .font(Metric.font("sm"))
                .foregroundStyle(Palette.textMuted)
                .padding(.vertical, Metric.spacing("sm"))
        } else {
            ForEach(matches, id: \.self) { circuit in
                let name = circuit["name"]?.string ?? ""
                let slotCount = circuit["slots"]?.array?.count ?? 0
                Button {
                    if copyMode, let onCopyCircuit {
                        copyMode = false
                        onCopyCircuit(circuit)
                    } else {
                        onSelectCircuit?(circuit)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                        Text(name)
                            .font(Metric.font("sm", weight: .semibold))
                            .foregroundStyle(Palette.textPrimary)
                        Text("Circuit • \(slotCount) activit\(slotCount == 1 ? "y" : "ies")")
                            .font(Metric.font("2xs"))
                            .foregroundStyle(Palette.textMuted)
                    }
                    .padding(.horizontal, Metric.spacing("md"))
                    .padding(.vertical, Metric.spacing("sm"))
                    .frame(maxWidth: .infinity, minHeight: Layout.rowMinHeight, alignment: .leading)
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Layout.rowRadius))
                    .overlay(RoundedRectangle(cornerRadius: Layout.rowRadius).strokeBorder(Palette.border, lineWidth: Layout.borderWidth))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
            }
        }
    }

    private func actionButton(_ label: String, minHeight: CGFloat = Layout.rowMinHeight, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(Metric.font("xs", weight: .semibold))
                .foregroundStyle(Palette.brand)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Metric.spacing("xs"))
                .frame(maxWidth: .infinity, minHeight: minHeight)
                .overlay(RoundedRectangle(cornerRadius: Layout.rowRadius).strokeBorder(Palette.border, style: StrokeStyle(lineWidth: Layout.borderWidth, dash: [4, 4])))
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
/// @web common/OptionSelectionModal
/// @web sessions/SessionFilterSelectionModal
/// Card-presented activity picker modal sized to its content up to the viewport (matching
/// `ActivityPickerModal` / `ActivityFilterModal` on mobile web).
struct FGActivityPickerModal: View {
    let activities: [JSONValue]
    let groups: [JSONValue]
    var circuits: [JSONValue] = []
    let initial: [String]
    let apply: ([String]) -> Void
    let close: () -> Void
    var title = "Filter By Activity"
    var allowGroupSelection = true
    var groupSelectionLabel = "Select all"
    var groupSelectedLabel = "All selected"
    var confirmLabel = "Apply"
    var showTypeToggle = false
    /// ActivitySelectorPanel's circuit tab: choosing a circuit, and "+ Create New Activity Circuit".
    var onSelectCircuit: ((JSONValue) -> Void)? = nil
    var onCreateCircuit: (() -> Void)? = nil
    var onCopyCircuit: ((JSONValue) -> Void)? = nil

    @State private var selected: Set<String> = []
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
        let card: (CGFloat) -> AnyView = { maxHeight in
            let selectorBody = FGActivitySelector(
                activities: activities,
                groups: groups,
                circuits: circuits,
                selectedActivityIds: $selected,
                allowGroupSelection: allowGroupSelection,
                groupSelectionLabel: groupSelectionLabel,
                groupSelectedLabel: groupSelectedLabel,
                showTypeToggle: showTypeToggle,
                onSelectCircuit: onSelectCircuit,
                onCreateCircuit: onCreateCircuit,
                onCopyCircuit: onCopyCircuit
            )
            .parityRegion("activity-picker")
            .padding(.horizontal, Metric.spacing("2xs"))

            return AnyView(WebModal(
                title: title,
                closeLabel: "Close activity picker",
                primary: "\(confirmLabel) (\(selected.count))",
                footerFill: true,
                usesModalBody: false,
                customScroll: true,
                pinFooter: true,
                footerNote: selected.isEmpty ? "None selected" : "\(selected.count) selected",
                leadingActionTitle: "Clear",
                leadingActionDisabled: selected.isEmpty,
                leadingAction: { selected = [] },
                onClose: close,
                primaryAction: {
                    apply(Array(selected))
                    close()
                }
            ) {
                ViewThatFits(in: .vertical) {
                    selectorBody
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView { selectorBody }
                        .frame(maxHeight: maxHeight)
                }
            })
        }

        Group {
            if inFGModal {
                GeometryReader { geo in
                    card(geo.size.height * Layout.maxHeightRatio)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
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
