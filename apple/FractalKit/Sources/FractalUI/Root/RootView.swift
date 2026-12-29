import FractalDesign
import FractalFeatures
import SwiftUI

/// The app: signed out, downloading, out of date, or in. Screens not yet native are the embedded
/// mobile web, so everything mobile web does works from the first build.
public struct RootView: View {
    @Environment(AppModel.self) private var model
    let legal: LegalVersions
    @State private var signInForm: SignInModel?
    @State private var resetToken: String?

    public init(legal: LegalVersions) { self.legal = legal }

    public var body: some View {
        Group {
            switch model.phase {
            case .starting:
                Color.clear
            case .signedOut:
                if let token = resetToken {
                    ResetPasswordView(
                        model: ResetPasswordModel(app: model, token: token),
                        onSuccess: { message in
                            resetToken = nil
                            let form = signInForm ?? SignInModel(app: model, legal: legal)
                            form.mode = .logIn
                            form.setNotice(message)
                            signInForm = form
                        },
                        onBack: { resetToken = nil })
                } else {
                    SignInView(form: signInForm ?? SignInModel(app: model, legal: legal), appURL: model.configuration.baseURL)
                        .id("\(signInForm.map { ObjectIdentifier($0).hashValue } ?? 0)-\(UITestControl.shared.generation)")
                }
            case .downloading(let count):
                DownloadingView(count: count)
            case .updateRequired:
                UpdateRequiredView(appURL: model.configuration.baseURL)
            case .ready:
                // A UI test's open link builds the screens again at its page (UITestControl). The page is a
                // recipe surface too (`surface: "page"`), within the safe area, as the web's viewport is.
                MainView().id(UITestControl.shared.generation)
                    .paritySurface("page")
            }
        }
        .background(Palette.appBackground)
        .measuresViewport()
        .modifier(AppearanceFollower())
        .onOpenURL { url in
            if UITestControl.shared.handle(url) { return }
            guard let link = SignInDeepLink.parse(url) else { return }
            switch link {
            case .invite(let key, let email):
                resetToken = nil
                let form = signInForm ?? SignInModel(app: model, legal: legal)
                form.applyInvite(key: key, email: email)
                signInForm = form
            case .resetPassword(let token):
                resetToken = token
            }
        }
        .task { model.start() }
    }
}

/// The first download, with what has arrived so far.
struct DownloadingView: View {
    let count: Int

    var body: some View {
        VStack(spacing: Metric.spacing("md")) {
            ProgressView()
            Text("Getting your goals onto this iPhone…").font(Metric.font("md", weight: .medium))
                .foregroundStyle(Palette.textPrimary)
            Text(count == 1 ? "1 record so far" : "\(count) records so far").font(Metric.font("sm"))
                .foregroundStyle(Palette.textMuted).monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// platform/UpdateRequiredScreen.jsx, natively.
struct UpdateRequiredView: View {
    let appURL: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            Text("Update Fractal Goals").font(Metric.font("2xl", weight: .bold)).foregroundStyle(Palette.textPrimary)
            Text("This version is too old to connect. Changes you haven't synced are safe on this device and sync once you update. Until then you can use Fractal Goals in your browser.")
                .font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
            Button("Open in browser") { openURL(appURL) }.buttonStyle(AppButtonStyle(variant: .secondary))
        }
        .padding(Metric.spacing("xl"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .padding(Metric.spacing("lg"))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Signed in. Each route is native once its screen is (apple/PARITY.md); until then it is the
/// embedded mobile web, which handles its own navigation between web screens.
struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Route] = MainView.startPath
    @State private var pages = PageModels()

    /// UI tests can open straight at a page by its web path (`FRACTAL_UI_START=/<root>/programs`, or an open
    /// link: UITestControl), rather than picking the fractal and finding the page each time.
    @MainActor static var startPath: [Route] {
        // `/` is the fractal list, where the navigation starts.
        UITestControl.shared.start.map { $0 == "/" ? [] : [.page($0)] } ?? []
    }

    /// A main page, its model kept for the fractal's session (PageModels).
    private func mainPage(_ route: Route) -> AnyView {
        switch route {
        case .goals(let rootId):
            AnyView(GoalsView(model: pages.model("goals:\(rootId)", make: { GoalsModel(app: model, rootId: rootId) },
                                         reads: { await $0.observe() }), path: $path))
        case .sessions(let rootId):
            AnyView(SessionsView(model: pages.model("sessions:\(rootId)", make: { SessionsModel(app: model, rootId: rootId) },
                                            reads: { await $0.observe() }), path: $path))
        case .notes(let rootId):
            AnyView(NotesView(model: pages.model("notes:\(rootId)", make: { NotesModel(app: model, rootId: rootId) },
                                         reads: { await $0.observe() }), path: $path))
        case .programs(let rootId):
            AnyView(ProgramsView(model: pages.model("programs:\(rootId)", make: { ProgramCalendarModel(app: model, rootId: rootId) },
                                            reads: { await $0.observePrograms() }), path: $path))
        case .analytics(let rootId, _):
            AnyView(AnalyticsView(model: pages.model("analytics:\(rootId)", make: { AnalyticsModel(app: model, rootId: rootId) },
                                                     reads: { _ in }), path: $path))
        default:
            AnyView(EmptyView())
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            SelectionView(model: SelectionModel(app: model), path: $path)
                .scrollLowersKeyboard()
                .navigationDestination(for: Route.self) { route in
                    Group { switch route {
                    case .web(let path): WebScreen(path: path)
                    case .goals, .sessions, .notes, .programs, .analytics(_, nil):
                        // One set of kept pages per fractal: the switcher replaces the route with another fractal's,
                        // and SwiftUI would otherwise keep this view (and the old fractal's pages) in place.
                        MainPages(route: route, make: mainPage).id(route.mainPageRootId)
                            // However the fractal was reached (a card, the switcher, a link), it's now the one last opened.
                            .onAppear { if let rootId = route.mainPageRootId { model.rememberRecentRoot(rootId) } }
                    case .program(let rootId, let programId):
                        ProgramsView(model: pages.model("program:\(programId)", make: {
                            ProgramCalendarModel(app: model, rootId: rootId, focusProgramId: programId)
                        }, reads: { await $0.observePrograms() }), path: $path)
                    case .settings(let rootId, let section): SettingsView(model: SettingsModel(app: model, rootId: rootId), open: section, path: $path)
                    case .createSession(let rootId, let source, let activities):
                        CreateSessionView(model: CreateSessionModel(app: model, rootId: rootId,
                                                                    source: source.flatMap(CreateSessionModel.Source.init(rawValue:)),
                                                                    initialActivityIds: activities), path: $path)
                    // Kept as the main pages are, so going back to them shows what they had at once.
                    case .activities(let rootId):
                        ActivitiesView(model: pages.model("activities:\(rootId)", make: { ActivitiesModel(app: model, rootId: rootId) },
                                                          reads: { await $0.observe() }), path: $path)
                    case .templates(let rootId):
                        TemplatesView(model: pages.model("templates:\(rootId)", make: { TemplatesModel(app: model, rootId: rootId) },
                                                         reads: { await $0.observe() }), path: $path)
                    case .analytics(let rootId, let viewId):
                        AnalyticsView(model: AnalyticsModel(app: model, rootId: rootId, initialViewId: viewId), path: $path)
                    case .goal(let rootId, let goalId, let reviewNoteId, let startReview):
                        GoalsView(model: pages.model("goals:\(rootId)", make: { GoalsModel(app: model, rootId: rootId) },
                                                     reads: { await $0.observe() }), path: $path,
                                  initialGoalId: goalId, initialReviewNoteId: reviewNoteId, startReviewing: startReview)
                    case .session(let rootId, let sessionId, let instanceId):
                        SessionDetailView(model: SessionDetailModel(app: model, rootId: rootId, sessionId: sessionId,
                                                                    selectedInstanceId: instanceId), path: $path)
                    } }
                    .scrollLowersKeyboard()
                }
        }
        .tint(Palette.textPrimary)
        .modifier(ToastHost())
        .background {
            // UI tests wait for this to show the open link they just sent before tapping (UITestControl).
            if UITestControl.enabled {
                Color.clear
                    .accessibilityElement()
                    .accessibilityIdentifier("ui-test.page")
                    .accessibilityValue("\(UITestControl.shared.generation)")
            }
        }
        .onDisappear { pages.stopAll() }
        .onAppear { KeyboardAssist.shared.install() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { model.startPolling() } else { model.stopPolling() }
        }
    }
}

/// ThemeContext: Settings → Appearance's theme — the system's, light, dark, or dark on a schedule —
/// rechecked each minute so a schedule switches on time.
struct AppearanceFollower: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var minute = AppearanceFollower.currentMinute()


    static func currentMinute() -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    func body(content: Content) -> some View {
        let preference = model.themePreference
        let chosen: ColorScheme? = switch preference.mode {
        case .system: nil
        case .light: .light
        case .dark: .dark
        case .schedule: preference.theme(atMinute: minute, systemPrefersLight: true) == .dark ? .dark : .light
        }
        // UI tests pin the theme, as the web's captures do, whatever the account has chosen.
        let scheme = UITestControl.shared.theme ?? chosen
        content
            .preferredColorScheme(scheme)
            .task(id: preference.mode == .schedule) {
                while preference.mode == .schedule && !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(30))
                    minute = Self.currentMinute()
                }
            }
    }
}
