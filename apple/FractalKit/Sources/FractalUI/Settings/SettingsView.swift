import AuthenticationServices
import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// SettingsModal at phone width (MobileSettings): opens on the sections as a list; opening one replaces the
/// list, with "All settings" to go back. General, Account and Cloud Storage are native; Goal
/// Characteristics, AI Connections and Getting Started open the web's settings at that section for now.
struct SettingsView: View {
    @State var model: SettingsModel
    @State var open: String?
    @Binding var path: [Route]
    var onDismiss: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    /// SettingsModal.module.css `.modalShell` dimensions.
    private enum Web {
        static let maxWidth: CGFloat = 800
        static let maxHeight: CGFloat = 620
        static let edgeInset: CGFloat = 32
        // The row as the web draws it: `.mobileItem`'s 56pt minimum, which its label and summary lines grow to 63.
        static let mobileRowMinHeight: CGFloat = 63 // web: client/src/components/modals/SettingsModal.module.css .mobileItem
    }

    static func modalSize(in container: CGSize) -> CGSize {
        CGSize(width: min(Web.maxWidth, container.width - Web.edgeInset),
               height: min(Web.maxHeight, container.height - Web.edgeInset))
    }

    static let native: Set<String> = ["general", "styling", "account", "ai-connections", "storage", "getting-started", "sync"]

    private var sections: [(id: String, label: String, summary: String)] {
        SettingsModel.sections.filter {
            if $0.id == "styling" { return model.rootId != nil }
            if $0.id == "getting-started" { return model.onboarding?["enabled"]?.bool == true }
            // useVisibleSettingsSections: when the deployment allows AI, or the account has a connection to revoke.
            if $0.id == "ai-connections" {
                return model.flags["ai_agent_connectors"] == true || model.flags["ai_agent_embedded"] == true
                    || !(model.agentConnections?.isEmpty ?? true)
            }
            return true
        }
    }

    private func close() {
        if let onDismiss { onDismiss() } else { dismiss() }
    }

    private func navigate(_ route: Route) {
        onDismiss?()
        path.append(route)
    }

    var body: some View {
        WebModal(title: "Settings", usesModalBody: false, fillHeight: true, customScroll: true, onClose: close) {
            if let open, let section = sections.first(where: { $0.id == open }) {
                VStack(spacing: 0) {
                    sectionHeader(section.label)
                    ScrollView {
                        Group {
                            switch open {
                            case "general": GeneralSettingsPage(model: model)
                            case "styling": GoalCharacteristicsPage(model: model)
                            case "account": AccountSettingsPage(model: model)
                            case "ai-connections": AIConnectionsPage(model: model)
                            case "getting-started": GettingStartedPage(model: model)
                            case "sync": SyncSettingsPage()
                            default: StorageSettingsPage(model: model)
                            }
                        }
                        .padding(.horizontal, Metric.spacing("lg")).padding(.top, Metric.spacing("md")).padding(.bottom, Metric.spacing("xl"))
                    }
                }
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Palette.card)
        .task {
            await model.loadOnboarding()
            await model.loadAgent()
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                    if index > 0 { SettingsDivider() }
                    Button {
                        if Self.native.contains(section.id) {
                            open = section.id
                        } else {
                            navigate(.web("/\(model.rootId.map { "\($0)/goals" } ?? "")?settings=\(section.id)"))
                        }
                    } label: {
                        HStack(spacing: Metric.spacing("md")) {
                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                Text(section.label).font(Metric.font("lg", weight: .medium)).foregroundStyle(Palette.textPrimary)
                                Text(section.summary).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                            }
                            Spacer()
                            FGIcon(WebIcons.chevron, rotation: .degrees(-90)).foregroundStyle(Palette.textSecondary)
                        }
                        .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, Metric.spacing("sm"))
                        .frame(minHeight: Web.mobileRowMinHeight).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Rectangle().fill(Palette.border).frame(height: 1).padding(.top, Metric.spacing("md"))
                HStack(spacing: Metric.spacing("lg")) {
                    Button { navigate(.web("/privacy")) } label: {
                        FGText("Privacy Policy", size: .sm, tone: .muted)
                            .padding(.vertical, Metric.spacing("md"))
                            .background(Color.clear).contentShape(Rectangle())
                    }
                    Button { navigate(.web("/terms")) } label: {
                        FGText("Terms of Service", size: .sm, tone: .muted)
                            .padding(.vertical, Metric.spacing("md"))
                            .background(Color.clear).contentShape(Rectangle())
                    }
                    Spacer()
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, Metric.spacing("md"))
            }
            .padding(.top, Metric.spacing("sm"))
            .padding(.bottom, Metric.spacing("sm"))
        }
    }

    /// `.mobileSectionHeader`: "All settings" back to the list, and the section's name as a breadcrumb.
    private func sectionHeader(_ label: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: Metric.spacing("sm")) {
                Button { open = nil } label: {
                    HStack(spacing: Metric.spacing("2xs")) {
                        FGIcon(WebIcons.chevron, rotation: .degrees(90))
                        Text("All settings").font(Metric.font("md"))
                    }
                }
                .buttonStyle(BackButtonStyle())
                Spacer()
                Text(label).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                    .padding(.trailing, Metric.spacing("sm"))
            }
            .padding(.horizontal, Metric.spacing("sm"))
            Rectangle().fill(Palette.border).frame(height: 1).padding(.horizontal, Metric.spacing("md"))
        }
    }
}

/// SettingsModal.module.css `.back`: the whole 44pt row is the button, as the web's is.
private struct BackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Palette.brand)
            .padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: WebCSS.SettingsModal.back.minHeight)
            .contentShape(Rectangle())
    }
}

// MARK: SettingsSection.jsx

struct SettingsDivider: View {
    var body: some View { Rectangle().fill(Palette.border.opacity(0.55)).frame(height: 1) }
}

/// A titled group of rows: the rule right under the title, a description below it.
/// @web settings/SettingsSection
struct SettingsSection<Content: View>: View {
    let title: String
    var description: String?
    var danger = false
    @ViewBuilder let content: Content

    var body: some View {
        // SettingsSection's measured title, description and rows (ComponentSpecs.settingsSection).
        let spec = ComponentSpecs.settingsSection
        let titleBox = spec[part: "title"] ?? spec.root
        let descriptionBox = spec[part: "description"] ?? spec.root
        let rowBox = spec[part: "row"] ?? spec.root
        VStack(alignment: .leading, spacing: 0) {
            Text(title).specText(titleBox).foregroundStyle(danger ? Palette.danger : Palette.textPrimary)
                .padding(.bottom, titleBox.padding.bottom)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The rule under the title takes its own height, as the web's border does.
                .padding(.bottom, 1)
                .overlay(alignment: .bottom) { Rectangle().fill(danger ? AnyShapeStyle(Palette.danger.opacity(0.4)) : AnyShapeStyle(Palette.border)).frame(height: 1) }
                // The heading is the whole title box, rule included, as the web's <h4> is.
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            if let description {
                Text(description).specText(descriptionBox).padding(.top, titleBox.space(to: descriptionBox))
            }
            // Rows follow the header's own margin; after a description, where the web put them.
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.top, description == nil ? WebCSS.SettingsSection.header.marginBottom : descriptionBox.space(to: rowBox))
        }
        .padding(danger ? Metric.spacing("md") : 0)
        .background(danger ? AnyShapeStyle(Palette.danger.opacity(0.05)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay {
            if danger { RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.danger, lineWidth: 1) }
        }
    }
}

/// One setting: label and help, the control beside it (or under it when `stacked`). On a phone only a switch
/// stays beside its label; anything wider moves under it, as SettingsSection.module.css's phone rule has it.
struct SettingsRow<Control: View>: View {
    let label: String
    var description: String?
    var stacked = false
    var first = false
    @ViewBuilder let control: Control
    @Environment(\.viewport) private var viewport

    var body: some View {
        let stacked = stacked || viewport.isMobile && Control.self != SettingsSwitch.self
        VStack(spacing: 0) {
            if !first { SettingsDivider() }
            let spec = ComponentSpecs.settingsSection
            let labelBox = spec[part: "label"] ?? spec.root
            let helpBox = spec[part: "help"] ?? spec.root
            let text = VStack(alignment: .leading, spacing: labelBox.space(to: helpBox)) {
                Text(label).specText(labelBox)
                if let description {
                    Text(description).specText(helpBox).fixedSize(horizontal: false, vertical: true)
                }
            }
            Group {
                if stacked {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) { text; control }
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: Metric.spacing("lg")) { text.frame(maxWidth: .infinity, alignment: .leading); control }
                }
            }
            .padding(.vertical, Metric.spacing("sm"))
        }
    }
}

/// components/atoms/Switch.jsx.
struct SettingsSwitch: View {
    @Binding var isOn: Bool
    var label: String
    var disabled = false

    var body: some View {
        Toggle(label, isOn: $isOn).toggleStyle(.fgSwitch).disabled(disabled)
    }
}

/// SettingsControls.module.css `.input` / `.select`, at phone width: 44pt tall in 16pt text, so iOS doesn't zoom.
/// `.compact` is the 32pt field other screens' selects borrowed before they had their own.
enum SettingsFieldSize { case settings, compact }

extension View {
    func settingsField(_ size: SettingsFieldSize = .settings) -> some View {
        font(size == .settings ? Metric.font(size: WebCSS.SettingsControls.input.fontSize) : Metric.font("sm"))
            .foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: size == .settings ? WebCSS.SettingsControls.input.minHeight : SettingsSelect.compactHeight)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(ThemeColor("color-border-input"), lineWidth: 1))
    }
}

/// A web <select>: the value, a chevron, the options in a menu. Named as the row labels it (`label`), its
/// value read after, as a select is; without a label, read by its value.
struct SettingsSelect: View {
    static let disabledOpacity = 0.6 // web: client/src/components/settings/SettingsControls.module.css .input:disabled
    static let compactHeight: CGFloat = 32 // web: client/src/components/settings/SettingsControls.module.css .input
    var label: String?
    let options: [(value: String, label: String)]
    @Binding var value: String
    var disabled = false
    var size: SettingsFieldSize = .settings
    /// Sized to its widest option, as Chrome sizes a select with `width: auto`, rather than to the value shown.
    var widestOption = false
    /// What Chrome's arrow takes beyond the app's chevron and its gap, in a select sized to its options (measured).
    static let chromeArrowExtra: CGFloat = 8.7 // web: client/src/components/settings/SettingsControls.module.css .select

    var body: some View {
        let current = options.first { $0.value == value }?.label ?? value
        Menu {
            ForEach(options, id: \.value) { option in Button(option.label) { value = option.value } }
        } label: {
            HStack {
                ZStack(alignment: .leading) {
                    if widestOption { ForEach(options, id: \.value) { Text($0.label).lineLimit(1).hidden() } }
                    Text(current).lineLimit(1)
                }
                .padding(.trailing, widestOption ? Self.chromeArrowExtra : 0)
                Spacer()
                FGIcon(WebIcons.chevron).foregroundStyle(Palette.textSecondary)
            }
            .settingsField(size)
            .contentShape(Rectangle())
        }
        .disabled(disabled)
        .opacity(disabled ? Self.disabledOpacity : 1)
        .accessibilityLabel(label ?? current)
        .accessibilityValue(label == nil ? "" : current)
    }
}

// MARK: General

/// GeneralSettings: Regional (time zone), Appearance (theme, schedule, animated icons) and This fractal
/// (active goal window, progress comparisons, how changes show).
struct GeneralSettingsPage: View {
    @Bindable var model: SettingsModel
    @Environment(\.colorScheme) private var scheme
    @State private var window = ""
    @State private var failure: String?

    static let statusLead: [ThemePreference.Mode: String] = [
        .system: "Follows this device’s setting.", .light: "Always light.", .dark: "Always dark.",
        .schedule: "Dark between these times, by this device’s clock.",
    ]

    private var themeDescription: String {
        let theme = model.theme
        if theme.mode == .schedule && theme.darkFrom == theme.lightFrom {
            return "Choose two different times to switch automatically. Until then the app stays dark."
        }
        return "\(Self.statusLead[theme.mode] ?? "") Showing the \(scheme == .dark ? "dark" : "light") theme now."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xl")) {
            let device = TimeZone.current.identifier
            let matchesDevice = model.timeZonePreference == "local"
            SettingsSection(title: "Regional") {
                SettingsRow(label: "Use this device’s timezone", description: "Dates and times follow \(device).", first: true) {
                    SettingsSwitch(isOn: Binding(get: { matchesDevice }, set: { model.timeZonePreference = $0 ? "local" : device }),
                                   label: "Use this device’s timezone")
                }
                SettingsRow(label: "Timezone", stacked: true) {
                    SettingsSelect(label: "Timezone", options: TimeZone.knownTimeZoneIdentifiers.map { ($0, $0) },
                                   value: Binding(get: { matchesDevice ? device : model.timeZonePreference }, set: { model.timeZonePreference = $0 }),
                                   disabled: matchesDevice)
                }
            }
            SettingsSection(title: "Appearance") {
                SettingsRow(label: "Theme", description: themeDescription, stacked: true, first: true) {
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        ToggleTabs(items: [("system", "System"), ("light", "Light"), ("dark", "Dark"), ("schedule", "Scheduled")],
                                   value: Binding(get: { model.theme.mode.rawValue },
                                                  set: { raw in
                                                      var next = model.theme
                                                      next.mode = ThemePreference.Mode(rawValue: raw) ?? .system
                                                      model.theme = next
                                                  }), size: .compact, radio: true)
                        if model.theme.mode == .schedule {
                            // `.schedule`: the two wrap onto lines of their own when they don't fit side by side.
                            FlowLayout(spacing: Metric.spacing("md"), lineSpacing: Metric.spacing("md")) {
                                timeField("Dark from", \.darkFrom)
                                timeField("Light from", \.lightFrom)
                            }
                        }
                    }
                }
                SettingsRow(label: "Animated goal icons", description: "Static icons are used when this is off.") {
                    SettingsSwitch(isOn: $model.animatedIcons, label: "Animated goal icons")
                }
                SettingsRow(label: "Haptic feedback", description: "Subtle tactile feedback for adding items, completions, timers, and sidebars.") {
                    SettingsSwitch(isOn: Binding(get: { model.hapticsEnabled },
                                                 set: { on in
                                                     model.hapticsEnabled = on
                                                     if on { Haptics.add() }
                                                 }),
                                   label: "Haptic feedback")
                }
            }
            if model.rootId != nil {
                SettingsSection(title: "This fractal") {
                    SettingsRow(label: "Active goal window",
                                description: "A goal counts as active when work towards it was completed within this many days.", first: true) {
                        HStack(spacing: Metric.spacing("sm")) {
                            TextField("", text: $window).multilineTextAlignment(.trailing)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                                .onSubmit(saveWindow)
                                .settingsField().frame(width: 72)
                                // Named on the whole box, as the web's input is.
                                .accessibilityLabel("Active goal window")
                            Text("days").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    SettingsRow(label: "Progress comparisons", description: "Compare each activity with its previous instance.") {
                        SettingsSwitch(isOn: Binding(get: { model.progressSettings?["enabled"]?.bool != false },
                                                     set: { on in run { try await model.saveProgress(["enabled": .bool(on)]) } }),
                                       label: "Progress comparisons")
                    }
                    SettingsRow(label: "Show changes as", description: "How the difference from the previous instance is written.") {
                        SettingsSelect(label: "Show changes as", options: [("percent", "Percent (▲12%)"), ("absolute", "Absolute (+5)")],
                                       value: Binding(get: { model.progressSettings?["delta_display_mode"]?.string ?? "percent" },
                                                      set: { mode in run { try await model.saveProgress(["delta_display_mode": .string(mode)]) } }),
                                       disabled: model.progressSettings?["enabled"]?.bool == false)
                    }
                }
            }
            // PrivacySettings: the Privacy Policy's right to object to product analytics. An iPhone sends no browser
            // privacy signal, so the web's other description never applies here.
            SettingsSection(title: "Privacy") {
                SettingsRow(label: "Share usage analytics",
                            description: "Which pages you open and whether syncing works, never what you write. See the Privacy Policy, section 2.3.",
                            first: true) {
                    SettingsSwitch(isOn: Binding(get: { model.usageAnalytics },
                                                 set: { on in run { try await model.setUsageAnalytics(on) } }),
                                   label: "Share usage analytics", disabled: model.user == nil)
                }
            }
            if let failure { Text(failure).font(Metric.font("sm")).foregroundStyle(Palette.danger) }
        }
        .task {
            await model.loadGeneral()
            window = String(model.activeGoalWindowDays)
        }
    }

    private func saveWindow() {
        let days = SettingsModel.normalizeWindowDays(window)
        window = String(days)
        guard days != model.activeGoalWindowDays else { return }
        run { try await model.saveProgress(["active_goal_window_days": .number(Double(days))]) }
    }

    private func timeField(_ title: String, _ key: WritableKeyPath<ThemePreference, String>) -> some View {
        SettingsTimeField(title: title, value: Binding(
            get: { model.theme[keyPath: key] },
            set: { value in var next = model.theme; next[keyPath: key] = value; model.theme = next }))
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { failure = nil; try await action() } catch { failure = OnlineAction.message(error) } }
    }
}

/// AppearanceSettings `.time`: the name, then the time in a settings field. Tapping it opens the system's time
/// wheel under it, as Safari does for the web's time input, the way FGDateField opens its calendar.
struct SettingsTimeField: View {
    let title: String
    /// "HH:mm", as the web's input keeps it.
    @Binding var value: String
    @State private var open = false

    /// `width: auto`: Chrome draws a time input this wide at the phone's 16px.
    private static let chromeWidth: CGFloat = 141 // web: client/src/components/settings/AppearanceSettings.module.css .time input

    private static let stored: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    var body: some View {
        let time = Self.stored.date(from: value) ?? Date()
        let shown = time.formatted(date: .omitted, time: .shortened)
        HStack(spacing: Metric.spacing("sm")) {
            Text(title).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
            Button { open.toggle() } label: {
                Text(shown).settingsField().frame(minWidth: Self.chromeWidth, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel(title)
            .accessibilityValue(shown)
            .fgDropdown(isPresented: $open, hug: true, align: .left, margin: FGDateField.margin) {
                DatePicker(title, selection: Binding(get: { time }, set: { value = Self.stored.string(from: $0) }),
                           displayedComponents: .hourAndMinute)
                    #if os(iOS)
                    .datePickerStyle(.wheel)
                    #endif
                    .labelsHidden()
                    .padding(Metric.spacing("sm"))
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border))
            }
        }
    }
}

// MARK: Account

/// The web's Input atom inside a settings form: label above, field below.
struct SettingsInput: View {
    let label: String
    @Binding var text: String
    var secure = false

    var body: some View {
        FormField(label: label, text: $text, secure: secure, content: secure ? .password : .plain)
    }
}

/// AccountSettings: plan, usage, password, email, signed-in devices, export and deletion.
struct AccountSettingsPage: View {
    let model: SettingsModel
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var current = ""
    @State private var newPassword = ""
    @State private var email = ""
    @State private var emailPassword = ""
    @State private var exportPassword = ""
    @State private var exported: ExportedData?
    @State private var deletePassword = ""
    @State private var confirmation = ""
    @State private var message: String?

    struct ExportedData: Identifiable {
        let id = UUID()
        let url: URL
    }

    static let platforms = ["ios": "iPhone", "macos": "Mac"]

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xl")) {
            let tier = model.usage?["tier"]?.string ?? model.user?["membership_tier"]?.string ?? "free"
            let status = model.usage?["subscription_status"]?.string ?? model.user?["subscription_status"]?.string ?? "none"
            SettingsSection(title: "Plan") {
                SettingsRow(label: "\(tier.prefix(1).uppercased())\(tier.dropFirst()) plan",
                            description: "Subscription: \(status.replacingOccurrences(of: "_", with: " "))", first: true) { EmptyView() }
            }
            SettingsSection(title: "Usage", description: "What counts toward your plan’s limits.") {
                if model.usage == nil {
                    FGLoadingState(label: "Loading usage…", variant: .inline)
                } else {
                    usageScope
                    VStack(spacing: 0) {
                        ForEach(model.quotaRows, id: \.resource) { row in usage(row) }
                    }
                }
            }
            SettingsSection(title: "Password") {
                form {
                    SettingsInput(label: "Current password", text: $current, secure: true)
                    SettingsInput(label: "New password", text: $newPassword, secure: true)
                    submit("Update password", disabled: current.isEmpty || newPassword.count < 8, primary: true) {
                        let values = (current, newPassword)
                        run { try await model.changePassword(current: values.0, new: values.1) }
                    }
                }
            }
            SettingsSection(title: "Email") {
                form {
                    FormField(label: "New email address", text: $email, content: .email)
                    SettingsInput(label: "Current password", text: $emailPassword, secure: true)
                    submit("Update email", disabled: email.isEmpty || emailPassword.isEmpty, primary: true) {
                        let values = (email, emailPassword)
                        run { try await model.changeEmail(values.0, password: values.1); message = "Email updated successfully" }
                    }
                }
            }
            SettingsSection(title: "Signed-in devices") {
                ForEach(Array(model.devices.enumerated()), id: \.offset) { index, device in
                    let name = device["name"]?.string ?? "Device"
                    let platform = device["platform"]?.string ?? ""
                    SettingsRow(label: name, description: "\(Self.platforms[platform] ?? platform) app · last used \(Self.lastUsed(device["last_seen_at"]?.string))",
                                first: index == 0) {
                        if let id = device["id"]?.string {
                            small("Sign out") { run { try await model.revoke(device: id) } }.accessibilityLabel("Sign out of \(name)")
                        }
                    }
                }
                SettingsRow(label: "Sign out everywhere", description: "Ends every session, including this one.", first: model.devices.isEmpty) {
                    small("Sign out of all devices") { run { try await model.signOutEverywhere() } }
                }
            }
            SettingsSection(title: "Your data",
                            description: "Download a portable copy of your goals and their completion conditions, sessions, activities, programs and notes.") {
                form {
                    SettingsInput(label: "Current password", text: $exportPassword, secure: true)
                    submit("Download my data", disabled: exportPassword.isEmpty) {
                        let password = exportPassword
                        run {
                            let data = try await model.export(password: password)
                            let url = FileManager.default.temporaryDirectory
                                .appending(path: "fractal-goals-export-\(ISO8601DateFormatter().string(from: Date()).prefix(10)).json")
                            try data.write(to: url)
                            exported = ExportedData(url: url)
                        }
                    }
                }
            }
            SettingsSection(title: "Delete account",
                            description: "Your account stays available for a 30-day grace period, then it and everything in it are permanently deleted. You can cancel here during the grace period. Download your data first.",
                            danger: true) {
                if model.user?["erasure_requested_at"]?.string != nil {
                    submit("Cancel scheduled deletion", disabled: false, primary: true) {
                        run { try await model.cancelDeletion(); message = "Deletion cancelled" }
                    }
                    .padding(.top, Metric.spacing("sm"))
                } else {
                    form {
                        SettingsInput(label: "Current password", text: $deletePassword, secure: true)
                        SettingsInput(label: "Type DELETE to confirm", text: $confirmation)
                        Button("Delete account") {
                            let password = deletePassword
                            run { message = try await model.scheduleDeletion(password: password) }
                        }
                        .buttonStyle(SmallButtonStyle(variant: .danger))
                        .disabled(confirmation != "DELETE" || deletePassword.isEmpty)
                    }
                }
            }
            if let message { Text(message).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary) }
        }
        .task { await model.loadAccount() }
        .sheet(item: $exported) { file in ShareLink(item: file.url) { Label("Save or share the export", systemImage: "square.and.arrow.up") }.padding() }
    }

    /// AccountSettings `.scope`: "Count from" and what it counts, then a checkbox per fractal (All fractals
    /// first), each with its root goal's level icon, and "Current" on the open one.
    private var usageScope: some View {
        let selected = model.usageRootIds
        return VStack(alignment: .leading, spacing: Web.scopeTitleGap) {
            (Text("Count from ").font(Metric.font("sm", weight: .medium)).foregroundStyle(Palette.textPrimary)
                + Text(selected.isEmpty ? "All fractals" : "\(selected.count) selected").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary))
                .webLines("sm")
            VStack(spacing: 0) {
                scopeOption(name: "All fractals", on: selected.isEmpty, current: false, icon: nil) {
                    model.usageRootIds = []
                }
                ForEach(model.fractals) { fractal in
                    Rectangle().fill(Palette.border).frame(height: 1)
                    scopeOption(name: fractal.name, on: selected.contains(fractal.id), current: fractal.id == model.rootId, icon: fractal) {
                        if selected.contains(fractal.id) { model.usageRootIds.remove(fractal.id) } else { model.usageRootIds.insert(fractal.id) }
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
        }
        .padding(.vertical, Metric.spacing("sm"))
    }

    private func scopeOption(name: String, on: Bool, current: Bool, icon: SelectionModel.Fractal?, toggle: @escaping () -> Void) -> some View {
        let dark = scheme == .dark
        let levels = app.goalLevels(rootId: icon?.id)
        return Toggle(isOn: Binding(get: { on }, set: { _ in toggle(); Task { await model.reloadUsage() } })) {
            HStack(spacing: Web.scopeGap) {
                Group {
                    if let fractal = icon {
                        GoalIcon(shape: levels.icon(for: fractal.goal), color: Color(hex: levels.color(for: fractal.goal, dark: dark)),
                                 secondaryColor: Color(hex: levels.secondaryColor(for: fractal.goal, dark: dark)),
                                 isSmart: fractal.isSmart, size: Web.scopeIcon)
                    }
                }
                .frame(width: Web.scopeIcon)
                Text(name).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if current { Text("Current").font(Metric.font("xs")).foregroundStyle(Palette.textMuted) }
            }
        }
        .toggleStyle(FGCheckboxStyle())
        .padding(.horizontal, Metric.spacing("md"))
        .frame(minHeight: Web.scopeRow)
        // The whole row is the checkbox's label, as the web's <label> is: one control the row's size.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// AccountSettings.module.css's sizes.
    private enum Web {
        static let scopeTitleGap: CGFloat = 6 // web: client/src/components/settings/AccountSettings.module.css .scopeTitle
        static let scopeGap: CGFloat = 10 // web: client/src/components/settings/AccountSettings.module.css .scopeOption
        static let scopeRow: CGFloat = 40 // web: client/src/components/settings/AccountSettings.module.css .scopeOption
        static let scopeIcon: CGFloat = 18 // web: client/src/components/settings/AccountSettings.jsx FractalRootIcon size
        static let meter: CGFloat = 4 // web: client/src/components/settings/AccountSettings.module.css .meter
        static let formWidth: CGFloat = 360 // web: client/src/components/settings/AccountSettings.module.css .form
    }

    static func lastUsed(_ value: String?) -> String {
        guard let value, let date = ISO8601DateFormatter().date(from: value) else { return "" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    /// `.usageItem`: the resource and what's used (of its limit), a meter under a limited one, red from 90%.
    private func usage(_ row: SettingsModel.QuotaRow) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) {
                Text(row.label.prefix(1).uppercased() + row.label.dropFirst()).foregroundStyle(Palette.textPrimary)
                Spacer(minLength: 0)
                (Text(row.used.formatted()).fontWeight(.medium).foregroundStyle(Palette.textPrimary)
                    + Text(row.limit.map { " of \($0.formatted())" } ?? " · no limit").foregroundStyle(Palette.textSecondary))
                    .monospacedDigit()
            }
            .font(Metric.font("sm"))
            .webLines("sm")
            if row.limit != nil {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ThemeColor("color-toggle-track"))
                        Capsule().fill(row.percent >= 90 ? Palette.danger : Palette.brand)
                            .frame(width: proxy.size.width * CGFloat(min(row.percent, 100)) / 100)
                    }
                }
                .frame(height: Web.meter)
                .accessibilityElement()
                .accessibilityLabel("\(row.label) used")
                .accessibilityValue("\(row.used) of \(row.limit ?? 0)")
            }
        }
        .padding(.vertical, Metric.spacing("sm"))
        .overlay(alignment: .bottom) { Rectangle().fill(ColorMix("color-border", 55, "transparent")).frame(height: 1) }
    }

    /// `.form`: no wider than 360pt, the submit at its own width; fields the form's 4pt gap and the Input
    /// atom's own 8pt margin apart.
    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs") + Metric.spacing("sm")) { content() }
            .frame(maxWidth: Web.formWidth, alignment: .leading)
            .padding(.top, Metric.spacing("sm"))
    }

    private func submit(_ title: String, disabled: Bool, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(SmallButtonStyle(variant: primary ? .primary : .secondary)).disabled(disabled)
    }

    private func small(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(SmallButtonStyle(variant: .secondary))
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { message = nil; try await action() } catch { message = OnlineAction.message(error) } }
    }
}

/// The small Button atom: FGButtonStyle at size sm.
struct SmallButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, danger }
    var variant: Variant = .secondary

    func makeBody(configuration: Configuration) -> some View {
        let fg: FGButtonStyle.Variant = switch variant {
        case .primary: .primary
        case .secondary: .secondary
        case .danger: .danger
        }
        FGButtonStyle(variant: fg, size: .sm).makeBody(configuration: configuration)
    }
}

// MARK: Cloud storage

/// StorageConnectionsPanel: each provider's state, connect through the system sign-in window,
/// disconnect, where new uploads go, and the limits.
/// StorageConnectionsPanel: a card per provider (its status, account, where uploads go, connect, reconnect and a
/// confirmed disconnect), where new uploads go when several are connected, and the limits.
struct StorageSettingsPage: View {
    let model: SettingsModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.openURL) private var openURL
    /// What the last action said (`status` on the web: a connect's result, a disconnect, a new destination).
    @State private var status: (ok: Bool, message: String)?
    @State private var busy = false

    /// storageConnectionCopy's STORAGE_PROVIDERS.
    static let copy: [String: (scope: String, uploadFolder: String)] = [
        "google_drive": ("Fractal Goals can open only files you pick or upload through Fractal Goals.", "My Drive › Fractal Goals"),
        "dropbox": ("Fractal Goals can open only the Apps/Fractal Goals folder.", "Apps › Fractal Goals"),
    ]

    /// storageConnectionCopy's RESULTS: what a connection's result says.
    static func result(_ provider: String, _ result: String) -> (ok: Bool, message: String) {
        let label = Media.label(provider)
        let message = switch result {
        case "connected": "\(label) connected."
        case "cancelled": "\(label) connection cancelled. Nothing was changed."
        case "expired": "That connection request expired. Connect again."
        case "wrong_browser": "Finish connecting in the browser where you started. Connect again from here."
        case "account_mismatch": "Reconnect the same \(label) account you used before, so existing attachments keep working."
        case "permissions": "\(label) didn’t grant the access Fractal Goals needs. Connect again and allow access."
        case "unavailable": "\(label) is unavailable right now. Try again in a few minutes."
        default: "\(label) couldn’t be connected. Try again."
        }
        return (result == "connected", message)
    }

    var body: some View {
        let providers = model.storage?["providers"]?.array ?? []
        let connected = providers.filter { $0["connected"]?.bool == true }
        VStack(alignment: .leading, spacing: Metric.spacing("xl")) {
            SettingsSection(title: "Cloud storage",
                            description: "Attach pictures, video and audio to notes from your own cloud storage. Originals stay in your account; Fractal Goals keeps only a reference to each file.") {
                if let status {
                    Text(status.message).font(Metric.font("sm"))
                        .foregroundStyle(status.ok ? ThemeColor("color-brand-success") : Palette.danger)
                }
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    if let failure = model.storageFailure {
                        // The button follows the sentence inline, a space after it.
                        HStack(spacing: 0) {
                            Text("Storage accounts couldn’t load. ").font(Metric.font("sm")).foregroundStyle(Palette.danger)
                            Button("Retry") { Task { await model.loadStorage() } }.buttonStyle(.fg(.secondary, size: .sm))
                        }
                        .accessibilityHint(failure)
                    } else if model.storage == nil {
                        FGLoadingState(label: "Loading storage accounts…", variant: .inline)
                    } else {
                        ForEach(Array(providers.enumerated()), id: \.offset) { _, provider in
                            StorageProviderCard(provider: provider, busy: busy, connect: connect, disconnect: disconnect)
                        }
                        if !providers.isEmpty && providers.allSatisfy({ $0["status"]?.string == "unavailable" }) {
                            Text("You can still paste shared links to pictures and video into any note.").storageMuted()
                        }
                    }
                }
                .padding(.top, Metric.spacing("sm"))
            }
            if connected.count > 1 { destinations(connected) }
            SettingsSection(title: "Limits") {
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    ForEach(limitLines(model.storage?["limits"]), id: \.self) { line in
                        HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) { Text("•"); Text(line).fixedSize(horizontal: false, vertical: true) }
                            .panelLines("sm")
                    }
                }
                .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                .padding(.vertical, Metric.spacing("sm"))
                // The sentence, then the link inline after it, wrapping as the web's text does: word by word, each
                // carrying its space. Read as one sentence, then the link.
                let words = "Disconnecting or deleting a note never deletes files from your storage.".split(separator: " ")
                FlowLayout(alignment: .firstTextBaseline) {
                    ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                        Text("\(word) ").storageMuted()
                            .accessibilityLabel(words.joined(separator: " "))
                            .accessibilityHidden(index > 0)
                    }
                    Button { openURL(model.privacyURL) } label: {
                        Text("Privacy Policy").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .task { await model.loadStorage() }
    }

    /// "Save new uploads to": a radio card per connected account, the chosen one edged in the brand colour.
    private func destinations(_ connected: [JSONValue]) -> some View {
        let destination = Media.destination(model.storage)
        return SettingsSection(title: "Save new uploads to", description: "Files you paste, drop or upload from this device go to this account.") {
            VStack(spacing: Metric.spacing("sm")) {
                ForEach(Array(connected.enumerated()), id: \.offset) { _, provider in
                    let id = provider["provider"]?.string ?? ""
                    let chosen = destination == id
                    // A radio in its label, as the web's `.destination` is: the whole card chooses it.
                    Toggle(isOn: Binding(get: { chosen }, set: { if $0 { choose(id) } })) {
                        HStack(spacing: Metric.spacing("md")) {
                            FGStorageProviderIcon(provider: id, size: StorageProviderCard.destinationIcon)
                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                Text(Media.label(id)).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                Text(provider["account_label"]?.string ?? "").storageMuted()
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .toggleStyle(FGRadioStyle())
                    .disabled(busy)
                    .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("md"))
                    .frame(minHeight: StorageProviderCard.touchTarget)
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                        .strokeBorder(chosen ? Palette.brand : ThemeColor("color-border-card"), lineWidth: 1))
                }
            }
            .padding(.top, Metric.spacing("sm"))
        }
    }

    private func limitLines(_ limits: JSONValue?) -> [String] {
        var lines: [String] = []
        if let bytes = limits?["max_file_bytes"]?.number, bytes > 0 { lines.append("Up to \(Self.formatBytes(bytes)) per file") }
        if let count = limits?["max_attachments"]?.number, count > 0 { lines.append("Up to \(Int(count)) attachments per note") }
        lines.append("JPEG, PNG, WebP and GIF pictures; MP4 and WebM video; MP3, M4A, WAV, FLAC and OGG audio")
        lines.append("Attachments need an internet connection; note text still works offline")
        return lines
    }

    /// The web's formatBytes: whole MB, or GB to one place from 1024 MB.
    static func formatBytes(_ bytes: Double) -> String {
        let mib = bytes / (1024 * 1024)
        return mib >= 1024 ? String(format: "%.1f GB", mib / 1024) : "\(Int(mib.rounded())) MB"
    }

    /// openConsent: the provider's consent in the system sign-in window, back on "fractalgoals://".
    private func connect(_ provider: String) {
        run {
            guard let url = try await model.consentURL(provider) else { return }
            let ended = try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "fractalgoals")
            status = Self.result(provider, try await model.finishConnecting(provider, callback: ended))
        }
    }

    private func disconnect(_ provider: String) {
        run {
            try await model.disconnect(provider)
            status = (true, "\(Media.label(provider)) disconnected.")
        }
    }

    private func choose(_ provider: String) {
        run {
            try await model.setDestination(provider)
            status = (true, "New uploads will be saved to \(Media.label(provider)).")
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            busy = true
            defer { busy = false }
            do { status = nil; try await action() } catch { status = (false, OnlineAction.message(error)) }
        }
    }
}

/// StorageConnectionsPanel's ProviderCard: the provider's mark, name and status badge, the account, then what
/// its status calls for.
struct StorageProviderCard: View {
    let provider: JSONValue
    let busy: Bool
    let connect: (String) -> Void
    let disconnect: (String) -> Void
    @State private var confirming = false

    static let icon: CGFloat = 28 // web: client/src/components/settings/StorageConnectionsPanel.jsx ProviderCard StorageProviderIcon size
    static let destinationIcon: CGFloat = 20 // web: client/src/components/settings/StorageConnectionsPanel.jsx destinations StorageProviderIcon size
    static let touchTarget: CGFloat = 44 // web: client/src/components/settings/StorageConnectionsPanel.module.css .destination
    static let detailsRowGap: CGFloat = 6 // web: client/src/components/settings/StorageConnectionsPanel.module.css .details
    static let panelLineHeight: CGFloat = 1.5 // web: client/src/components/settings/StorageConnectionsPanel.module.css .panel

    /// STATUS_BADGES.
    static let badges: [String: (String, FGBadge.Variant)] = [
        "active": ("Connected", .success), "reconnect_required": ("Needs reconnecting", .warning),
        "disconnected": ("Disconnected", .neutral), "not_connected": ("Not connected", .neutral), "unavailable": ("Unavailable", .neutral),
    ]

    var body: some View {
        let id = provider["provider"]?.string ?? ""
        let label = Media.label(id)
        let status = provider["status"]?.string ?? ""
        let count = Int(provider["attachment_count"]?.number ?? 0)
        let account = provider["account_label"]?.string
        let (badge, variant) = Self.badges[status] ?? (status, .neutral)
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack(spacing: Metric.spacing("sm")) {
                FGStorageProviderIcon(provider: id, size: Self.icon)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Metric.spacing("sm")) {
                        Text(label).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        FGBadge(badge, variant: variant, size: .sm)
                    }
                    if let account, ["active", "reconnect_required"].contains(status) {
                        Text(account).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).lineLimit(1).truncationMode(.tail)
                    }
                }
            }
            if status == "unavailable" {
                Text("\(label) isn’t available on this deployment yet.").storageMuted()
            }
            if status == "active" {
                Grid(alignment: .leading, horizontalSpacing: Metric.spacing("md"), verticalSpacing: Self.detailsRowGap) {
                    detail("Uploads to", StorageSettingsPage.copy[id]?.uploadFolder ?? "")
                    if let since = provider["connected_at"]?.string.flatMap(SessionCardContent.parseDate) {
                        detail("Since", since.formatted(.dateTime.month(.abbreviated).day().year()))
                    }
                    detail("Used by", Self.attachments(count))
                }
                .font(Metric.font("xs"))
                .panelLines("xs")
                if confirming {
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        Text("\(count > 0 ? "\(Self.attachments(count)) will stop displaying until you reconnect. " : "")Your files stay in \(label), and Fractal Goals’ access is revoked.")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textPrimary).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Metric.spacing("sm")) {
                            Button("Cancel") { confirming = false }.buttonStyle(.fg(.secondary, size: .sm)).disabled(busy)
                            Button("Disconnect") { disconnect(id) }.buttonStyle(.fg(.danger, size: .sm)).disabled(busy)
                        }
                    }
                    .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("md"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(ThemeColor("color-bg-elevated"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Confirm disconnecting \(label)")
                } else {
                    actions { Button("Disconnect \(label)") { confirming = true }.buttonStyle(.fg(.secondary, size: .sm)).disabled(busy) }
                }
            }
            if status == "reconnect_required" {
                Text("Access to \(account ?? label) expired or was removed in \(label).\(count > 0 ? " \(Self.attachments(count)) can’t display until you reconnect." : "")")
                    .font(Metric.font("xs")).foregroundStyle(ThemeColor("color-warning")).fixedSize(horizontal: false, vertical: true)
            }
            if status == "disconnected" && count > 0 {
                Text("\(Self.attachments(count)) from \(account ?? label) can’t display until you reconnect that account.").storageMuted()
            }
            if ["not_connected", "disconnected", "reconnect_required"].contains(status) {
                Text(StorageSettingsPage.copy[id]?.scope ?? "").storageMuted()
                actions {
                    Button(status == "not_connected" ? "Connect \(label)" : "Reconnect \(label)") { connect(id) }
                        .buttonStyle(.fg(.primary, size: .sm)).disabled(busy)
                }
            }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeColor("color-bg-card-alt"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(status == "reconnect_required" ? ThemeColor("color-warning") : ThemeColor("color-border-card"), lineWidth: 1))
    }

    static func attachments(_ count: Int) -> String { "\(count) attachment\(count == 1 ? "" : "s")" }

    /// `.details`: the term in secondary text, the value beside it on one line.
    private func detail(_ term: String, _ value: String) -> some View {
        GridRow {
            Text(term).foregroundStyle(Palette.textSecondary)
            Text(value).foregroundStyle(Palette.textPrimary).lineLimit(1).truncationMode(.tail)
        }
    }

    /// `.card > .actions`: on the card's bottom edge, over a rule.
    private func actions<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: Metric.spacing("sm")) { content() }
            .padding(.top, Metric.spacing("md"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Rectangle().fill(ThemeColor("color-border-card")).frame(height: 1) }
    }
}

private extension Text {
    /// StorageConnectionsPanel `.muted`.
    @MainActor func storageMuted() -> some View {
        font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            .panelLines("xs")
    }
}

private extension View {
    /// StorageConnectionsPanel `.panel`: every line in it 1.5 of its type size.
    @MainActor func panelLines(_ size: String) -> some View {
        let points = Metric.fontSize(size)
        return lineHeight(points, points * StorageProviderCard.panelLineHeight)
    }
}

// MARK: Goal Characteristics

/// GoalCharacteristicsSettings in its section: a collapsible panel per level (its appearance, rules,
/// deadlines, children and reviews, saved per level), then completed goals' colours.
struct GoalCharacteristicsPage: View {
    let model: SettingsModel
    @State private var message: (ok: Bool, text: String)?

    var body: some View {
        SettingsSection(title: model.rootId == nil ? "Default goal characteristics" : "Goal characteristics for this fractal",
                        description: "Shape, colours and rules for each level. Changes here are saved for your account only.") {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                if let message {
                    Text(message.text).font(Metric.font("sm")).foregroundStyle(message.ok ? ThemeColor("color-brand-success") : Palette.danger)
                }
                let levels = model.goalLevels()
                if levels.isEmpty {
                    FGLoadingState(label: "Loading goal levels…")
                } else {
                    ForEach(levels, id: \.self) { level in
                        GoalLevelPanel(model: model, level: level, report: { message = $0 })
                    }
                    CompletedGoalsPanel(model: model, report: { message = $0 })
                }
            }
            .padding(.top, Metric.spacing("md"))
        }
    }

    /// ICON_SHAPES, then the illusion shapes (goalCharacteristics.js, illusionShapes.js).
    static let shapes: [(value: String, label: String)] = [
        ("circle", "Circle"), ("square", "Square"), ("triangle", "Triangle"), ("star", "Star"), ("hexagon", "Hexagon"),
        ("diamond", "Diamond"), ("twelve-point-star", "Twelve Point Star"), ("impossible-ring", "Impossible Ring"),
        ("cube-star", "Cube Star"), ("penrose-tribar", "Penrose Tribar"), ("impossible-cube", "Impossible Cube"),
    ]
    /// DEADLINE_UNITS.
    static let deadlineUnits: [(value: String, label: String)] = [
        ("minutes", "Minutes"), ("hours", "Hours"), ("days", "Days"), ("weeks", "Weeks"), ("months", "Months"),
        ("years", "Years"), ("decades", "Decades"),
    ]
    /// REVIEW_CADENCE_UNITS (goalReview.js).
    static let reviewUnits = ["days", "weeks", "months", "years"].map { ($0, $0) }
    static let sorts: [(value: String, label: String)] = [
        ("", "Manual"), ("deadline", "Deadline"), ("created_at", "Date created"), ("completion_rate", "Completion rate"),
    ]
}

/// GoalCharacteristicsSettings.module.css's sizes.
enum GoalCharacteristicsWeb {
    static let levelIcon: CGFloat = 22 // web: client/src/components/GoalCharacteristicsSettings.jsx LevelIcon size
    static let summaryHeight: CGFloat = 44 // web: client/src/components/GoalCharacteristicsSettings.module.css .levelSummary
    static let badgePadX: CGFloat = 6 // web: client/src/components/GoalCharacteristicsSettings.module.css .badge
    static let groupTracking: CGFloat = 0.06 // web: client/src/components/GoalCharacteristicsSettings.module.css .groupTitle
    static let shapeGap: CGFloat = 6 // web: client/src/components/GoalCharacteristicsSettings.module.css .shapes
    static let shape: CGFloat = 44 // web: client/src/components/GoalCharacteristicsSettings.module.css .shape
    static let shapeIcon: CGFloat = 18 // web: client/src/components/GoalCharacteristicsSettings.jsx GoalIcon size
    static let colorWidth: CGFloat = 52 // web: client/src/components/GoalCharacteristicsSettings.module.css .color input
    static let colorHeight: CGFloat = 44 // web: client/src/components/GoalCharacteristicsSettings.module.css .color input
    static let amountGap: CGFloat = 6 // web: client/src/components/GoalCharacteristicsSettings.module.css .amount
    static let wideNumber: CGFloat = 96 // web: client/src/components/GoalCharacteristicsSettings.module.css .wideNumber
    static let number: CGFloat = 72 // web: client/src/components/settings/SettingsControls.module.css .number
    static let unsavedTint: Double = 14 // web: client/src/components/GoalCharacteristicsSettings.module.css .unsaved
}

/// LevelPanel: a `<details>` whose summary shows the level's icon and name, "Customized" when the account changed
/// it and "Unsaved changes" while edits wait; open, its settings, then Restore default and Save changes.
struct GoalCharacteristicsPanel<Icon: View, Content: View>: View {
    let title: String
    let customized: Bool
    let dirty: Bool
    let save: () -> Void
    let reset: () -> Void
    @ViewBuilder let icon: Icon
    @ViewBuilder let content: Content
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { open.toggle() } label: {
                HStack(spacing: Metric.spacing("sm")) {
                    icon
                    Text(title).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    if customized { badge("Customized", unsaved: false) }
                    if dirty { badge("Unsaved changes", unsaved: true) }
                    Spacer(minLength: 0)
                    FGIcon(WebIcons.chevron, rotation: .degrees(open ? 180 : 0)).foregroundStyle(Palette.textSecondary)
                }
                .padding(.horizontal, Metric.spacing("md"))
                .frame(minHeight: GoalCharacteristicsWeb.summaryHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(open ? .isSelected : [])
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    content
                    HStack(spacing: Metric.spacing("sm")) {
                        Spacer(minLength: 0)
                        if customized { Button("Restore default", action: reset).buttonStyle(.fg(.secondary, size: .sm)) }
                        Button("Save changes", action: save).buttonStyle(.fg(.primary, size: .sm)).disabled(!dirty)
                    }
                    .padding(.top, Metric.spacing("md"))
                }
                .padding(.top, Metric.spacing("xs")).padding(.horizontal, Metric.spacing("md")).padding(.bottom, Metric.spacing("md"))
                .overlay(alignment: .top) { Rectangle().fill(ThemeColor("color-border-card")).frame(height: 1) }
            }
        }
        .background(ThemeColor("color-bg-card-alt"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }

    /// `.badge` and `.unsaved`.
    private func badge(_ text: String, unsaved: Bool) -> some View {
        Text(text).font(Metric.font("2xs", weight: unsaved ? .semibold : .regular)).lineLimit(1)
            .foregroundStyle(unsaved ? Palette.brand : Palette.textSecondary)
            .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, GoalCharacteristicsWeb.badgePadX)
            .background(unsaved ? AnyShapeStyle(ColorMix("color-brand-primary", GoalCharacteristicsWeb.unsavedTint, "transparent")) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay {
                if !unsaved { RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1) }
            }
    }
}

/// `.group`: a small upper-case heading over its rows.
private struct GoalCharacteristicsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // `<h5>`'s line box: the tight line height, shorter than DM Sans' own line.
            Text(title.uppercased()).font(Metric.font("2xs", weight: .semibold))
                .tracking(Metric.fontSize("2xs") * GoalCharacteristicsWeb.groupTracking)
                .foregroundStyle(Palette.textSecondary)
                .frame(height: Metric.fontSize("2xs") * Metric.lineHeight("tight"))
                .accessibilityAddTraits(.isHeader)
            content
        }
        .padding(.top, Metric.spacing("md"))
    }
}

/// LevelSettings: one level's settings, its edits kept until saved.
private struct GoalLevelPanel: View {
    let model: SettingsModel
    let level: JSONValue
    let report: ((ok: Bool, text: String)) -> Void
    @State private var edits: [String: JSONValue] = [:]
    @State private var confirmingReset = false
    @Environment(\.colorScheme) private var scheme

    private var id: String { level["id"]?.string ?? "" }
    private func value(_ field: String) -> JSONValue? { edits[field] ?? level[field] }
    private func set(_ field: String, _ value: JSONValue) { edits[field] = value }

    var body: some View {
        let name = value("name")?.string ?? "Level"
        let shape = value("icon")?.string ?? "circle"
        let color = value("color")?.string ?? "#4f9cf9"
        let secondary = value("secondary_color")?.string ?? color
        let usesReviews = value("uses_reviews")?.bool ?? false
        GoalCharacteristicsPanel(title: name, customized: !(level["owner_id"] ?? .null).isNull, dirty: !edits.isEmpty,
                                 save: save, reset: { confirmingReset = true }) {
            GoalIcon(shape: shape, color: Color(hex: color), secondaryColor: Color(hex: secondary), isSmart: true,
                     size: GoalCharacteristicsWeb.levelIcon)
        } content: {
            GoalCharacteristicsGroup(title: "Appearance") {
                SettingsRow(label: "Shape", stacked: true, first: true) {
                    FlowLayout(spacing: GoalCharacteristicsWeb.shapeGap, lineSpacing: GoalCharacteristicsWeb.shapeGap) {
                        // Chosen only when the level's own icon is that shape, as the web compares it (no fallback).
                        ForEach(GoalCharacteristicsPage.shapes, id: \.value) { option in
                            shapeButton(option, selected: value("icon")?.string == option.value, color: color)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("\(name) shape")
                }
                SettingsRow(label: "Colours", description: "The icon, and the fill of its SMART ring.") {
                    HStack(spacing: Metric.spacing("md")) {
                        colorField("Main", color) { set("color", .string($0)) }
                        colorField("Ring", secondary) { set("secondary_color", .string($0)) }
                    }
                }
            }
            GoalCharacteristicsGroup(title: "Rules") {
                switchRow("Track activities", "Sessions and activities can count toward these goals.", "track_activities", fallback: true, first: true)
                switchRow("Require SMART", "Goals here must meet every SMART criterion.", "requires_smart", fallback: false)
                switchRow("Require a description", nil, "description_required", fallback: false)
            }
            GoalCharacteristicsGroup(title: "Deadlines") {
                SettingsRow(label: "Allowed deadline", description: "How far ahead a deadline can be. Leave blank for no limit.",
                            stacked: true, first: true) {
                    FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: Metric.spacing("sm")) {
                        amount("deadline_min_value", "deadline_min_unit", placeholder: "Min", unitLabel: "Shortest deadline unit",
                               units: GoalCharacteristicsPage.deadlineUnits, fallbackUnit: "days", named: "Allowed deadline")
                        FGText("to", size: .sm, tone: .secondary)
                        amount("deadline_max_value", "deadline_max_unit", placeholder: "Max", unitLabel: "Longest deadline unit",
                               units: GoalCharacteristicsPage.deadlineUnits, fallbackUnit: "days")
                    }
                }
                SettingsRow(label: "Default deadline", description: "Filled in for new goals. Leave blank for none.") {
                    amount("default_deadline_offset_value", "default_deadline_offset_unit", placeholder: "—", unitLabel: "Default deadline unit",
                           units: GoalCharacteristicsPage.deadlineUnits, fallbackUnit: "days", named: "Default deadline")
                }
            }
            GoalCharacteristicsGroup(title: "Children") {
                SettingsRow(label: "Most children", description: "Leave blank for no limit.", first: true) {
                    countField("max_children", placeholder: "No limit", width: GoalCharacteristicsWeb.wideNumber, label: "Most children")
                }
                SettingsRow(label: "Sort children by") {
                    SettingsSelect(label: "Sort children by", options: GoalCharacteristicsPage.sorts,
                                   value: Binding(get: { value("sort_children_by")?.string ?? "" },
                                                  set: { set("sort_children_by", $0.isEmpty ? .null : .string($0)) }))
                }
            }
            GoalCharacteristicsGroup(title: "Reviews") {
                switchRow("Review goals at this level", "Goals here get periodic reviews (SMART's R).", "uses_reviews", fallback: false, first: true)
                SettingsRow(label: "Review every", description: "Leave blank for no review schedule by default.") {
                    amount("review_cadence_value", "review_cadence_unit", placeholder: "—", unitLabel: "Review interval unit",
                           units: GoalCharacteristicsPage.reviewUnits, fallbackUnit: "months", named: "Review every", minimum: 1,
                           disabled: !usesReviews, unitDisabled: !usesReviews || (value("review_cadence_value") ?? .null).isNull)
                }
            }
        }
        .alert("Restore this level to the system default characteristics?", isPresented: $confirmingReset) {
            Button("Cancel", role: .cancel) {}
            Button("Restore default", role: .destructive, action: reset)
        }
    }

    /// `.shape`: a radio drawn as a tile, the level's colour on the chosen one, the others muted.
    private func shapeButton(_ option: (value: String, label: String), selected: Bool, color: String) -> some View {
        let tint = selected ? Color(hex: color) : Palette.textMuted.color(dark: scheme == .dark)
        return Button { set("icon", .string(option.value)) } label: {
            GoalIcon(shape: option.value, color: tint, secondaryColor: tint, isSmart: false, size: GoalCharacteristicsWeb.shapeIcon)
                .frame(width: GoalCharacteristicsWeb.shape, height: GoalCharacteristicsWeb.shape)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                    .strokeBorder(selected ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(ThemeColor("color-border")), lineWidth: selected ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.label)
        .accessibilityAddTraits(.isToggle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// ColorPair's colour: the system's picker for the web's colour input, named as the web's label.
    private func colorField(_ label: String, _ hex: String, _ choose: @escaping (String) -> Void) -> some View {
        HStack(spacing: GoalCharacteristicsWeb.amountGap) {
            ColorPicker(label, selection: Binding(get: { Color(hex: hex) }, set: { $0.hexString.map(choose) }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: GoalCharacteristicsWeb.colorWidth, height: GoalCharacteristicsWeb.colorHeight)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1).allowsHitTesting(false))
                // One control named as the web's input: the first by its row ("Colours"), the second by its own label.
                .accessibilityElement(children: .combine)
                .accessibilityLabel(label == "Main" ? "Colours" : label)
            Text(label).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
        }
    }

    private func switchRow(_ label: String, _ description: String?, _ field: String, fallback: Bool, first: Bool = false) -> some View {
        SettingsRow(label: label, description: description, first: first) {
            SettingsSwitch(isOn: Binding(get: { value(field)?.bool ?? fallback }, set: { set(field, .bool($0)) }), label: label)
        }
    }

    /// A whole number, blank for none (parseCount). A count typed before its unit is chosen takes the unit shown.
    private func countField(_ field: String, placeholder: String, width: CGFloat, label: String, minimum: Int = 0, disabled: Bool = false,
                            unit: (field: String, fallback: String)? = nil) -> some View {
        TextField(placeholder, text: Binding(
            get: { value(field)?.number.map { String(Int($0)) } ?? "" },
            set: { text in
                set(field, Int(text).map { .number(Double(max(minimum, $0))) } ?? .null)
                if let unit, Int(text) != nil, value(unit.field)?.string == nil { set(unit.field, .string(unit.fallback)) }
            }))
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .settingsField().frame(width: width)
            .disabled(disabled).opacity(disabled ? SettingsSelect.disabledOpacity : 1)
            .accessibilityLabel(label)
    }

    /// AmountWithUnit: a count, named by its row when it's the row's control (else by its placeholder), then its unit.
    private func amount(_ field: String, _ unitField: String, placeholder: String, unitLabel: String, units: [(value: String, label: String)],
                        fallbackUnit: String, named: String? = nil, minimum: Int = 0, disabled: Bool = false, unitDisabled: Bool = false) -> some View {
        HStack(spacing: GoalCharacteristicsWeb.amountGap) {
            countField(field, placeholder: placeholder, width: GoalCharacteristicsWeb.number, label: named ?? placeholder, minimum: minimum, disabled: disabled, unit: (unitField, fallbackUnit))
            SettingsSelect(label: unitLabel, options: units,
                           value: Binding(get: { value(unitField)?.string ?? fallbackUnit }, set: { set(unitField, .string($0)) }),
                           disabled: unitDisabled, widestOption: true)
                .fixedSize()
        }
    }

    private func save() {
        let changes = edits
        Task {
            do {
                try await model.updateLevel(id, fields: changes)
                edits = [:]
                report((true, "Settings saved."))
            } catch { report((false, "Failed to save settings: \(OnlineAction.message(error))")) }
        }
    }

    private func reset() {
        Task {
            do {
                try await model.resetLevel(id)
                edits = [:]
                report((true, "Reset to defaults."))
            } catch { report((false, "Failed to reset level: \(OnlineAction.message(error))")) }
        }
    }
}

/// CompletedGoalSettings: completed goals' colours, kept on the account.
private struct CompletedGoalsPanel: View {
    let model: SettingsModel
    let report: ((ok: Bool, text: String)) -> Void
    @State private var edits: [String: JSONValue] = [:]
    @State private var confirmingReset = false

    var body: some View {
        let saved = model.completedColors
        let primary = edits["completed_primary_color"]?.string ?? saved.primary
        let secondary = edits["completed_secondary_color"]?.string ?? saved.secondary
        GoalCharacteristicsPanel(title: "Completed goals", customized: saved.customized, dirty: !edits.isEmpty,
                                 save: save, reset: { confirmingReset = true }) {
            GoalIcon(shape: "check", color: Color(hex: primary), secondaryColor: Color(hex: secondary), isSmart: true,
                     size: GoalCharacteristicsWeb.levelIcon)
        } content: {
            GoalCharacteristicsGroup(title: "Appearance") {
                SettingsRow(label: "Colours", description: "Used for every completed goal and its connections in the tree.", first: true) {
                    HStack(spacing: Metric.spacing("md")) {
                        picker("Main", primary) { edits["completed_primary_color"] = .string($0) }
                        picker("Ring", secondary) { edits["completed_secondary_color"] = .string($0) }
                    }
                }
            }
        }
        .alert("Restore completed goals to default green colors?", isPresented: $confirmingReset) {
            Button("Cancel", role: .cancel) {}
            Button("Restore default", role: .destructive, action: reset)
        }
    }

    private func picker(_ label: String, _ hex: String, _ choose: @escaping (String) -> Void) -> some View {
        HStack(spacing: GoalCharacteristicsWeb.amountGap) {
            ColorPicker(label, selection: Binding(get: { Color(hex: hex) }, set: { $0.hexString.map(choose) }), supportsOpacity: false)
                .labelsHidden()
                .frame(width: GoalCharacteristicsWeb.colorWidth, height: GoalCharacteristicsWeb.colorHeight)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(label == "Main" ? "Colours" : label)
            Text(label).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).accessibilityHidden(true)
        }
    }

    private func save() {
        let changes = edits
        Task {
            do {
                try await model.saveCompletedColors(changes)
                edits = [:]
                report((true, "Completed goal colors saved."))
            } catch { report((false, "Failed to save settings: \(OnlineAction.message(error))")) }
        }
    }

    private func reset() {
        Task {
            do {
                try await model.saveCompletedColors(["completed_primary_color": .null, "completed_secondary_color": .null])
                edits = [:]
                report((true, "Reset to defaults."))
            } catch { report((false, "Failed to reset colors: \(OnlineAction.message(error))")) }
        }
    }
}

// MARK: AI Connections

/// AgentConnectionsPanel: the embedded assistant's providers, how to connect ChatGPT or Claude (when the
/// deployment allows connectors), and the AI products connected to the account, each revocable.
struct AIConnectionsPage: View {
    let model: SettingsModel
    @Environment(\.openURL) private var openURL
    @State private var revoking = false
    @State private var revokeFailed = false

    /// The web's VITE_AGENT_MCP_RESOURCE_URI: the server URL people paste into their AI product. The web build
    /// sets none, so neither does the app, and both say it isn't configured.
    static let endpoint: String? = nil

    /// providerSetup.
    static let setup: [(id: String, label: String, url: String, guide: String, instructions: String)] = [
        ("chatgpt", "ChatGPT", "https://chatgpt.com",
         "https://help.openai.com/en/articles/12584461-developer-mode-and-mcp-apps-in-chatgpt",
         "Open Settings → Apps, create a custom MCP app, and paste the Fractal server URL."),
        ("claude", "Claude", "https://claude.ai",
         "https://support.anthropic.com/en/articles/11175166-getting-started-with-custom-connectors-using-remote-mcp",
         "Open Settings → Connectors, add a custom remote MCP connector, and paste the Fractal server URL."),
    ]

    var body: some View {
        let enabled = model.flags["ai_agent_connectors"] ?? false
        VStack(alignment: .leading, spacing: Metric.spacing("xl")) {
            SettingsSection(title: "Embedded assistant",
                            description: "Use the Fractal Goals chat window to plan changes across goals, sessions, activities, metrics, programs, notes, and templates. Every change is previewed here before it can run.") {
                section {
                    if model.embeddedProvidersFailed {
                        paragraph("Embedded assistant availability is unavailable right now. Try again later.", tone: .danger)
                    } else if let providers = model.embeddedProviders {
                        note(providers["billing_notice"]?.string ?? "Embedded requests use the provider account configured for this Fractal deployment.")
                        let list = providers["providers"]?.array ?? []
                        if list.isEmpty {
                            paragraph("No embedded provider is enabled for this deployment yet.")
                        } else {
                            ForEach(Array(list.enumerated()), id: \.offset) { _, provider in
                                card {
                                    heading(provider["id"]?.string == "openai" ? "OpenAI" : "Anthropic")
                                    (Text("Available model: ") + Text(provider["model"]?.string ?? "").fontWeight(.semibold))
                                        .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary).aiLines()
                                }
                            }
                        }
                    } else {
                        paragraph("Checking embedded provider availability…")
                    }
                }
            }
            SettingsSection(title: enabled ? "Connect ChatGPT or Claude" : "AI connections are paused",
                            description: enabled ? "Add Fractal Goals in the AI product you already use. Sign in to that product there, then it will return you to Fractal to approve the fractals and permissions it can access." : nil) {
                section {
                    if enabled {
                        note("Choose an available model inside ChatGPT or Claude; the provider handles its subscription usage. Fractal does not receive a provider subscription token or use its API keys. Connector features depend on your provider plan: ChatGPT currently limits MCP write actions to Business, Enterprise, and Edu, while Pro supports read and fetch. Claude remote connectors are available on Pro, Max, Team, and Enterprise plans.")
                        paragraph("The MCP server URL is not configured for this app deployment.")
                        ForEach(Self.setup, id: \.id) { provider in
                            card {
                                heading(provider.label)
                                paragraph(provider.instructions)
                                FlowLayout(spacing: AIConnectionsWeb.gap, lineSpacing: AIConnectionsWeb.gap) {
                                    link("Open \(provider.label)", provider.url)
                                    link("View setup guide", provider.guide)
                                }
                            }
                        }
                    } else {
                        paragraph("New AI connections are unavailable while this integration is disabled. Existing connections remain listed below so you can revoke them.")
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                    paragraph("AI proposals never write until you approve them here. Revoking a connection blocks future access and stops any queued work that has not run.")
                }
            }
            SettingsSection(title: "Connected services") {
                section {
                    if let failure = model.agentConnectionsFailure {
                        paragraph("Connections are unavailable: \(failure)", tone: .danger)
                    } else if let connections = model.agentConnections {
                        if connections.isEmpty { paragraph("No AI products are connected to this account.") }
                        ForEach(Array(connections.enumerated()), id: \.offset) { _, connection in
                            connectionRow(connection)
                        }
                    } else {
                        FGLoadingState(label: "Loading connections…", variant: .inline)
                    }
                    if revokeFailed { paragraph("Could not revoke this connection. Please retry.", tone: .danger) }
                }
            }
        }
        .task { await model.loadAgent() }
    }

    /// `.connection`: the product, its fractals, permissions and when, then Revoke (stacked on phones).
    private func connectionRow(_ connection: JSONValue) -> some View {
        let list = { (key: String) in (connection[key]?.array ?? []).compactMap(\.string).joined(separator: ", ") }
        let created = connection["created_at"]?.string.flatMap(SessionCardContent.parseDate)
        return VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                FGText(connection["client_name"]?.string ?? "", size: .sm, weight: .semibold)
                paragraph("Fractals: \(list("root_ids").isEmpty ? "None" : list("root_ids"))")
                paragraph("Permissions: \(list("scopes").isEmpty ? "None" : list("scopes"))")
                paragraph("Connected \(created.map { $0.formatted(date: .numeric, time: .omitted) } ?? "recently")")
            }
            Button("Revoke") { revoke(connection["id"]?.string ?? "") }
                .buttonStyle(AIConnectionsButtonStyle())
                .disabled(revoking)
        }
        .padding(AIConnectionsWeb.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: AIConnectionsWeb.cardRadius).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }

    private func revoke(_ id: String) {
        Task {
            revoking = true
            defer { revoking = false }
            do { revokeFailed = false; try await model.revokeAgentConnection(id) } catch { revokeFailed = true }
        }
    }

    /// `.section`.
    private func section<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) { content() }.padding(.top, Metric.spacing("sm"))
    }

    private enum Tone { case secondary, danger }

    /// `.section p`: 13pt secondary text on a 1.5 line.
    private func paragraph(_ text: String, tone: Tone = .secondary) -> some View {
        Text(text).font(Metric.font("sm")).foregroundStyle(tone == .danger ? Palette.danger : Palette.textSecondary)
            .fixedSize(horizontal: false, vertical: true).aiLines()
    }

    /// `.modelNote`: the paragraph in a panel edged in the brand colour.
    private func note(_ text: String) -> some View {
        paragraph(text)
            .padding(Metric.spacing("md"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ThemeColor("color-bg-elevated"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(alignment: .leading) { Rectangle().fill(Palette.brand).frame(width: AIConnectionsWeb.noteEdge) }
            .clipShape(RoundedRectangle(cornerRadius: Metric.radius("sm")))
    }

    /// `.providerCard`.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: AIConnectionsWeb.cardGap) { content() }
            .padding(AIConnectionsWeb.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: AIConnectionsWeb.cardRadius).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }

    /// `.providerCard h4`.
    private func heading(_ text: String) -> some View {
        Text(text).font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary).webLines("sm").accessibilityAddTraits(.isHeader)
    }

    /// `.providerCard a`: 40pt tall on touch screens.
    private func link(_ title: String, _ url: String) -> some View {
        Button { URL(string: url).map { openURL($0) } } label: {
            Text(title).font(Metric.font("sm", weight: .semibold)).foregroundStyle(ThemeColor("color-link"))
                .frame(minHeight: AIConnectionsWeb.linkHeight)
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityAddTraits(.isLink)
    }
}

/// AgentConnectionsPanel.module.css's sizes.
enum AIConnectionsWeb {
    static let gap: CGFloat = 14 // web: client/src/components/agent/AgentConnectionsPanel.module.css .providerCard
    static let cardGap: CGFloat = 10 // web: client/src/components/agent/AgentConnectionsPanel.module.css .providerCard
    static let cardPadding: CGFloat = 14 // web: client/src/components/agent/AgentConnectionsPanel.module.css .providerCard
    static let cardRadius: CGFloat = 10 // web: client/src/components/agent/AgentConnectionsPanel.module.css .providerCard
    static let noteEdge: CGFloat = 3 // web: client/src/components/agent/AgentConnectionsPanel.module.css .modelNote
    static let linkHeight: CGFloat = 40 // web: client/src/components/agent/AgentConnectionsPanel.module.css .providerCard a
    static let buttonHeight: CGFloat = 40 // web: client/src/components/agent/AgentConnectionsPanel.module.css .connection button
    static let lineHeight: CGFloat = 1.5 // web: client/src/components/agent/AgentConnectionsPanel.module.css .section p
}

/// `.connection button`: an elevated, outlined button, 40pt tall.
private struct AIConnectionsButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, Metric.spacing("md"))
            .frame(minHeight: AIConnectionsWeb.buttonHeight)
            .background(ThemeColor("color-bg-elevated"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }
}

private extension View {
    /// `.section p`'s 1.5 line.
    @MainActor func aiLines() -> some View {
        lineHeight(Metric.fontSize("sm"), Metric.fontSize("sm") * AIConnectionsWeb.lineHeight)
    }
}

// MARK: Getting Started

struct GettingStartedPage: View {
    let model: SettingsModel
    @State private var message: String?

    var body: some View {
        let steps = model.onboarding?["steps"]?.array ?? model.onboarding?["checklist"]?.array ?? []
        let dismissed = model.onboarding?["dismissed"]?.bool ?? false
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            if let message { Text(message).font(Metric.font("sm")).foregroundStyle(Palette.brand) }
            SettingsSection(title: "Getting Started", description: "Track your initial Fractal Goals setup.") {
                if steps.isEmpty {
                    Text("You’re all set up! Create goals, log sessions, and track progress in Analytics.")
                        .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                } else {
                    VStack(spacing: Metric.spacing("sm")) {
                        ForEach(steps, id: \.self) { step in
                            let done = step["completed"]?.bool == true
                            HStack(spacing: 10) {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(done ? Palette.success : Palette.textMuted)
                                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                    Text(step["title"]?.string ?? step["label"]?.string ?? "Step")
                                        .font(Metric.font("md", weight: .medium)).foregroundStyle(Palette.textPrimary)
                                    if let desc = step["description"]?.string, !desc.isEmpty {
                                        Text(desc).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                                    }
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(Palette.appBackground, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
                        }
                    }
                }
                Button(dismissed ? "Show onboarding checklist" : "Dismiss onboarding checklist") {
                    Task {
                        do { try await model.updateOnboarding(["dismissed": .bool(!dismissed)]); message = "Updated" }
                        catch { message = OnlineAction.message(error) }
                    }
                }
                .buttonStyle(AppButtonStyle(variant: .secondary))
                .padding(.top, Metric.spacing("sm"))
            }
        }
        .task { await model.loadOnboarding() }
    }
}

// MARK: Sync Review

struct SyncSettingsPage: View {
    @Environment(AppModel.self) private var app
    @State private var syncing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            SettingsSection(title: "Device Sync", description: "Changes saved on this device while offline sync automatically when you reconnect.") {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsRow(label: "Pending changes", description: "Waiting to send to the server", first: true) {
                        Text("\(app.pendingCount)").font(Metric.font("md", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    }
                    SettingsRow(label: "Refused changes", description: "Changes the server rejected") {
                        Text("\(app.rejectedCount)").font(Metric.font("md", weight: .bold))
                            .foregroundStyle(app.rejectedCount > 0 ? Palette.danger : Palette.textPrimary)
                    }
                    if let synced = app.syncedAt {
                        SettingsRow(label: "Last synced", description: synced.formatted(date: .abbreviated, time: .shortened)) { EmptyView() }
                    }
                    if let problem = app.syncProblem {
                        Text(problem).font(Metric.font("xs")).foregroundStyle(Palette.danger)
                    }
                    Button(syncing ? "Syncing..." : "Sync Now") {
                        syncing = true
                        Task { await app.syncNow(); syncing = false }
                    }
                    .buttonStyle(AppButtonStyle())
                    .disabled(syncing || !app.isOnline)
                }
            }
        }
    }
}
