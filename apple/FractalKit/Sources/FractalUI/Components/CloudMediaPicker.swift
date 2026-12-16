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
    @State private var connections: CachedRead?
    @State private var listing: (provider: String, files: [JSONValue], cursor: String?)?
    @State private var busy = false
    @State private var error: String?

    private var providers: [JSONValue] { (connections?.value?["providers"]?.array ?? []).filter { $0["configured"]?.bool == true } }

    var body: some View {
        WebModal(title: "Choose from cloud storage") {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                FGText("Files stay in your cloud storage. Private files keep their sharing settings.")
                if connections?.loading == true && connections?.value == nil {
                    FGLoadingState(label: "Loading storage…")
                } else if connections?.value == nil, connections?.failure != nil {
                    HStack {
                        FGText("Storage could not load.")
                        Button("Retry") { Task { await connections?.load() } }.buttonStyle(.fg(.primary, size: .sm))
                    }
                } else if providers.isEmpty {
                    FGText("Cloud storage isn't available yet. You can still paste shared links into your note.")
                }
                ForEach(Array(providers.enumerated()), id: \.offset) { _, provider in row(provider) }
                if !providers.isEmpty {
                    FGText("Manage cloud storage in Settings.", size: .xs, tone: .muted)
                }
                if let listing { files(listing) }
                if busy { FGText("Working…", tone: .muted).accessibilityAddTraits(.updatesFrequently) }
                if let error { FGText(error, size: .sm, tone: .danger) }
                FGText("Media needs an internet connection.", size: .xs, tone: .muted)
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
        return VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
            FGText(Media.label(id), weight: .bold)
            if provider["connected"]?.bool == true {
                if let account = provider["account_label"]?.string { FGText(account, size: .sm, tone: .secondary) }
                Button("Choose file") { run { try await list(id, cursor: nil) } }
                    .buttonStyle(.fg(.primary, size: .sm)).disabled(busy)
            } else {
                if provider["status"]?.string == "reconnect_required" {
                    FGText("Access expired. Reconnect to attach files.", size: .xs, tone: .muted)
                }
                FGText("\(provider["status"]?.string == "not_connected" ? "Connect" : "Reconnect") \(Media.label(id)) in Settings → Cloud Storage.",
                       size: .sm, tone: .secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Metric.spacing("sm"))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
    }

    @ViewBuilder private func files(_ listing: (provider: String, files: [JSONValue], cursor: String?)) -> some View {
        if listing.provider == "dropbox" {
            FGText("Files in Apps/Fractal Goals. Add existing files to that folder in Dropbox.", size: .xs, tone: .muted)
        }
        let media = listing.files.filter { Media.isMedia($0["mime_type"]?.string) }
        ForEach(Array(media.enumerated()), id: \.offset) { _, file in
            Button(file["name"]?.string ?? "File") {
                run { onAdd(try await Media.importFile(app, rootId: rootId, provider: listing.provider, file: file)) }
            }
            .buttonStyle(.fg(.secondary, size: .sm)).disabled(busy)
        }
        if media.isEmpty { FGText(listing.provider == "dropbox" ? "No files in the app folder yet." : "No files yet.") }
        if let cursor = listing.cursor {
            Button("Load more files") { run { try await list(listing.provider, cursor: cursor) } }
                .buttonStyle(.fg(.secondary, size: .sm)).disabled(busy)
        }
    }

    private func list(_ provider: String, cursor: String?) async throws {
        if provider == "dropbox" {
            let page = try await Media.dropboxFiles(app, cursor: cursor)
            listing = (provider, (cursor == nil ? [] : listing?.files ?? []) + page.files, page.cursor)
        } else {
            listing = (provider, try await Media.driveFiles(app), nil)
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do { try await action() } catch {
                self.error = (error as? any LocalizedError)?.errorDescription ?? (error as? OnlineAction.Failure)?.message
                    ?? "The file could not be attached. Try again."
            }
        }
    }
}
