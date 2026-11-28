import AuthenticationServices
import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// SettingsModal at phone width (MobileSettings): the sections as a list; opening one replaces the
/// list, with "All settings" to go back. General, Account and Cloud Storage are native; Goal
/// Characteristics, AI Connections and Getting Started open the web's settings at that section for now.
struct SettingsView: View {
    @State var model: SettingsModel
    @State var open: String?
    @Binding var path: [Route]
    @Environment(\.dismiss) private var dismiss

    static let native: Set<String> = ["general", "account", "storage"]

    private var sections: [(id: String, label: String, summary: String)] {
        SettingsModel.sections.filter { $0.id != "styling" || model.rootId != nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(Metric.font("xl", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(Palette.danger)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            .padding(.leading, Metric.spacing("lg")).padding(.trailing, Metric.spacing("sm")).padding(.vertical, Metric.spacing("sm"))
            Rectangle().fill(Palette.border).frame(height: 1)
            if let open, let section = sections.first(where: { $0.id == open }) {
                sectionHeader(section.label)
                ScrollView {
                    Group {
                        switch open {
                        case "general": GeneralSettingsPage(model: model)
                        case "account": AccountSettingsPage(model: model)
                        default: StorageSettingsPage(model: model)
                        }
                    }
                    .padding(.horizontal, Metric.spacing("lg")).padding(.top, Metric.spacing("md")).padding(.bottom, Metric.spacing("xl"))
                }
            } else {
                list
            }
        }
        .background(Palette.card)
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
                            path.append(.web("/\(model.rootId.map { "\($0)/goals" } ?? "")?settings=\(section.id)"))
                        }
                    } label: {
                        HStack(spacing: Metric.spacing("md")) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(section.label).font(Metric.font("lg", weight: .medium)).foregroundStyle(Palette.textPrimary)
                                Text(section.summary).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                        }
                        .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, Metric.spacing("sm"))
                        .frame(minHeight: 56).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Rectangle().fill(Palette.border).frame(height: 1).padding(.top, Metric.spacing("md"))
                HStack(spacing: Metric.spacing("lg")) {
                    Button("Privacy Policy") { path.append(.web("/privacy")) }
                    Button("Terms of Service") { path.append(.web("/terms")) }
                    Spacer()
                }
                .font(Metric.font("sm")).foregroundStyle(Palette.brand).buttonStyle(.plain)
                .padding(.horizontal, Metric.spacing("lg")).padding(.vertical, Metric.spacing("md") + 12)
            }
            .padding(.vertical, Metric.spacing("sm"))
        }
    }

    private func sectionHeader(_ label: String) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: Metric.spacing("sm")) {
                Button { open = nil } label: {
                    HStack(spacing: 2) {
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
struct SettingsSection<Content: View>: View {
    let title: String
    var description: String?
    var danger = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Metric.font("base", weight: .semibold)).foregroundStyle(danger ? Palette.danger : Palette.textPrimary)
                .padding(.bottom, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .bottom) { Rectangle().fill(danger ? AnyShapeStyle(Palette.danger.opacity(0.4)) : AnyShapeStyle(Palette.border)).frame(height: 1) }
            if let description {
                Text(description).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary).lineSpacing(3).padding(.top, 10)
            }
            VStack(alignment: .leading, spacing: 0) { content }.padding(.top, Metric.spacing("xs"))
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
            let text = VStack(alignment: .leading, spacing: 2) {
                Text(label).font(Metric.font("md", weight: .medium)).foregroundStyle(Palette.textPrimary)
                if let description {
                    Text(description).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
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
        Toggle(label, isOn: $isOn).labelsHidden().tint(Palette.brand)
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
                                                  }))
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
        return VStack(alignment: .leading, spacing: 4) {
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
        VStack(alignment: .leading, spacing: 4) {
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

/// The web's Button atom at size "sm".
struct SmallButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, danger }
    var variant: Variant = .secondary
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Metric.font("sm", weight: .medium))
            .foregroundStyle(variant == .secondary ? AnyShapeStyle(Palette.textPrimary) : AnyShapeStyle(Color.white))
            .padding(.horizontal, Metric.spacing("md"))
            .frame(minHeight: 32)
            .background(variant == .primary ? AnyShapeStyle(Palette.brand) : variant == .danger ? AnyShapeStyle(Palette.danger) : AnyShapeStyle(Palette.elevated),
                        in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: variant == .secondary ? 1 : 0))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.5)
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
                            HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•"); Text(line).fixedSize(horizontal: false, vertical: true) }
                        }
                        Text("Disconnecting or deleting a note never deletes files from your storage.")
                            .foregroundStyle(Palette.textSecondary).padding(.top, 4)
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
