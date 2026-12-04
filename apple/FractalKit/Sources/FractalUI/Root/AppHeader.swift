import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Persists the header's horizontal pan offset across all screens (both kept MainPages and pushed routes)
/// so switching tabs or opening Session Detail never jumps the header back to 0.
@Observable @MainActor
final class HeaderScrollState {
    static let shared = HeaderScrollState()
    var offsetX: CGFloat = 0
}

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
    @Environment(\.switchMainPage) private var switchMainPage
    @State private var switcherOpen = false
    @State private var switchingTo: Route?
    @State private var settingsOpen = false
    @State private var scrollPosition = ScrollPosition(x: HeaderScrollState.shared.offsetX)
    @State private var scrolling = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metric.spacing("md")) {
                switcher
                sessionAction
                HStack(spacing: 0) {
                    ForEach(Section.allCases, id: \.self) { section in
                        tab(section)
                    }
                }
                textButton("SETTINGS", color: Palette.textSecondary) {
                    settingsOpen = true
                }
                if model.isAiEnabled {
                    textButton("ASK AI", color: Palette.brand) {
                        path.append(.web("/\(model.rootId)/goals?agent=open"))
                    }
                }
                textButton("EXIT", color: Palette.textMuted) {
                    HeaderScrollState.shared.offsetX = 0
                    path.removeAll()
                }
            }
        }
        .scrollPosition($scrollPosition)
        .onScrollPhaseChange { _, phase in scrolling = phase.isScrolling }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x + $0.contentInsets.leading } action: { _, x in
            if scrolling { HeaderScrollState.shared.offsetX = max(0, x) }
        }
        .onAppear {
            scrollPosition.scrollTo(x: HeaderScrollState.shared.offsetX)
        }
        .onChange(of: HeaderScrollState.shared.offsetX) { _, x in
            if !scrolling { scrollPosition.scrollTo(x: x) }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(height: 48)
        .padding(.top, Metric.spacing("sm"))
        .padding(.horizontal, Metric.spacing("md"))
        .background(Palette.header)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        .fgModal(isPresented: $settingsOpen, size: SettingsView.modalSize) {
            SettingsView(model: SettingsModel(app: app, rootId: model.rootId), open: nil, path: $path) {
                settingsOpen = false
            }
        }
        .task { await model.observe() }
    }

    private var dark: Bool { scheme == .dark }

    /// FractalSwitcher: the fractal's icon with a chevron, tinted while open; tapping drops down the other
    /// root fractals with their GoalIcons and uppercase names (AppRouter.module.css .fractalSwitcher*).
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
            .background(switcherOpen ? AnyShapeStyle(ColorMix("color-brand-primary", 12, "transparent")) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                .strokeBorder(switcherOpen ? AnyShapeStyle(ColorMix("color-brand-primary", 48, "transparent")) : AnyShapeStyle(.clear), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel("Switch fractal")
        .fgDropdown(isPresented: $switcherOpen, margin: 12, offset: 8, onClosed: {
            guard let next = switchingTo else { return }
            switchingTo = nil
            swapPage { path = [next] }
        }) { switcherMenu }
    }

    /// .fractalSwitcherMenu: the screen's width less 12pt each side, rows with no rules between them.
    private var switcherMenu: some View {
        let shape = RoundedRectangle(cornerRadius: Metric.radius("sm"))
        return VStack(alignment: .leading, spacing: 0) {
            if model.otherFractals.isEmpty {
                Text("NO OTHER FRACTALS AVAILABLE")
                    .font(Metric.font("2xs", weight: .semibold)).tracking(11 * 0.04).foregroundStyle(Palette.textMuted)
                    .frame(minHeight: 22)
                    .padding(.horizontal, Metric.spacing("sm") + 1)
            } else {
                ForEach(model.otherFractals, id: \.id) { fractal in
                    let levels = app.goalLevels(rootId: fractal.id)
                    Button {
                        // The switch waits for the dropdown to close (fgDropdown's onClosed): made while it's
                        // closing, the navigation was dropped and the fractal didn't change.
                        model.remember(fractal.id)
                        switchingTo = (current ?? .goals).route(fractal.id)
                        switcherOpen = false
                    } label: {
                        HStack(spacing: Metric.spacing("sm")) {
                            GoalIcon(shape: levels.icon(for: fractal.goal),
                                     color: Color(hex: levels.color(for: fractal.goal, dark: dark)),
                                     secondaryColor: Color(hex: levels.secondaryColor(for: fractal.goal, dark: dark)),
                                     isSmart: fractal.isSmart, size: 22)
                            // .fractal-title: 13pt semibold, uppercase, 0.08em apart, on a 22pt line.
                            Text(fractal.name.uppercased())
                                .font(Metric.font("sm", weight: .semibold))
                                .tracking(13 * 0.08)
                                .foregroundStyle(Palette.textPrimary)
                                .lineLimit(1)
                                .frame(minHeight: 22)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Metric.spacing("sm") + 1)
                        .padding(.vertical, Metric.spacing("xs") + 1)
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(BareButtonStyle())
                }
            }
        }
        .padding(.vertical, 5 + 1)
        .background(Palette.header, in: shape)
        .overlay(shape.strokeBorder(ColorMix("color-brand-primary", 34, "color-border"), lineWidth: 1))
        // The web sets this shadow directly, not from a --shadow token.
        .shadow(color: .black.opacity(0.32), radius: 20, x: 0, y: 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Available fractals")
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
            swapPage {
                path.append(.page(active.map { "/\(model.rootId)/session/\($0.id)" } ?? "/\(model.rootId)/create-session"))
            }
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
            .background(background, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay {
                if let border { RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(border, lineWidth: 1) }
            }
        }
        .buttonStyle(.plain)
        // The web's button reads as its text; the status ring beside it is decorative.
        .accessibilityLabel(label)
    }

    private func tab(_ section: Section) -> some View {
        let selected = section == current
        return Button {
            guard !selected else { return }
            // Speed tests: from the tap to the page's content (each page's `Perf.finish("page")`).
            Perf.mark("page", "page", "switch/\(section.rawValue.lowercased())")
            let route = section.route(model.rootId)
            // Inside the kept main pages: show that page as it was (MainPages).
            if let switchMainPage, route.isMainPage {
                switchMainPage(route)
                return
            }
            // Elsewhere the page swaps in place with no slide, as the web's router does.
            swapPage {
                if let last = path.last, last.isMainPage { path[path.count - 1] = route } else { path.append(route) }
            }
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
