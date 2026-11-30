import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The mobile branch of components/layout/NavigationHeader.jsx, sized as AppRouter.module.css sets it
/// at phone widths: one row that scrolls sideways, holding the fractal switcher, the session action,
/// the sections with the current one underlined, then Settings and Exit.
struct AppHeader: View {
    enum Section: String, CaseIterable {
        case goals, programs, sessions, notes, analytics

        /// Each section's native screen.
        func route(_ rootId: String) -> Route {
            switch self {
            case .goals: .goals(rootId: rootId)
            case .sessions: .sessions(rootId: rootId)
            case .notes: .notes(rootId: rootId)
            case .programs: .programs(rootId: rootId)
            case .analytics: .analytics(rootId: rootId)
            }
        }
    }

    @State var model: HeaderModel
    let current: Section?
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @Environment(\.viewport) private var viewport
    @State private var switcherOpen = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                switcher
                sessionAction
                HStack(spacing: 0) {
                    ForEach(Section.allCases, id: \.self) { section in
                        tab(section)
                    }
                }
                textButton("SETTINGS", color: Palette.textSecondary) {
                    path.append(.settings(rootId: model.rootId, section: "general"))
                }
                if model.isAiEnabled {
                    textButton("ASK AI", color: Palette.brand) {
                        path.append(.web("/\(model.rootId)/goals?agent=open"))
                    }
                }
                textButton("EXIT", color: Palette.textMuted) { path.removeAll() }
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(height: 48)
        .padding(.top, 8)
        .padding(.horizontal, 12)
        .background(Palette.header)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        .task { await model.observe() }
    }

    private var dark: Bool { scheme == .dark }

    /// The fractal's icon with a chevron; tapping opens a web-style popover listing the other root
    /// fractals with their GoalIcons and uppercase names.
    private var switcher: some View {
        Button { switcherOpen.toggle() } label: {
            HStack(spacing: 3) {
                if let root = model.root {
                    GoalIcon(shape: model.levels.icon(for: root.goal),
                             color: Color(hex: model.levels.color(for: root.goal, dark: dark)),
                             secondaryColor: Color(hex: model.levels.secondaryColor(for: root.goal, dark: dark)),
                             isSmart: root.isSmart, size: 30)
                }
                Text("▾").font(Metric.font(size: 9)).foregroundStyle(Palette.textMuted)
            }
            .frame(width: viewport.atMost(360) ? 46 : 52, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Switch fractal")
        .popover(isPresented: $switcherOpen, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 0) {
                if model.otherFractals.isEmpty {
                    Text("No other fractals available")
                        .font(Metric.font(size: 13)).foregroundStyle(Palette.textMuted)
                        .padding(14)
                } else {
                    ForEach(Array(model.otherFractals.enumerated()), id: \.element.id) { idx, fractal in
                        let levels = app.goalLevels(rootId: fractal.id)
                        if idx > 0 { Rectangle().fill(Palette.border).frame(height: 1) }
                        Button {
                            switcherOpen = false
                            model.remember(fractal.id)
                            path = [(current ?? .goals).route(fractal.id)]
                        } label: {
                            HStack(spacing: 10) {
                                GoalIcon(shape: levels.icon(for: fractal.goal),
                                         color: Color(hex: levels.color(for: fractal.goal, dark: dark)),
                                         secondaryColor: Color(hex: levels.secondaryColor(for: fractal.goal, dark: dark)),
                                         isSmart: fractal.isSmart, size: 18)
                                Text(fractal.name.uppercased())
                                    .font(Metric.font(size: 12, weight: .bold))
                                    .tracking(0.4)
                                    .foregroundStyle(Palette.textPrimary)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(minWidth: 260, maxWidth: 340, alignment: .leading)
            .background(Palette.card)
            .presentationCompactAdaptation(.popover)
        }
    }

    /// NavigationSessionAction.jsx: adds a session, or opens the one in progress.
    private var sessionAction: some View {
        let active = model.activeSession
        let label = active.map { $0.paused ? "SESSION PAUSED" : "SESSION IN PROGRESS" } ?? "+ ADD SESSION"
        let background = active.map { ThemeColor($0.paused ? "color-session-paused-bg" : "color-session-active-bg") }
            ?? Palette.success
        let foreground = active.map { ThemeColor($0.paused ? "color-session-paused-text" : "color-session-active-text") }
            ?? ThemeColor("color-text-inverse")
        let border = active.map { ThemeColor($0.paused ? "color-session-paused-border" : "color-session-active-border") }
        return Button {
            path.append(.page(active.map { "/\(model.rootId)/session/\($0.id)" } ?? "/\(model.rootId)/create-session"))
        } label: {
            HStack(spacing: 6) {
                Text(label)
                    .font(Metric.font(size: viewport.atMost(360) ? 9 : 10, weight: .bold))
                    .foregroundStyle(foreground)
                    .lineLimit(1)
                if let active {
                    SessionStatusBadge(paused: active.paused, color: foreground)
                }
            }
            // .mobileTopAddBtn: clamp(150px, 42vw, 190px), 140px at 360px and below.
            .frame(width: viewport.atMost(360) ? 140 : Viewport.clamp(150, viewport.vw(42), 190), height: 34)
            .background(background, in: RoundedRectangle(cornerRadius: 4))
            .overlay {
                if let border { RoundedRectangle(cornerRadius: 4).strokeBorder(border, lineWidth: 1) }
            }
        }
        .buttonStyle(.plain)
    }

    private func tab(_ section: Section) -> some View {
        let selected = section == current
        return Button {
            guard !selected else { return }
            path.append(section.route(model.rootId))
        } label: {
            Text(section.rawValue.uppercased())
                .font(Metric.font(size: 10, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(selected ? Palette.brand : Palette.textMuted)
                .frame(minWidth: 88, minHeight: 48)
                .overlay(alignment: .bottom) {
                    GeometryReader { box in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(selected ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(.clear))
                            .frame(width: box.size.width / 2, height: 2)
                            .position(x: box.size.width / 2, y: box.size.height - 1)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func textButton(_ title: String, color: ThemeColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Metric.font(size: viewport.atMost(360) ? 9 : 11, weight: .medium))
                .tracking(0.5)
                .foregroundStyle(color)
                .padding(.horizontal, 10)
                .frame(height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// CompletionCheckBadge (inProgress / paused) for the header's session action button.
private struct SessionStatusBadge: View {
    let paused: Bool
    let color: ThemeColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if paused {
            Circle()
                .fill(color.opacity(0.16))
                .overlay(Circle().strokeBorder(color.opacity(0.55), lineWidth: 1))
                .overlay {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(color)
                }
                .frame(width: 15, height: 15)
                .accessibilityLabel("Paused session")
        } else {
            TimelineView(.animation(paused: reduceMotion)) { timeline in
                let angle = reduceMotion ? 0.0 : (timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.1) / 1.1) * 360.0
                ZStack {
                    Circle().stroke(color.opacity(0.25), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: 0.72)
                        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(angle))
                }
                .frame(width: 15, height: 15)
            }
            .accessibilityLabel("Session in progress")
        }
    }
}
