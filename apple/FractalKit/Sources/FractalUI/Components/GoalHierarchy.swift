import FractalAPI
import FractalDomain
import FractalDesign
import FractalFeatures
import SwiftUI

private enum GoalHierarchyLayout {
    static let iconSize: CGFloat = 16 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlot
    static let indentStep: CGFloat = 24 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionList
    static let iconCutoutGap: CGFloat = 2 // web: client/src/components/goals/GoalHierarchyList.jsx CONNECTOR_ICON_GAP
    static let rowMinHeight: CGFloat = 28 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionTreeRow
    static let rightSlotMinWidth: CGFloat = 64 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionRightSlot
    static let pickerRowMinHeight: CGFloat = 34 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionListComfortable
    static let rowPadY: CGFloat = 6 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionNodeContent
    static let pickerRowPadY: CGFloat = 5 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionListComfortable (--tree-item-pad-y: 6px less 1pt for SF Pro's taller 14pt line box)
    static let iconTopOffset: CGFloat = 1 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlot
    static let haloPadding: CGFloat = 5 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlotBranchActive
    static let gutterGap: CGFloat = 16 // web: client/src/components/goals/GoalPicker.module.css @media (max-width: 480px) (96px gutter - 86px 3-control row + 6px tree offset)
    static let addSide: CGFloat = 22 // web: client/src/components/goals/GoalHierarchyList.module.css .addSubGoalBtn
    static let addGap: CGFloat = 6 // web: client/src/components/goals/GoalHierarchyList.module.css .addSubGoalBtn
    static let addBorder: CGFloat = 1 // web: client/src/components/goals/GoalHierarchyList.module.css .addSubGoalBtn
    static let addReach: CGFloat = 11 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionListComfortable .addSubGoalBtn
    static let titleSize: CGFloat = 15 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionNodeTitle
    static let titleLineHeight: CGFloat = 18 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionNodeTitle
    static let pickerTitleSize: CGFloat = 14 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionNodeName
    static let pickerTitleLineHeight: CGFloat = 17.5 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionNodeName
    static let lineSelected: CGFloat = 2 // web: client/src/components/goals/GoalHierarchyList.module.css .connectorActive
    static let lineCompleted: CGFloat = 2.25 // web: client/src/design-tokens.css --tree-highlight-width
    static let linePlain: CGFloat = 1 // web: client/src/components/goals/GoalHierarchyList.module.css .connectorLine
    static let dashLength: CGFloat = 5 // web: client/src/components/goals/GoalHierarchyList.module.css .connectorDashed
    static let completedOpacity: Double = 0.88 // web: client/src/design-tokens.css --tree-highlight-opacity
    static let haloRingWidth: CGFloat = 2 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlotBranchActive
    static let haloRingOpacity: Double = 0.72 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlotBranchActive
    static let haloGlowOpacity: Double = 0.52 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlotBranchActive
    static let haloGlowBlur: CGFloat = 8 // web: client/src/components/goals/GoalHierarchyList.module.css .sessionIconSlotBranchActive
}

private struct GoalHierarchyIconAnchors: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

struct FGGoalHierarchyRow: Hashable {
    let goal: JSONValue
    let depth: Int
    let parentId: String?
}

enum FGGoalHierarchyEdge { case selected, completed, solid, dashed }

enum FGGoalHierarchyVariant { case session, selector, plan, filter }

/// @web goals/GoalHierarchyList
/// Unified goal hierarchy tree, generalised from Session Detail's Details pane (`GoalHierarchyRows`).
/// Every row draws a 16pt icon indented 24pt per depth level, joined to its parent by an L-shaped
/// connector cut back 2pt around each icon. Callers can attach an optional leading control gutter
/// (`leftSlot`, e.g. picker checkboxes / bulk arrows) and an optional icon action (`onGoalIconClick`
/// for P4.3 "Scope activities to …") without changing the tree's rows or connectors.
struct FGGoalHierarchy<LeftSlot: View>: View {
    typealias Row = FGGoalHierarchyRow
    typealias Edge = FGGoalHierarchyEdge
    typealias Variant = FGGoalHierarchyVariant

    let rows: [Row]
    let levels: GoalLevels
    let edgeState: [String: Edge]
    var variant: Variant = .session
    var showGoalHighlightHalo = false
    var highlightedIds: Set<String> = []
    var leftSlotWidth: CGFloat = 0
    var open: (String) -> Void
    var onGoalIconClick: ((String) -> Void)? = nil
    var getGoalIconActionLabel: ((JSONValue) -> String?)? = nil
    var getGoalMetaLabel: ((JSONValue) -> String?)? = nil
    /// GoalHierarchyList's `getGoalRightSlot`: a view at the row's right edge (a goal's due date), in place of
    /// the meta label.
    var getGoalRightSlot: ((JSONValue) -> AnyView?)? = nil
    var isRowLocked: ((String) -> Bool)? = nil
    var addSubGoal: ((String) -> Void)? = nil
    var leftSlot: (Row) -> LeftSlot

    @Environment(\.colorScheme) private var scheme

    private typealias Layout = GoalHierarchyLayout
    private typealias IconAnchors = GoalHierarchyIconAnchors

    init(
        rows: [Row],
        levels: GoalLevels,
        edgeState: [String: Edge] = [:],
        variant: Variant = .session,
        showGoalHighlightHalo: Bool = false,
        highlightedIds: Set<String> = [],
        leftSlotWidth: CGFloat = 0,
        open: @escaping (String) -> Void,
        onGoalIconClick: ((String) -> Void)? = nil,
        getGoalIconActionLabel: ((JSONValue) -> String?)? = nil,
        getGoalMetaLabel: ((JSONValue) -> String?)? = nil,
        getGoalRightSlot: ((JSONValue) -> AnyView?)? = nil,
        isRowLocked: ((String) -> Bool)? = nil,
        addSubGoal: ((String) -> Void)? = nil,
        @ViewBuilder leftSlot: @escaping (Row) -> LeftSlot
    ) {
        self.rows = rows
        self.levels = levels
        self.edgeState = edgeState
        self.variant = variant
        self.showGoalHighlightHalo = showGoalHighlightHalo
        self.highlightedIds = highlightedIds
        self.leftSlotWidth = leftSlotWidth
        self.open = open
        self.onGoalIconClick = onGoalIconClick
        self.getGoalIconActionLabel = getGoalIconActionLabel
        self.getGoalMetaLabel = getGoalMetaLabel
        self.getGoalRightSlot = getGoalRightSlot
        self.isRowLocked = isRowLocked
        self.addSubGoal = addSubGoal
        self.leftSlot = leftSlot
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.self) { row in
                rowView(row)
            }
        }
        .backgroundPreferenceValue(IconAnchors.self) { anchors in
            GeometryReader { box in
                let dark = scheme == .dark
                let centre = { (id: String) -> (point: CGPoint, radius: CGFloat)? in
                    anchors[id].map { anchor in
                        let rect = box[anchor]
                        return (CGPoint(x: rect.midX, y: rect.midY), max(rect.width, rect.height) / 2)
                    }
                }
                let edges: [(from: CGPoint, to: CGPoint, state: Edge)] = rows.compactMap { row in
                    guard let id = row.goal["id"]?.string, let parent = row.parentId,
                          let from = centre(parent)?.point, let to = centre(id)?.point else { return nil }
                    return (from, to, edgeState[id] ?? .dashed)
                }
                let cutouts = rows.compactMap { $0.goal["id"]?.string.flatMap(centre) }
                Canvas { context, _ in
                    for state in [Edge.dashed, .solid, .completed, .selected] {
                        for edge in edges where edge.state == state {
                            var path = Path()
                            path.move(to: edge.from)
                            path.addLine(to: CGPoint(x: edge.from.x, y: edge.to.y))
                            path.addLine(to: edge.to)
                            let color: Color, width: CGFloat, dash: [CGFloat], opacity: Double
                            switch state {
                            case .selected:
                                (color, width, dash, opacity) = (ThemeColor("color-brand-secondary").color(dark: dark), Layout.lineSelected, [], 1)
                            case .completed:
                                (color, width, dash, opacity) = (ThemeColor("color-active-branch-line").color(dark: dark), Layout.lineCompleted, [], Layout.completedOpacity)
                            case .solid:
                                (color, width, dash, opacity) = (Palette.border.color(dark: dark), Layout.linePlain, [], 1)
                            case .dashed:
                                (color, width, dash, opacity) = (Palette.border.color(dark: dark), Layout.linePlain, [Layout.dashLength, Layout.dashLength], 1)
                            }
                            context.opacity = opacity
                            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .square, lineJoin: .miter, dash: dash))
                        }
                    }
                    context.opacity = 1
                    context.blendMode = .destinationOut
                    for cutout in cutouts {
                        let r = cutout.radius + Layout.iconCutoutGap
                        context.fill(Path(ellipseIn: CGRect(x: cutout.point.x - r, y: cutout.point.y - r, width: r * 2, height: r * 2)), with: .color(.black))
                    }
                }
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func rowView(_ row: Row) -> some View {
        let id = row.goal["id"]?.string ?? ""
        let name = row.goal["name"]?.string ?? ""
        let dark = scheme == .dark
        let done = row.goal["completed"]?.bool == true
        let isHighlighted = highlightedIds.contains(id) || edgeState[id] == .selected
        let iconColor = Color(hex: done ? levels.completedColor(dark: dark) : levels.color(for: row.goal, dark: dark))
        let secondaryColor = Color(hex: done ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: row.goal, dark: dark))

        let isPicker = variant == .filter || variant == .selector
        let isLocked = isRowLocked?(id) ?? false
        HStack(alignment: .top, spacing: leftSlotWidth > 0 ? Layout.gutterGap : 0) {
            if leftSlotWidth > 0 {
                leftSlot(row)
                    .padding(.top, isPicker ? Layout.pickerRowPadY : 0)
                    .frame(width: leftSlotWidth, alignment: .trailing)
            }
            let rowBody = HStack(alignment: .top, spacing: Metric.spacing("md")) {
                iconView(row: row, id: id, iconColor: iconColor, secondaryColor: secondaryColor, isHighlighted: isHighlighted)
                    .anchorPreference(key: IconAnchors.self, value: .bounds) { [id: $0] }
                    .padding(.top, Layout.iconTopOffset)
                // web: GoalHierarchyList.module.css .sessionListComfortable .sessionNodeName (font-weight: 700; .semibold on iOS matches Inter 700's advance width)
                let labelView = Text(name)
                    .font(Metric.font("md", weight: isPicker ? .semibold : (isHighlighted ? .semibold : .medium)))
                    .foregroundStyle(Palette.textPrimary)
                    .lineHeight(isPicker ? Layout.pickerTitleSize : Layout.titleSize,
                                isPicker ? Layout.pickerTitleLineHeight : Layout.titleLineHeight)
                    .fixedSize(horizontal: false, vertical: true)
                if isPicker && isLocked {
                    labelView
                } else if isPicker {
                    Button { open(id) } label: {
                        InlineTextBox { labelView }
                    }
                    .buttonStyle(BareButtonStyle())
                } else {
                    labelView
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.default) { open(id) }
                }
                // .addSubGoalBtn: "+" after the name of the goal whose icon is chosen (showAddChild).
                let showAddChild = addSubGoal != nil && !done && (row.goal["paused"]?.bool != true)
                    && GoalTree.childTypeName(for: row.goal["type"]?.string) != nil
                    && (onGoalIconClick == nil || highlightedIds.contains(id))
                if showAddChild, let addSubGoal {
                    Button { addSubGoal(id) } label: {
                        FGText("+", size: .md, tone: .secondary, weight: .bold)
                            .padding(.horizontal, Metric.spacing("xs"))
                            .frame(minWidth: Layout.addSide, minHeight: Layout.addSide)
                            .background(ColorMix("color-bg-input", 72, "transparent"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: Layout.addBorder))
                    }
                    .buttonStyle(.plain)
                    .touchArea(Layout.addReach) { addSubGoal(id) }
                    .padding(.leading, Layout.addGap - Metric.spacing("md"))
                    .accessibilityLabel("Add a child goal under \(name)")
                }
                if isPicker, let meta = getGoalMetaLabel?(row.goal), !meta.isEmpty {
                    Text(meta)
                        .font(Metric.font("xs", weight: .semibold))
                        .foregroundStyle(Palette.brand)
                }
                if !isPicker {
                    Spacer(minLength: Metric.spacing("xs"))
                }
                if !isPicker, let slot = getGoalRightSlot?(row.goal) {
                    // `.sessionRightSlot`: xs, right-aligned, at least 64pt wide, on one line.
                    slot.font(Metric.font("xs")).lineLimit(1).fixedSize()
                        .frame(minWidth: Layout.rightSlotMinWidth, alignment: .trailing)
                } else if !isPicker, let meta = getGoalMetaLabel?(row.goal), !meta.isEmpty {
                    let isNone = meta == "No deadline"
                    Text(meta)
                        .font(Metric.font("2xs", weight: isNone ? .regular : .semibold)).monospacedDigit()
                        .italic(isNone)
                        .foregroundStyle(isNone ? Palette.textMuted : Palette.textSecondary)
                        .fixedSize()
                }
            }
            .padding(.leading, CGFloat(row.depth) * Layout.indentStep + (variant == .session && onGoalIconClick != nil ? 13 : 0))
            .padding(.vertical, isPicker ? Layout.pickerRowPadY : 0)
            .frame(maxWidth: .infinity, minHeight: isPicker ? Layout.pickerRowMinHeight : (variant == .session && onGoalIconClick != nil ? 30 : Layout.rowMinHeight), alignment: .leading)
            if isPicker {
                rowBody
                    .accessibilityElement(children: .contain)
            } else {
                rowBody
                    .contentShape(Rectangle())
                    .onTapGesture { open(id) }
            }
        }
        .padding(.vertical, (isPicker || (variant == .session && onGoalIconClick != nil)) ? 0 : Layout.rowPadY)
    }

    @ViewBuilder
    private func iconView(row: Row, id: String, iconColor: Color, secondaryColor: Color, isHighlighted: Bool) -> some View {
        let glyph = GoalIcon(
            shape: levels.icon(for: row.goal),
            color: iconColor,
            secondaryColor: secondaryColor,
            isSmart: SmartGoals.isSmart(row.goal),
            size: Layout.iconSize
        )
        .frame(width: Layout.iconSize, height: Layout.iconSize)
        .overlay {
            // .sessionIconSlotBranchActive::after: a gold ring 5pt outside the icon (2pt of the secondary brand
            // colour at 72%) with a soft glow, over the icon.
            if showGoalHighlightHalo && isHighlighted {
                let ring = ThemeColor("color-brand-secondary").color(dark: scheme == .dark)
                Circle()
                    .strokeBorder(ring.opacity(Layout.haloRingOpacity), lineWidth: Layout.haloRingWidth)
                    .frame(width: Layout.iconSize + Layout.haloPadding * 2, height: Layout.iconSize + Layout.haloPadding * 2)
                    .shadow(color: ring.opacity(Layout.haloGlowOpacity), radius: Layout.haloGlowBlur / 2)
                    .allowsHitTesting(false)
            }
        }

        if let onGoalIconClick {
            let iconBox = ComponentSpecs.iconButtonPlainSm.root
            Button { onGoalIconClick(id) } label: {
                glyph
                    .frame(width: variant == .session ? iconBox.width : Layout.iconSize,
                           height: variant == .session ? iconBox.height : Layout.iconSize)
                    .background(Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(getGoalIconActionLabel?(row.goal) ?? "Scope activities to \(row.goal["name"]?.string ?? "")")
            .frame(width: Layout.iconSize, height: Layout.iconSize)
        } else {
            glyph
                .accessibilityHidden(true)
        }
    }
}

extension FGGoalHierarchy where LeftSlot == EmptyView {
    init(
        rows: [Row],
        levels: GoalLevels,
        edgeState: [String: Edge] = [:],
        variant: Variant = .session,
        showGoalHighlightHalo: Bool = false,
        highlightedIds: Set<String> = [],
        open: @escaping (String) -> Void,
        onGoalIconClick: ((String) -> Void)? = nil,
        getGoalIconActionLabel: ((JSONValue) -> String?)? = nil,
        getGoalMetaLabel: ((JSONValue) -> String?)? = nil,
        getGoalRightSlot: ((JSONValue) -> AnyView?)? = nil,
        addSubGoal: ((String) -> Void)? = nil
    ) {
        self.init(
            rows: rows,
            levels: levels,
            edgeState: edgeState,
            variant: variant,
            showGoalHighlightHalo: showGoalHighlightHalo,
            highlightedIds: highlightedIds,
            leftSlotWidth: 0,
            open: open,
            onGoalIconClick: onGoalIconClick,
            getGoalIconActionLabel: getGoalIconActionLabel,
            getGoalMetaLabel: getGoalMetaLabel,
            getGoalRightSlot: getGoalRightSlot,
            addSubGoal: addSubGoal,
            leftSlot: { _ in EmptyView() }
        )
    }

    /// Converts flat `(goal, depth)` tuples (such as `model.goalOptions`) into `Row`s with parent links.
    static func rows(from options: [(goal: JSONValue, depth: Int)]) -> [Row] {
        var stack: [(depth: Int, id: String)] = []
        return options.map { option in
            let id = option.goal["id"]?.string ?? ""
            while let last = stack.last, last.depth >= option.depth { stack.removeLast() }
            let parentId = stack.last?.id
            stack.append((option.depth, id))
            return Row(goal: option.goal, depth: option.depth, parentId: parentId)
        }
    }
}

/// Matches CSS `display: inline` button box geometry: hugs the text on a single line,
/// and spans the available row width once the text wraps across multiple lines.
private struct InlineTextBox: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(.unspecified)
        let constrained = child.sizeThatFits(proposal)
        if let maxWidth = proposal.width, constrained.height > ideal.height {
            return CGSize(width: maxWidth, height: constrained.height)
        }
        return constrained
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
