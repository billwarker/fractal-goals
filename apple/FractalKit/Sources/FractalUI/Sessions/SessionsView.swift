import FractalAPI
import FractalDomain
import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/Sessions.jsx at phone width: the Manage buttons, then every session in the query as its full
/// card (SessionCardExpanded.jsx), ten at a time, with Show Filters fixed along the bottom.
struct SessionsView: View {
    @State var model: SessionsModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.viewport) private var viewport
    /// Off for snapshots: the list is drawn in full, without scrolling.
    var scrolls = true
    @State private var deleting: SessionCardContent?
    @State private var failure: String?
    @State private var filtersOpen = false
    @State private var picker: Picker?

    enum Picker { case activities, goals }

    private var isWide: Bool { viewport.width >= 768 }

    var body: some View {
        VStack(spacing: 0) {
            AppHeader(model: HeaderModel(app: app, rootId: model.rootId), current: .sessions, path: $path)
            actions
            if isWide {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        SessionsFilterPane(model: model, hide: {}, picker: $picker)
                    }
                    .frame(width: 310)
                    .background(Palette.card)
                    .overlay(alignment: .trailing) { Rectangle().fill(Palette.border).frame(width: 1) }
                    Group {
                        if scrolls { ScrollView { list } } else { list.frame(maxHeight: .infinity, alignment: .top) }
                    }
                    .frame(maxWidth: .infinity)
                    .gridPaper(spacing: Metric.spacing("lg"))
                }
            } else {
                Group {
                    if scrolls { ScrollView { list } } else { list.frame(maxHeight: .infinity, alignment: .top) }
                }
                .gridPaper(spacing: Metric.spacing("lg"))
            }
        }
        // The page's 16pt grid under all of it, loading or not (App.css under Sessions.module.css's phone size).
        .gridPaper(spacing: Metric.spacing("lg"))
        .overlay(alignment: .bottom) {
            if !isWide {
                MobilePageFooter(label: filtersOpen ? "Hide Filters" : "Show Filters", expanded: filtersOpen) {
                    filtersOpen.toggle()
                }
            }
        }
        .overlay {
            if !isWide {
                BottomSheet(isPresented: $filtersOpen) {
                    SessionsFilterPane(model: model, hide: { filtersOpen = false }, picker: $picker)
                }
            }
        }
        .overlay {
            switch picker {
            case .activities:
                FGActivityPickerModal(activities: Array(model.activities.values), groups: model.groups, initial: model.query.activityIds,
                                      apply: { model.query.activityIds = $0.sorted() }, close: { picker = nil })
            case .goals:
                FGGoalPickerModal(variant: .filter, title: "Filter By Goal", options: model.goalOptions,
                                  levels: app.goalLevels(rootId: model.rootId), initial: model.query.goalIds,
                                  searchPlaceholder: "Search goals",
                                  apply: { model.query.goalIds = $0.sorted() }, close: { picker = nil })
            case nil:
                EmptyView()
            }
        }
        // Speed tests: the page's content is on screen (Perf.mark("page") in UITestControl).
        .onChange(of: model.loaded, initial: true) { _, ready in
            if ready {
                DispatchQueue.main.async { Perf.finish("page") }
            }
        }
        .fgModal(item: $deleting) { card in
            DeleteConfirmView(title: "Delete Session", message: model.deleteMessage(card), confirmText: "Delete Session") {
                do {
                    try await model.delete(card)
                    return true
                } catch {
                    failure = "Failed to delete session: \((error as? APIError)?.message ?? error.localizedDescription)"
                    return false
                }
            }
        }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    /// PageHeader with its title hidden at phone width: the actions in a row that scrolls sideways.
    private var actions: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metric.spacing("md")) {
                HeaderButton(title: "Manage Session Templates", variant: .primary) {
                    path.append(.page("/\(model.rootId)/manage-session-templates"))
                }
                HeaderButton(title: "Manage Activities") { path.append(.page("/\(model.rootId)/manage-activities")) }
            }
            .padding(.horizontal, Metric.spacing("md"))
            .padding(.bottom, Metric.spacing("2xs"))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        // A sideways scroll view takes any height offered: the list below would squeeze it.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Metric.spacing("md"))
        .background(Palette.appBackground)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sessions")
    }

    @ViewBuilder private var list: some View {
        VStack(spacing: 20) {
            if !model.loaded {
                FGLoadingState(label: "Loading sessions…")
            } else if model.cards.isEmpty {
                Text(model.query.hasActiveFilters
                     ? "No sessions match the current filters. Clear a filter or widen the dates."
                     : "Sessions are where you record practice against your goals. Start one with + Add Session at the top.")
                    .font(Metric.font("md")).foregroundStyle(Palette.textMuted).multilineTextAlignment(.center)
                    .padding(40)
            }
            ForEach(model.cards) { card in
                SessionCardView(card: card, model: model, selected: model.selectedId == card.id, path: $path,
                                delete: { deleting = card })
            }
            if model.hasMore {
                VStack(spacing: Metric.spacing("sm")) {
                    Text(model.showingLabel).font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                    Button(action: model.loadMore) {
                        Text(model.loadMoreLabel)
                            .font(Metric.font("md", weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.vertical, 10)
                            .padding(.horizontal, Metric.spacing("xl"))
                            .background(Palette.brand, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
                .padding(.top, 10)
            }
        }
        .padding(Metric.spacing("md"))
        .padding(.bottom, 20 + MobilePageFooter.height - 12)
    }
}

/// components/sessions/SessionCardExpanded.jsx at phone width.
struct SessionCardView: View {
    let card: SessionCardContent
    let model: SessionsModel
    let selected: Bool
    @Binding var path: [Route]
    let delete: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top
            if !card.completedGoals.isEmpty { accomplishments }
            bottom
        }
        .padding(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? ThemeColor("color-bg-card-hover") : Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(selected ? Palette.brand : ThemeColor("color-border-card"), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Button(action: delete) {
                CloseMark().stroke(Palette.textSecondary, style: StrokeStyle(lineWidth: 2.4 * 14 / 24, lineCap: .round))
                    .frame(width: 14, height: 14)
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .padding(Metric.spacing("sm"))
            .accessibilityLabel("Delete session \(card.name)")
        }
        .contentShape(Rectangle())
        .onTapGesture { model.selectedId = card.id }
    }

    private var openPath: String {
        card.isQuick ? "/\(model.rootId)/sessions?quickSessionId=\(card.id)" : "/\(model.rootId)/session/\(card.id)"
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                HStack(spacing: Metric.spacing("sm")) {
                    Button { swapPage { path.append(.page(openPath)) } } label: {
                        if let _ = card.templateName {
                            TemplateNameBadge(name: card.name, color: card.templateColor)
                        } else {
                            Text(card.name).font(Metric.font("lg", weight: .medium)).foregroundStyle(Palette.textPrimary)
                                .lineHeight(16, 24.8)
                        }
                    }
                    .buttonStyle(.plain)
                    CompletionCheckBadge(checked: card.completed, inProgress: card.inProgress, paused: card.paused,
                                         label: card.status)
                }
                if let description = card.description {
                    Text(description).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                }
            }
            .padding(.trailing, Metric.spacing("md"))
            Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    program
                    field("Session Start", card.start.map(model.date))
                }
                GridRow {
                    field("Session End", card.end.map(model.date))
                    field("Last Modified", model.date(card.updatedAt))
                }
                GridRow {
                    field("Duration", card.duration, emphasize: true)
                    Color.clear.frame(height: 0)
                }
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    /// MetaField: the label, then the value, muted and smaller when there is none.
    private func field(_ label: String, _ value: String?, emphasize: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            Text(label).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).lineHeight(11, 17.05)
            if let value, !value.isEmpty {
                Text(value).font(Metric.font("md", weight: emphasize ? .medium : .regular))
                    .foregroundStyle(Palette.textPrimary).lineHeight(14, 21.7)
            } else {
                Text("-").font(Metric.font("xs")).foregroundStyle(Palette.textMuted).lineHeight(12, 18.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var program: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            Text("Program").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).lineHeight(11, 17.05)
            if let program = card.program {
                let dark = scheme == .dark
                let color = program.programColor.map { ThemeColors.adapt($0, dark: dark, minContrast: ThemeColors.textContrast) }
                Button {
                    if let id = program.programId { path.append(.page("/\(model.rootId)/programs/\(id)")) }
                } label: {
                    Text(program.programName).font(Metric.font("sm", weight: .medium))
                        .foregroundStyle(color.map { AnyShapeStyle(Color(hex: $0)) } ?? AnyShapeStyle(Palette.brand))
                }
                .buttonStyle(.plain)
                (Text(program.blockName).fontWeight(.semibold)
                    .foregroundStyle((program.blockColor ?? program.programColor).map {
                        Color(hex: ThemeColors.adapt($0, dark: dark, minContrast: ThemeColors.textContrast))
                    } ?? Palette.brand.color(dark: dark))
                    + Text(" • ").foregroundStyle(Palette.textMuted) + Text(program.dayName).foregroundStyle(Palette.textMuted))
                    .font(Metric.font("2xs"))
            } else {
                // An inline span in the card's 16/24.8 line, unlike MetaField's own block.
                Text("-").font(Metric.font("xs")).foregroundStyle(Palette.textMuted).lineHeight(12, 24.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Completed in Session": the goals reached, as badges in the completed colour.
    private var accomplishments: some View {
        let levels = app.goalLevels(rootId: model.rootId)
        let dark = scheme == .dark
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Text("COMPLETED IN SESSION").font(Metric.font(size: 10)).tracking(0.3).foregroundStyle(Palette.textMuted)
            FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 8, alignment: .top) {
                ForEach(Array(card.completedGoals.enumerated()), id: \.offset) { _, goal in
                    Button {
                        if let id = goal["id"]?.string { path.append(.page("/\(model.rootId)/goals?goal=\(id)")) }
                    } label: {
                        HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                            GoalIcon(shape: levels.icon(for: goal), color: Color(hex: levels.completedColor(dark: dark)),
                                     secondaryColor: Color(hex: levels.completedSecondaryColor(dark: dark)),
                                     isSmart: SmartGoals.isSmart(goal), size: 16)
                                .padding(.top, 1)
                            Text(goal["name"]?.string ?? "").font(Metric.font("sm", weight: .medium))
                                .foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                        }
                        .padding(.vertical, 6)
                        .padding(.leading, 9)
                        .padding(.trailing, 11)
                        .background(ColorMix("color-bg-card-alt", 92, "color-text-muted"), in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    @ViewBuilder private var bottom: some View {
        let instances = card.session["activity_instances"]?.array ?? []
        Group {
            switch card.body {
            case .quick(let activities):
                VStack(spacing: Metric.spacing("md")) {
                    ForEach(Array(activities.enumerated()), id: \.offset) { _, activity in
                        ActivityCardView(content: model.content(for: activity, in: card))
                    }
                }
            case .sections(let sections, let notes):
                VStack(alignment: .leading, spacing: 0) {
                    if viewport.width >= 768 && sections.count > 1 {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: Metric.spacing("md"), alignment: .top),
                                            GridItem(.flexible(), spacing: Metric.spacing("md"), alignment: .top)], spacing: Metric.spacing("md")) {
                            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                                SectionColumnView(section: section, card: card, model: model, instances: instances)
                            }
                        }
                        .padding(.bottom, 4 + 12)
                    } else {
                        VStack(spacing: Metric.spacing("md")) {
                            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                                SectionColumnView(section: section, card: card, model: model, instances: instances)
                            }
                        }
                        .padding(.bottom, 4 + 12)
                    }
                    if let notes {
                        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                            Text("Session Notes:").font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
                            Text(notes).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.cardAlt)
                        .overlay(alignment: .leading) { Rectangle().fill(ThemeColor("color-mode-sets")).frame(width: 3) }
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            case .empty(let message):
                Text(message).font(Metric.font("lg")).foregroundStyle(Palette.textMuted)
                    .multilineTextAlignment(.center).padding(20).frame(maxWidth: .infinity)
            }
        }
        .padding(Metric.spacing("md"))
    }

    struct CloseMark: Shape {
        func path(in rect: CGRect) -> Path {
            let scale = rect.width / 24
            var path = Path()
            path.move(to: CGPoint(x: 6 * scale, y: 6 * scale))
            path.addLine(to: CGPoint(x: 18 * scale, y: 18 * scale))
            path.move(to: CGPoint(x: 18 * scale, y: 6 * scale))
            path.addLine(to: CGPoint(x: 6 * scale, y: 18 * scale))
            return path
        }
    }
}

/// SessionSectionGrid's SectionColumn at phone width: the section's name over a rule, its time, then its
/// work in one column.
struct SectionColumnView: View {
    let section: SessionCardContent.Section
    let card: SessionCardContent
    let model: SessionsModel
    let instances: [JSONValue]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(section.name)
                .font(Metric.font("md", weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
                .lineHeight(14, 21.7)
                .padding(.bottom, Metric.spacing("sm"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
                .padding(.bottom, Metric.spacing("xs"))
            Text(section.duration).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).lineHeight(11, 17.05)
                .padding(.bottom, Metric.spacing("md"))
            if !section.items.isEmpty {
                VStack(spacing: Metric.spacing("sm")) {
                    ForEach(Array(section.items.enumerated()), id: \.offset) { _, item in
                        switch item {
                        case .activity(let activity):
                            ActivityCardView(content: model.content(for: activity, in: card))
                        case .circuit(let circuit):
                            CircuitCardView(circuit: circuit, activities: model.activities, instances: instances)
                        }
                    }
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
    }
}
