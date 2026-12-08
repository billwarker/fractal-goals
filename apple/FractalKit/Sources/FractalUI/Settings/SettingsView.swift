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
        .task { await model.loadOnboarding() }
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

    var body: some View {
        let current = options.first { $0.value == value }?.label ?? value
        Menu {
            ForEach(options, id: \.value) { option in Button(option.label) { value = option.value } }
        } label: {
            HStack {
                Text(current).lineLimit(1)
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

struct GoalCharacteristicsPage: View {
    let model: SettingsModel
    @State private var message: String?
    @Environment(\.colorScheme) private var scheme

    static let basicShapes = ["circle", "square", "triangle", "diamond", "hexagon", "star", "twelve-point-star"]
    static let sortOptions: [(id: String, label: String)] = [
        ("manual", "Manual order"), ("deadline", "Deadline"), ("created_at", "Created date"), ("completion_rate", "Completion"),
    ]

    var body: some View {
        let levels = model.goalLevels()
        let shapes = Self.basicShapes + GoalIllusions.shared.names
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            if let message { Text(message).font(Metric.font("sm")).foregroundStyle(Palette.brand) }
            SettingsSection(title: "Goal Levels", description: "Customise each level’s icon, colour, child sorting and reviews.") {
                VStack(spacing: Metric.spacing("md")) {
                    ForEach(levels, id: \.self) { level in
                        let id = level["id"]?.string ?? ""
                        let name = level["name"]?.string ?? "Level"
                        let icon = level["icon"]?.string ?? "circle"
                        let primary = level["color"]?.string ?? "#3a86ff"
                        let secondary = level["secondary_color"]?.string ?? "#1e293b"
                        let sort = level["sort_children_by"]?.string ?? "manual"
                        let reviews = level["uses_reviews"]?.bool ?? false
                        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                            HStack(spacing: 10) {
                                GoalIcon(shape: icon, color: Color(hex: primary), secondaryColor: Color(hex: secondary), isSmart: true, size: 28)
                                Text(name).font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                Spacer()
                                Menu {
                                    ForEach(shapes, id: \.self) { s in
                                        Button(s) { save(id, ["icon": .string(s)]) }
                                    }
                                } label: {
                                    Text(icon).font(Metric.font("xs", weight: .medium)).foregroundStyle(Palette.brand)
                                        .padding(.horizontal, Metric.spacing("sm")).padding(.vertical, Metric.spacing("xs"))
                                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                }
                            }
                            HStack(spacing: Metric.spacing("md")) {
                                Menu {
                                    ForEach(Self.sortOptions, id: \.id) { opt in
                                        Button(opt.label) { save(id, ["sort_children_by": .string(opt.id)]) }
                                    }
                                } label: {
                                    HStack(spacing: Metric.spacing("xs")) {
                                        Text("Sort: \(Self.sortOptions.first { $0.id == sort }?.label ?? sort)")
                                            .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                                        Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(Palette.textMuted)
                                    }
                                }
                                Spacer()
                                Toggle("Reviews", isOn: Binding(get: { reviews }, set: { save(id, ["uses_reviews": .bool($0)]) }))
                                    .toggleStyle(CheckboxStyle())
                                    .font(Metric.font("xs"))
                            }
                        }
                        .padding(Metric.spacing("md"))
                        .background(Palette.appBackground, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
                    }
                }
            }
        }
    }

    private func save(_ id: String, _ fields: [String: JSONValue]) {
        guard !id.isEmpty else { return }
        Task {
            do { try await model.updateLevel(id, fields: fields); message = "Saved" } catch { message = OnlineAction.message(error) }
        }
    }
}

// MARK: AI Connections

struct AIConnectionsPage: View {
    let model: SettingsModel
    @State private var name = ""
    @State private var provider = "openai"
    @State private var apiKey = ""
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xl")) {
            if let message { Text(message).font(Metric.font("sm")).foregroundStyle(Palette.brand) }
            SettingsSection(title: "Connected Assistants", description: "Assistants and API keys connected to your Fractal account.") {
                if model.aiConnections.isEmpty {
                    Text("No AI connections configured yet.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                        .padding(.vertical, 6)
                } else {
                    VStack(spacing: Metric.spacing("sm")) {
                        ForEach(model.aiConnections, id: \.self) { conn in
                            HStack {
                                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                    Text(conn["name"]?.string ?? conn["provider"]?.string ?? "Connection")
                                        .font(Metric.font("md", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                    Text(conn["provider"]?.string ?? "").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                                }
                                Spacer()
                                if let id = conn["id"]?.string {
                                    Button("Remove", role: .destructive) {
                                        Task {
                                            do { try await model.deleteAIConnection(id); message = "Connection removed" }
                                            catch { message = OnlineAction.message(error) }
                                        }
                                    }
                                    .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.danger)
                                }
                            }
                            .padding(10)
                            .background(Palette.appBackground, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border))
                        }
                    }
                }
            }
            SettingsSection(title: "Add Connection") {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsInput(label: "Name", text: $name)
                    ToggleTabs(items: [("openai", "OpenAI"), ("anthropic", "Anthropic"), ("google", "Gemini")], value: $provider)
                    SettingsInput(label: "API Key", text: $apiKey, secure: true)
                    Button("Add Connection") {
                        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let k = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !n.isEmpty, !k.isEmpty else { return }
                        Task {
                            do {
                                try await model.createAIConnection(name: n, provider: provider, apiKey: k)
                                name = ""; apiKey = ""; message = "Connection added"
                            } catch { message = OnlineAction.message(error) }
                        }
                    }
                    .buttonStyle(AppButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .task { await model.loadAIConnections() }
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
