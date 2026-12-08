import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// @web goals/GoalPicker
/// Shared inline goal-picker panel built directly on `FGGoalHierarchy`, matching the web's
/// `GoalPickerPanel` (`client/src/components/goals/GoalPicker.jsx`).
struct FGGoalPickerPanel: View {
    enum Variant { case filter, associate, single }

    let variant: Variant
    let rows: [FGGoalHierarchy<EmptyView>.Row]
    let levels: GoalLevels
    @Binding var selected: Set<String>
    var lockedGoalIds: Set<String> = []
    var lockedGoalLabel = "Included by session activities"
    var lockedGoalLegend: String? = nil
    var searchPlaceholder = "Search goals..."
    var emptyState = "No goals available."
    var showAncestorControls: Bool? = nil
    var showHideCompletedControl = true
    var initialHideCompleted = false
    var showGoalHighlightHalo: Bool? = nil

    @State private var search = ""
    @State private var hideCompleted = false
    @State private var bulkConnectorIds: Set<String> = []
    @State private var seeded = false

    private enum Layout {
        static let controlSize: CGFloat = 26 // web: client/src/components/goals/GoalPicker.module.css .controlLabel
        static let arrowFontSize: CGFloat = 11 // web: client/src/components/goals/GoalPicker.module.css .arrowControlLabel
        static let threeControlWidth: CGFloat = 86 // web: client/src/components/goals/GoalPicker.module.css .controlRow
        static let twoControlWidth: CGFloat = 56 // web: client/src/components/goals/GoalPicker.module.css .noAncestorControls
        static let oneControlWidth: CGFloat = 26 // web: client/src/components/goals/GoalPicker.module.css .singleSelect
        static let toggleMinHeight: CGFloat = 36 // web: client/src/components/goals/GoalPicker.module.css .hideCompletedControl
        static let searchRadius: CGFloat = 6 // web: client/src/components/goals/GoalPicker.module.css .searchInput
        static let searchMinHeight: CGFloat = 44 // web: client/src/components/goals/GoalPicker.module.css .searchInput
        static let searchPadX: CGFloat = 14 // web: client/src/components/goals/GoalPicker.module.css .searchInput
        static let treeTopPad: CGFloat = 8 // web: client/src/components/goals/GoalPicker.module.css .treeFrame
        static let controlBorder: CGFloat = 1 // web: client/src/components/goals/GoalPicker.module.css .controlLabel
        static let disabledOpacity: Double = 0.38 // web: client/src/components/goals/GoalPicker.module.css .arrowControlDisabled
    }

    private var isSingle: Bool { variant == .single }
    private var resolvedShowAncestors: Bool { showAncestorControls ?? (variant != .single) }
    private var resolvedShowHalo: Bool { showGoalHighlightHalo ?? (variant != .associate) }
    private var leftSlotWidth: CGFloat {
        if isSingle { return Layout.oneControlWidth }
        return resolvedShowAncestors ? Layout.threeControlWidth : Layout.twoControlWidth
    }

    var body: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = filteredRows(query: query)
        let effectiveSelected = selected.union(lockedGoalIds)
        let edges = edgeStates(for: filtered, effectiveSelected: effectiveSelected)

        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            TextField(searchPlaceholder, text: $search)
                .inputFont(ComponentSpecs.inputSm.root.fontSize!)
                .padding(.horizontal, Layout.searchPadX)
                .frame(height: Layout.searchMinHeight)
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Layout.searchRadius))
                .overlay(RoundedRectangle(cornerRadius: Layout.searchRadius).strokeBorder(Palette.border, lineWidth: Layout.controlBorder))
                .accessibilityLabel(searchPlaceholder)

            if showHideCompletedControl {
                Button { hideCompleted.toggle() } label: {
                    HStack(spacing: Metric.spacing("sm")) {
                        PickerCheck(checked: hideCompleted)
                        Text("Hide completed goals")
                            .font(Metric.font("sm", weight: .medium))
                            .foregroundStyle(Palette.textSecondary)
                    }
                    .frame(minHeight: Layout.toggleMinHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Hide completed goals")
                .accessibilityAddTraits(hideCompleted ? [.isToggle, .isSelected] : .isToggle)
            }

            if !lockedGoalIds.isEmpty, let lockedGoalLegend {
                HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("xs")) {
                    Text("*").font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.brand)
                    Text(lockedGoalLegend).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
            }

            if filtered.isEmpty {
                Text(query.isEmpty ? emptyState : "No goals match this search.")
                    .font(Metric.font("sm"))
                    .foregroundStyle(Palette.textMuted)
                    .padding(.vertical, Metric.spacing("md"))
            } else {
                let tree = FGGoalHierarchy(
                    rows: filtered,
                    levels: levels,
                    edgeState: edges,
                    variant: variant == .filter ? .filter : .selector,
                    showGoalHighlightHalo: resolvedShowHalo,
                    highlightedIds: effectiveSelected,
                    leftSlotWidth: leftSlotWidth,
                    open: { id in toggle(id) },
                    getGoalMetaLabel: { goal in
                        let id = goal["id"]?.string ?? ""
                        return lockedGoalIds.contains(id) ? "*" : nil
                    },
                    isRowLocked: { lockedGoalIds.contains($0) },
                    leftSlot: { row in leftControls(for: row, effectiveSelected: effectiveSelected) }
                )
                .padding(.top, Layout.treeTopPad)
                .padding(.bottom, Metric.spacing("xs"))

                ScrollView { tree }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .onAppear {
            if !seeded {
                hideCompleted = initialHideCompleted
                seeded = true
            }
        }
    }

    @ViewBuilder
    private func leftControls(for row: FGGoalHierarchy<EmptyView>.Row, effectiveSelected: Set<String>) -> some View {
        let id = row.goal["id"]?.string ?? ""
        let name = row.goal["name"]?.string ?? ""
        let isLocked = lockedGoalIds.contains(id)
        let on = effectiveSelected.contains(id)
        let anc = ancestors(of: id)
        let desc = descendants(of: id)

        HStack(spacing: Metric.spacing("xs")) {
            Button { toggle(id) } label: {
                controlBox(active: on, glyph: on ? "checkmark" : nil, disabled: isLocked)
            }
            .buttonStyle(.plain)
            .disabled(isLocked)
            .accessibilityLabel(isLocked ? "\(name), \(lockedGoalLabel)" : "Select \(name)")
            .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)

            if !isSingle {
                if resolvedShowAncestors {
                    let allAnc = !anc.isEmpty && anc.allSatisfy { effectiveSelected.contains($0) }
                    Button { toggleRelated(sourceId: id, relatedIds: anc) } label: {
                        controlBox(active: allAnc, glyph: "arrow.up", disabled: anc.isEmpty)
                    }
                    .buttonStyle(.plain)
                    .disabled(anc.isEmpty)
                    .accessibilityLabel("Select all ancestors of \(name)")
                    .accessibilityAddTraits(allAnc ? [.isToggle, .isSelected] : .isToggle)
                }

                let allDesc = !desc.isEmpty && desc.allSatisfy { effectiveSelected.contains($0) }
                Button { toggleRelated(sourceId: id, relatedIds: desc) } label: {
                    controlBox(active: allDesc, glyph: "arrow.down", disabled: desc.isEmpty)
                }
                .buttonStyle(.plain)
                .disabled(desc.isEmpty)
                .accessibilityLabel("Select all descendants of \(name)")
                .accessibilityAddTraits(allDesc ? [.isToggle, .isSelected] : .isToggle)
            }
        }
    }

    private func controlBox(active: Bool, glyph: String?, disabled: Bool) -> some View {
        RoundedRectangle(cornerRadius: Metric.radius("sm"))
            .fill(active ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(disabled ? Palette.cardAlt : Palette.card))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(active ? Palette.brand : Palette.border, lineWidth: Layout.controlBorder))
            .overlay {
                if let glyph {
                    Image(systemName: glyph)
                        .font(.system(size: Layout.arrowFontSize, weight: .bold))
                        .foregroundStyle(active ? AnyShapeStyle(Color.white) : AnyShapeStyle(disabled ? Palette.textMuted : Palette.textSecondary))
                }
            }
            .frame(width: Layout.controlSize, height: Layout.controlSize)
            .opacity(disabled && !active ? Layout.disabledOpacity : 1)
    }

    private func toggle(_ id: String) {
        guard !lockedGoalIds.contains(id) else { return }
        if selected.contains(id) {
            selected.remove(id)
            bulkConnectorIds.remove(id)
        } else if isSingle {
            selected = [id]
            bulkConnectorIds = []
        } else {
            selected.insert(id)
        }
    }

    private func toggleRelated(sourceId: String, relatedIds: [String]) {
        let editable = relatedIds.filter { !lockedGoalIds.contains($0) }
        guard !editable.isEmpty else { return }
        let allSelected = editable.allSatisfy { selected.contains($0) }
        if allSelected {
            selected.subtract(editable)
            bulkConnectorIds.subtract(relatedIds)
            bulkConnectorIds.remove(sourceId)
        } else {
            selected.formUnion(editable)
            bulkConnectorIds.formUnion(relatedIds)
            bulkConnectorIds.insert(sourceId)
        }
    }

    private func filteredRows(query: String) -> [FGGoalHierarchy<EmptyView>.Row] {
        let base = rows.filter { row in
            !(hideCompleted && (row.goal["completed"]?.bool == true))
        }
        guard !query.isEmpty else { return base }
        let byId = Dictionary(base.compactMap { row in row.goal["id"]?.string.map { ($0, row) } }, uniquingKeysWith: { a, _ in a })
        var keep: Set<String> = []
        for row in base {
            guard let id = row.goal["id"]?.string else { continue }
            if (row.goal["name"]?.string ?? "").lowercased().contains(query) {
                keep.insert(id)
                var cursor = row.parentId
                while let parentId = cursor, keep.insert(parentId).inserted {
                    cursor = byId[parentId]?.parentId
                }
            }
        }
        return base.filter { keep.contains($0.goal["id"]?.string ?? "") }
    }

    private func ancestors(of id: String) -> [String] {
        let parentById = Dictionary(rows.compactMap { row in row.goal["id"]?.string.map { ($0, row.parentId) } }, uniquingKeysWith: { a, _ in a })
        var out: [String] = []
        var cursor = parentById[id] ?? nil
        while let next = cursor {
            out.append(next)
            cursor = parentById[next] ?? nil
        }
        return out
    }

    private func descendants(of id: String) -> [String] {
        var childrenByParent: [String: [String]] = [:]
        for row in rows {
            if let parent = row.parentId, let child = row.goal["id"]?.string {
                childrenByParent[parent, default: []].append(child)
            }
        }
        var out: [String] = []
        var queue = childrenByParent[id] ?? []
        while !queue.isEmpty {
            let next = queue.removeFirst()
            out.append(next)
            queue.append(contentsOf: childrenByParent[next] ?? [])
        }
        return out
    }

    private func edgeStates(
        for visible: [FGGoalHierarchy<EmptyView>.Row],
        effectiveSelected: Set<String>
    ) -> [String: FGGoalHierarchy<EmptyView>.Edge] {
        var ancestorHighlight: Set<String> = []
        if variant == .associate {
            for id in effectiveSelected {
                ancestorHighlight.formUnion(ancestors(of: id))
            }
        }
        var states: [String: FGGoalHierarchy<EmptyView>.Edge] = [:]
        for row in visible {
            guard let id = row.goal["id"]?.string else { continue }
            if variant == .associate {
                states[id] = (effectiveSelected.contains(id) || ancestorHighlight.contains(id)) ? .selected : .solid
            } else {
                let bulk = bulkConnectorIds.contains(id) && row.parentId.map { bulkConnectorIds.contains($0) } == true
                states[id] = bulk ? .completed : .solid
            }
        }
        return states
    }
}

/// @web goals/GoalPicker
/// Unified goal-picker modal (`filter` | `associate` | `single`) matching `GoalPickerModal`.
struct FGGoalPickerModal: View {
    let variant: FGGoalPickerPanel.Variant
    let title: String
    let options: [(goal: JSONValue, depth: Int)]
    let levels: GoalLevels
    let initial: [String]
    var lockedGoalIds: [String] = []
    var lockedGoalLabel = "Included by session activities"
    var lockedGoalLegend: String? = nil
    var searchPlaceholder = "Search goals..."
    var emptyState = "No goals available."
    var showAncestorControls: Bool? = nil
    var showClear = true
    var requireChange = false
    var confirmLabel: String? = nil
    var confirmLabelForCount: ((Int) -> String)? = nil
    var footerHint: String? = nil
    var initialHideCompleted = false
    let apply: ([String]) -> Void
    let close: () -> Void

    @State private var selected: Set<String> = []
    @State private var seeded = false
    @Environment(\.inFGModal) private var inFGModal

    private enum Layout {
        static let closeSize: CGFloat = 36 // web: client/src/components/atoms/IconButton.module.css .md
        static let closeIconSize: CGFloat = 15 // web: client/src/components/atoms/CloseButton.jsx
        static let buttonRadius: CGFloat = 6 // web: client/src/components/goals/GoalPicker.module.css .primaryButton
        static let dividerHeight: CGFloat = 1 // web: client/src/components/atoms/Modal.module.css .header
        static let none: CGFloat = 0 // web: client/src/components/goals/GoalPicker.module.css .body
        static let footerButtonHeight: CGFloat = 44 // web: client/src/components/goals/GoalPicker.module.css .footer
        static let primaryRatio: CGFloat = 1.3 // web: client/src/components/goals/GoalPicker.module.css .primaryButton
        static let scrimOpacity: Double = 0.5 // web: client/src/components/atoms/ModalBackdrop.module.css .backdrop
        static let disabledOpacity: Double = 0.5 // web: client/src/components/goals/GoalPicker.module.css .primaryButton
    }

    private var confirmDisabled: Bool {
        requireChange && selected == Set(initial)
    }

    private var resolvedConfirmLabel: String {
        if let confirmLabel { return confirmLabel }
        if let confirmLabelForCount { return confirmLabelForCount(selected.count) }
        return variant == .single ? "Select goal" : "Apply (\(selected.count))"
    }

    var body: some View {
        let rows = FGGoalHierarchy<EmptyView>.rows(from: options)
        let card = WebModal(
            title: title,
            primary: nil,
            usesModalBody: false,
            customScroll: true,
            onClose: close
        ) {
            VStack(alignment: .leading, spacing: Layout.none) {
                FGGoalPickerPanel(
                    variant: variant,
                    rows: rows,
                    levels: levels,
                    selected: $selected,
                    lockedGoalIds: Set(lockedGoalIds),
                    lockedGoalLabel: lockedGoalLabel,
                    lockedGoalLegend: lockedGoalLegend,
                    searchPlaceholder: searchPlaceholder,
                    emptyState: emptyState,
                    showAncestorControls: showAncestorControls,
                    initialHideCompleted: initialHideCompleted
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                Rectangle().fill(Palette.border).frame(height: Layout.dividerHeight)
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    if let footerHint {
                        FGText(footerHint, size: .xs, tone: .muted)
                    }
                    GeometryReader { bar in
                        let count = showClear ? 3 : 2
                        let gap = Metric.spacing("sm")
                        let avail = max(0, bar.size.width - gap * CGFloat(count - 1))
                        let units = CGFloat(count - 1) + Layout.primaryRatio
                        let secW = avail / units
                        let priW = avail - secW * CGFloat(count - 1)
                        HStack(spacing: gap) {
                            if showClear {
                                footerButton("Clear", primary: false, width: secW, disabled: false) { selected = [] }
                            }
                            footerButton("Cancel", primary: false, width: secW, disabled: false, action: close)
                            footerButton(resolvedConfirmLabel, primary: true, width: priW, disabled: confirmDisabled) {
                                apply(Array(selected))
                                close()
                            }
                        }
                    }
                    .frame(height: Layout.footerButtonHeight)
                }
                .padding(Metric.spacing("md"))
            }
        }

        Group {
            if inFGModal {
                card
            } else {
                ZStack {
                    Color.black.opacity(Layout.scrimOpacity).ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
                    card
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: Layout.dividerHeight))
                        .paritySurface("modal")
                        .padding(ComponentSpecs.modalBackdrop.root.padding.top)
                        .accessibilityAddTraits(.isModal)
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

    private func footerButton(_ label: String, primary: Bool, width: CGFloat, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FGText(label, size: .md, tone: primary ? .primary : .primary, weight: .semibold)
                .foregroundStyle(primary ? AnyShapeStyle(Color.white) : AnyShapeStyle(Palette.textPrimary))
                .lineLimit(1)
                .frame(width: width, height: Layout.footerButtonHeight)
                .background(primary ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card),
                            in: RoundedRectangle(cornerRadius: Layout.buttonRadius))
                .overlay(RoundedRectangle(cornerRadius: Layout.buttonRadius)
                    .strokeBorder(primary ? Palette.brand : Palette.border, lineWidth: Layout.dividerHeight))
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(disabled)
        .compositingGroup()
        .opacity(disabled ? Layout.disabledOpacity : 1)
    }
}
