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
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textSecondary)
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

    private func sectionHeader(_ label: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: Metric.spacing("sm")) {
                Button { open = nil } label: {
                    HStack(spacing: Metric.spacing("2xs")) {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .semibold))
                        Text("All settings").font(Metric.font("md"))
                    }
                    .foregroundStyle(Palette.brand).padding(.horizontal, Metric.spacing("sm")).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                Spacer()
                Text(label).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                    .padding(.trailing, Metric.spacing("sm"))
            }
            .padding(.horizontal, Metric.spacing("sm"))
            Rectangle().fill(Palette.border).frame(height: 1).padding(.horizontal, Metric.spacing("md"))
        }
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
            if let description {
                Text(description).specText(descriptionBox).padding(.top, titleBox.space(to: descriptionBox))
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.top, description == nil ? rowBox.y - titleBox.height : descriptionBox.space(to: rowBox))
        }
        .padding(danger ? Metric.spacing("md") : 0)
        .background(danger ? AnyShapeStyle(Palette.danger.opacity(0.05)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay {
            if danger { RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.danger, lineWidth: 1) }
        }
    }
}

/// One setting: label and help, the control beside it (or under it when `stacked`).
struct SettingsRow<Control: View>: View {
    let label: String
    var description: String?
    var stacked = false
    var first = false
    @ViewBuilder let control: Control

    var body: some View {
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

    var body: some View {
        Toggle(label, isOn: $isOn).toggleStyle(.fgSwitch)
    }
}

/// SettingsControls.module.css `.input` / `.select`.
extension View {
    func settingsField() -> some View {
        font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
            .padding(.horizontal, Metric.spacing("sm"))
            .frame(minHeight: 32)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
    }
}

/// A web <select>: the value, a chevron, the options in a menu.
struct SettingsSelect: View {
    let options: [(value: String, label: String)]
    @Binding var value: String
    var disabled = false

    var body: some View {
        Menu {
            ForEach(options, id: \.value) { option in Button(option.label) { value = option.value } }
        } label: {
            HStack {
                Text(options.first { $0.value == value }?.label ?? value).lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.textSecondary)
            }
            .settingsField()
            .contentShape(Rectangle())
        }
        .disabled(disabled)
        .opacity(disabled ? 0.6 : 1)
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
                    SettingsSelect(options: TimeZone.knownTimeZoneIdentifiers.map { ($0, $0) },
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
                                                  }), size: .compact)
                        if model.theme.mode == .schedule {
                            HStack(spacing: Metric.spacing("md")) {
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
                            Text("days").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                        }
                    }
                    SettingsRow(label: "Progress comparisons", description: "Compare each activity with its previous instance.") {
                        SettingsSwitch(isOn: Binding(get: { model.progressSettings?["enabled"]?.bool != false },
                                                     set: { on in run { try await model.saveProgress(["enabled": .bool(on)]) } }),
                                       label: "Progress comparisons")
                    }
                    SettingsRow(label: "Show changes as", description: "How the difference from the previous instance is written.", stacked: true) {
                        ToggleTabs(items: [("percent", "Percent (▲12%)"), ("absolute", "Absolute (+5)")],
                                   value: Binding(get: { model.progressSettings?["delta_display_mode"]?.string ?? "percent" },
                                                  set: { mode in run { try await model.saveProgress(["delta_display_mode": .string(mode)]) } }))
                    }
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
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            Text(title).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
            DatePicker(title, selection: Binding(
                get: { formatter.date(from: model.theme[keyPath: key]) ?? Date() },
                set: { date in var next = model.theme; next[keyPath: key] = formatter.string(from: date); model.theme = next }),
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { failure = nil; try await action() } catch { failure = OnlineAction.message(error) } }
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
                let fractals = model.fractals
                if !fractals.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Count from").font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Button {
                                    model.usageRootIds = []
                                    Task { await model.reloadUsage() }
                                } label: {
                                    Text("All fractals").font(Metric.font("xs", weight: .medium))
                                        .foregroundStyle(model.usageRootIds.isEmpty ? Palette.brand : Palette.textPrimary)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(model.usageRootIds.isEmpty ? AnyShapeStyle(ColorMix("color-brand-primary", 14, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt), in: Capsule())
                                        .overlay(Capsule().strokeBorder(model.usageRootIds.isEmpty ? Palette.brand : Palette.border))
                                }
                                .buttonStyle(.plain)
                                ForEach(fractals, id: \.id) { f in
                                    let on = model.usageRootIds.contains(f.id)
                                    Button {
                                        if on { model.usageRootIds.remove(f.id) } else { model.usageRootIds.insert(f.id) }
                                        Task { await model.reloadUsage() }
                                    } label: {
                                        Text(f.name).font(Metric.font("xs", weight: .medium))
                                            .foregroundStyle(on ? Palette.brand : Palette.textPrimary)
                                            .padding(.horizontal, 10).padding(.vertical, 5)
                                            .background(on ? AnyShapeStyle(ColorMix("color-brand-primary", 14, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt), in: Capsule())
                                            .overlay(Capsule().strokeBorder(on ? Palette.brand : Palette.border))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.vertical, Metric.spacing("xs"))
                }
                if model.usage == nil {
                    ProgressView().padding(.vertical, Metric.spacing("sm"))
                } else {
                    VStack(spacing: Metric.spacing("sm")) {
                        ForEach(model.quotaRows, id: \.resource) { row in usage(row) }
                    }
                    .padding(.top, Metric.spacing("sm"))
                }
            }
            SettingsSection(title: "Password") {
                form {
                    SettingsInput(label: "Current password", text: $current, secure: true)
                    SettingsInput(label: "New password", text: $newPassword, secure: true)
                    submit("Update password", disabled: current.isEmpty || newPassword.count < 8) {
                        let values = (current, newPassword)
                        run { try await model.changePassword(current: values.0, new: values.1) }
                    }
                }
            }
            SettingsSection(title: "Email") {
                form {
                    FormField(label: "New email address", text: $email, content: .email)
                    SettingsInput(label: "Current password", text: $emailPassword, secure: true)
                    submit("Update email", disabled: email.isEmpty || emailPassword.isEmpty) {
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

    static func lastUsed(_ value: String?) -> String {
        guard let value, let date = ISO8601DateFormatter().date(from: value) else { return "" }
        return date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    private func usage(_ row: SettingsModel.QuotaRow) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            HStack {
                Text(row.label.prefix(1).uppercased() + row.label.dropFirst()).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                Spacer()
                (Text("\(row.used)").foregroundStyle(Palette.textPrimary)
                    + Text(row.limit.map { " of \($0)" } ?? " · no limit").foregroundStyle(Palette.textSecondary))
                    .font(Metric.font("sm"))
            }
            if row.limit != nil {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.border.opacity(0.6))
                        Capsule().fill(row.percent >= 90 ? Palette.warning : Palette.brand)
                            .frame(width: proxy.size.width * CGFloat(row.percent) / 100)
                    }
                }
                .frame(height: 4)
            }
        }
    }

    private func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) { content() }.padding(.top, Metric.spacing("sm"))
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
struct StorageSettingsPage: View {
    let model: SettingsModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var message: String?

    static func name(_ provider: String) -> String {
        provider == "google_drive" ? "Google Drive" : provider == "dropbox" ? "Dropbox" : provider
    }

    var body: some View {
        let providers = model.storage?["providers"]?.array ?? []
        let connected = providers.filter { $0["connected"]?.bool == true }
        let destination = Media.destination(model.storage)
        VStack(alignment: .leading, spacing: Metric.spacing("xl")) {
            SettingsSection(title: "Cloud storage",
                            description: "Attach pictures, video and audio to notes from your own cloud storage. Originals stay in your account; Fractal Goals keeps only a reference to each file.") {
                if model.storage == nil { ProgressView().padding(.vertical, Metric.spacing("sm")) }
                ForEach(Array(providers.enumerated()), id: \.offset) { index, provider in
                    let id = provider["provider"]?.string ?? ""
                    SettingsRow(label: Self.name(id), description: [status(provider), provider["account_label"]?.string].compactMap { $0 }.joined(separator: " · "),
                                first: index == 0) {
                        if provider["connected"]?.bool == true {
                            Button("Disconnect") { run { try await model.disconnect(id) } }.buttonStyle(SmallButtonStyle())
                        } else if provider["configured"]?.bool != false {
                            Button(provider["status"]?.string == "reconnect_required" ? "Reconnect" : "Connect") { connect(id) }
                                .buttonStyle(SmallButtonStyle(variant: .primary))
                        }
                    }
                }
            }
            if connected.count > 1 {
                SettingsSection(title: "Save new uploads to", description: "Files you paste, drop or upload from this device go to this account.") {
                    ForEach(Array(connected.enumerated()), id: \.offset) { index, provider in
                        let id = provider["provider"]?.string ?? ""
                        Button { run { try await model.setDestination(id) } } label: {
                            HStack {
                                Image(systemName: destination == id ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(destination == id ? Palette.brand : Palette.textSecondary)
                                Text(Self.name(id)).font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                                Spacer()
                            }
                            .padding(.vertical, Metric.spacing("sm")).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(destination == id ? .isSelected : [])
                    }
                }
            }
            if let limits = model.storage?["limits"] {
                SettingsSection(title: "Limits") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(limitLines(limits), id: \.self) { line in
                            HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("sm")) { Text("•"); Text(line).fixedSize(horizontal: false, vertical: true) }
                        }
                        Text("Disconnecting or deleting a note never deletes files from your storage.")
                            .foregroundStyle(Palette.textSecondary).padding(.top, Metric.spacing("xs"))
                    }
                    .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary).padding(.top, Metric.spacing("sm"))
                }
            }
            if let message { Text(message).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary) }
        }
        .task { await model.loadStorage() }
    }

    private func limitLines(_ limits: JSONValue) -> [String] {
        var lines: [String] = []
        if let bytes = limits["max_file_bytes"]?.number { lines.append("Up to \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary)) per file") }
        if let count = limits["max_attachments"]?.number { lines.append("Up to \(Int(count)) attachments per note") }
        lines.append("JPEG, PNG, WebP and GIF pictures; MP4 and WebM video; MP3, M4A, WAV, FLAC and OGG audio")
        lines.append("Attachments need an internet connection; note text still works offline")
        return lines
    }

    private func status(_ provider: JSONValue) -> String {
        if provider["configured"]?.bool == false { return "Not available on this server" }
        switch provider["status"]?.string {
        case "reconnect_required": return "Reconnect to keep using it"
        default: return provider["connected"]?.bool == true ? "Connected" : "Not connected"
        }
    }

    /// openConsent: the provider's consent in the system sign-in window, back on "fractalgoals://".
    private func connect(_ provider: String) {
        run {
            guard let url = try await model.consentURL(provider) else { return }
            let ended = try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "fractalgoals")
            let result = try await model.finishConnecting(provider, callback: ended)
            message = result == "connected" ? "\(Self.name(provider)) connected" : "Not connected (\(result))"
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task { do { message = nil; try await action() } catch { message = OnlineAction.message(error) } }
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
