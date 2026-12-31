import AuthenticationServices
import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// CloudMediaDialog: an existing file from the connected Google Drive or Dropbox as an attachment. Files stay in
/// the cloud storage; device uploads go through the composer.
/// @web notes/CloudMediaDialog
struct CloudMediaPicker: View {
    let rootId: String
    let onAdd: (JSONValue) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var connections: CachedRead?
    @State private var listing: CloudFileListing?
    /// The provider being waited on.
    @State private var busy: String?
    /// Accounts whose access turned out to be gone while still listed as connected; reconnecting one clears it.
    @State private var expired: Set<String> = []
    @State private var failure: (provider: String, message: String)?

    private var providers: [JSONValue] { (connections?.value?["providers"]?.array ?? []).filter { $0["configured"]?.bool == true } }

    var body: some View {
        WebModal(title: "Choose from cloud storage", usesModalBody: false) {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                if connections?.loading != false && connections?.value == nil {
                    FGLoadingState(label: "Loading storage…")
                } else if connections?.value == nil, connections?.failure != nil {
                    HStack(spacing: Metric.spacing("md")) {
                        FGText("Storage could not load.", size: .sm)
                        Spacer(minLength: 0)
                        Button("Retry") { Task { await connections?.load() } }.buttonStyle(.fg(.secondary, size: .sm))
                    }
                } else if providers.isEmpty {
                    FGText("Cloud storage isn't available yet. You can still paste shared links into your note.", size: .sm, tone: .secondary)
                } else {
                    FGText("Files stay in your cloud storage and keep their sharing settings.", size: .sm, tone: .secondary)
                    VStack(spacing: Metric.spacing("sm")) {
                        ForEach(providers, id: \.self) { provider in row(provider) }
                    }
                    // The web links to Settings in a new tab; leaving here would lose the note being written.
                    FGText("Manage cloud storage in Settings.", size: .xs, tone: .secondary)
                }
            }
        }
        .task {
            let read = Media.connections(app)
            connections = read
            await read.load()
        }
    }

    private func row(_ provider: JSONValue) -> some View {
        let id = provider["provider"]?.string ?? ""
        return CloudProviderRow(
            provider: provider, expired: expired.contains(id), busy: busy, error: failure?.provider == id ? failure?.message : nil,
            listing: listing?.provider == id ? listing : nil,
            choose: { run(id) { try await list(id, cursor: nil) } },
            connect: { connect(id) },
            pick: { file in run(id) { onAdd(try await Media.importFile(app, rootId: rootId, provider: id, file: file)) } },
            more: { run(id) { try await list(id, cursor: listing?.cursor) } }
        )
    }

    private func list(_ provider: String, cursor: String?) async throws {
        if provider == "dropbox" {
            let page = try await Media.dropboxFiles(app, cursor: cursor)
            listing = CloudFileListing(provider: provider, files: (cursor == nil ? [] : listing?.files ?? []) + page.files, cursor: page.cursor)
        } else {
            listing = CloudFileListing(provider: provider, files: try await Media.driveFiles(app), cursor: nil)
        }
    }

    /// The provider's consent in the system sign-in window, as in Settings.
    private func connect(_ provider: String) {
        run(provider) {
            let settings = SettingsModel(app: app, rootId: rootId)
            guard let url = try await settings.consentURL(provider) else { return }
            let ended = try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "fractalgoals")
            let result = StorageSettingsPage.result(provider, try await settings.finishConnecting(provider, callback: ended))
            await connections?.load()
            if result.ok { expired.remove(provider) } else { failure = (provider, result.message) }
        }
    }

    private func run(_ provider: String, _ action: @escaping () async throws -> Void) {
        failure = nil
        busy = provider
        Task {
            defer { busy = nil }
            do { try await action() } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // Closing the sign-in window changes nothing.
            } catch let error as OnlineAction.Failure where error.code == Media.reconnectCode {
                expired.insert(provider)
                if listing?.provider == provider { listing = nil }
            } catch {
                failure = (provider, (error as? any LocalizedError)?.errorDescription ?? (error as? OnlineAction.Failure)?.message
                    ?? "The file could not be attached. Try again.")
            }
        }
    }
}

struct CloudFileListing {
    let provider: String
    let files: [JSONValue]
    let cursor: String?
}

/// ProviderRow: one storage account, what's wrong with it if anything, and the one thing to do next.
struct CloudProviderRow: View {
    let provider: JSONValue
    var expired = false
    var busy: String?
    var error: String?
    var listing: CloudFileListing?
    let choose: () -> Void
    let connect: () -> Void
    let pick: (JSONValue) -> Void
    let more: () -> Void

    private static let icon: CGFloat = 28 // web: client/src/components/notes/CloudMediaDialog.jsx ProviderRow StorageProviderIcon size
    private static let rule: CGFloat = 1 // web: client/src/components/notes/CloudMediaDialog.module.css .folder border-top
    private static let filesHeight: CGFloat = 240 // web: client/src/components/notes/CloudMediaDialog.module.css .files

    var body: some View {
        let id = provider["provider"]?.string ?? ""
        let label = Media.label(id)
        let status = provider["status"]?.string
        let usable = provider["connected"]?.bool == true && !expired
        let lapsed = expired || status == "reconnect_required"
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack(spacing: Metric.spacing("md")) {
                FGStorageProviderIcon(provider: id, size: Self.icon)
                VStack(alignment: .leading, spacing: .zero) {
                    FGText(label, size: .sm, weight: .bold)
                    if usable, let account = provider["account_label"]?.string {
                        FGText(account, size: .xs, tone: .secondary).lineLimit(1).truncationMode(.tail)
                    }
                    if lapsed {
                        FGText("Access expired. Reconnect to attach files.", size: .xs, ink: AnyShapeStyle(ThemeColor("color-warning")))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if usable {
                    action("Choose file", waiting: busy == id, run: choose).buttonStyle(.fg(.primary, size: .sm))
                } else {
                    let title = status == "not_connected" ? "Connect" : "Reconnect"
                    action(title, waiting: busy == id, run: connect).buttonStyle(.fg(lapsed ? .primary : .secondary, size: .sm))
                        .accessibilityLabel("\(title) \(label)")
                }
            }
            if let error { FGText(error, size: .sm, tone: .danger) }
            if let listing { files(listing) }
        }
        .padding(Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeColor("color-bg-card-alt"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }

    private func action(_ title: String, waiting: Bool, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: Metric.spacing("xs")) {
                if waiting { FGSpinner(size: .sm) }
                Text(title)
            }
        }
        .disabled(busy != nil)
        .fixedSize()
    }

    @ViewBuilder private func files(_ listing: CloudFileListing) -> some View {
        let media = listing.files.filter { Media.isMedia($0["mime_type"]?.string) }
        let place = listing.provider == "dropbox" ? "Apps › Fractal Goals in your Dropbox" : "Google Drive"
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            Rectangle().fill(ThemeColor("color-border-card")).frame(height: Self.rule)
            FGText(media.isEmpty ? "No pictures, videos or audio yet. Add some to \(place)." : "From \(place).", size: .sm, tone: .secondary)
            if !media.isEmpty {
                ViewThatFits(in: .vertical) {
                    rows(media)
                    ScrollView { rows(media) }
                }
                .frame(maxHeight: Self.filesHeight)
            }
            if listing.cursor != nil {
                Button("Load more files", action: more).buttonStyle(.fg(.secondary, size: .sm)).disabled(busy != nil)
            }
        }
    }

    private func rows(_ media: [JSONValue]) -> some View {
        VStack(spacing: .zero) {
            ForEach(Array(media.enumerated()), id: \.offset) { _, file in
                Button { pick(file) } label: { FGText(file["name"]?.string ?? "File", size: .sm) }
                    .buttonStyle(CloudFileButtonStyle()).disabled(busy != nil)
            }
        }
    }
}

/// .fileButton: a file's name across the row, shaded while pressed.
private struct CloudFileButtonStyle: ButtonStyle {
    private static let touchTarget: CGFloat = 44 // web: client/src/components/notes/CloudMediaDialog.module.css .fileButton
    private static let disabledOpacity: Double = 0.6 // web: client/src/components/notes/CloudMediaDialog.module.css .fileButton:disabled
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .multilineTextAlignment(.leading)
            .padding(Metric.spacing("sm"))
            .frame(maxWidth: .infinity, minHeight: Self.touchTarget, alignment: .leading)
            .background(configuration.isPressed ? AnyShapeStyle(ThemeColor("color-bg-hover")) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .contentShape(Rectangle())
            .opacity(enabled ? 1 : Self.disabledOpacity)
    }
}
