import FractalAPI
import FractalDesign
import FractalFeatures
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Renders media attachments (images, video thumbnails, audio) and detected video embeds (YouTube,
/// Vimeo, Loom) for goal descriptions and notes.
struct MediaAttachmentsView: View {
    let app: AppModel
    let rootId: String
    let attachments: [JSONValue]
    var textForEmbeds: String = ""
    @State private var token: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        let embeds = Self.videoEmbeds(in: textForEmbeds)
        if !attachments.isEmpty || !embeds.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                if !attachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Metric.spacing("sm")) {
                            ForEach(Array(attachments.enumerated()), id: \.offset) { _, item in
                                let assetId = (item["id"] ?? item["asset_id"])?.string ?? ""
                                let mime = item["mime_type"]?.string ?? ""
                                let name = item["name"]?.string ?? "Attachment"
                                Button {
                                    if let url = Media.url(app, rootId: rootId, assetId: assetId, kind: "open", token: token) {
                                        openURL(url)
                                    }
                                } label: {
                                    VStack(spacing: Metric.spacing("xs")) {
                                        Group {
                                            if mime.hasPrefix("audio") {
                                                Image(systemName: "waveform").font(.system(size: 22)).foregroundStyle(Palette.textSecondary)
                                            } else if let url = Media.url(app, rootId: rootId, assetId: assetId,
                                                                          kind: mime.hasPrefix("video") ? "thumbnail" : "content", token: token) {
                                                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: {
                                                    Image(systemName: mime.hasPrefix("video") ? "video" : "photo").foregroundStyle(Palette.textMuted)
                                                }
                                            } else {
                                                Image(systemName: "paperclip").foregroundStyle(Palette.textMuted)
                                            }
                                        }
                                        .frame(width: 76, height: 76)
                                        .background(Palette.cardAlt)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                                        .overlay {
                                            if mime.hasPrefix("video") {
                                                Image(systemName: "play.circle.fill").font(.system(size: 22)).foregroundStyle(.white)
                                                    .shadow(radius: 3)
                                            }
                                        }
                                        Text(name).font(Metric.font(size: 10)).foregroundStyle(Palette.textMuted).lineLimit(1).frame(width: 76)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(name)
                            }
                        }
                    }
                    .task { token = await Media.mediaToken(app) }
                }
                ForEach(embeds) { embed in
                    Button { openURL(embed.url) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.rectangle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Palette.brand)
                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                Text(embed.provider).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                                Text(embed.url.absoluteString).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right.square").font(.system(size: 12)).foregroundStyle(Palette.textMuted)
                        }
                        .padding(10)
                        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    struct VideoEmbed: Identifiable, Equatable {
        let id: String
        let provider: String
        let url: URL
    }

    static func videoEmbeds(in text: String) -> [VideoEmbed] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var seen = Set<String>()
        return detector.matches(in: text, range: range).compactMap { match in
            guard let url = match.url, let host = url.host?.lowercased(), seen.insert(url.absoluteString).inserted else { return nil }
            if host.contains("youtube.com") || host.contains("youtu.be") {
                return VideoEmbed(id: url.absoluteString, provider: "YouTube Video", url: url)
            }
            if host.contains("vimeo.com") {
                return VideoEmbed(id: url.absoluteString, provider: "Vimeo Video", url: url)
            }
            if host.contains("loom.com") {
                return VideoEmbed(id: url.absoluteString, provider: "Loom Video", url: url)
            }
            return nil
        }
    }
}

/// Reusable picker for attaching pictures, video, or audio to a note or goal using cloud storage.
struct MediaUploadButton: View {
    let app: AppModel
    let rootId: String
    @Binding var attachments: [JSONValue]
    @State private var photoItem: PhotosPickerItem?
    @State private var pickingFile = false
    @State private var uploading = false
    @State private var error: String?

    var body: some View {
        let isUploading = uploading
        HStack(spacing: Metric.spacing("sm")) {
            PhotosPicker(selection: $photoItem, matching: .any(of: [.images, .videos])) {
                Label(isUploading ? "Uploading…" : "Photo / Video", systemImage: "photo.on.rectangle")
                    .font(Metric.font("xs", weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
            }
            .buttonStyle(.plain)
            .disabled(uploading || attachments.count >= Media.maxAttachments)
            Button { pickingFile = true } label: {
                Label("Audio / File", systemImage: "paperclip")
                    .font(Metric.font("xs", weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
            }
            .buttonStyle(.plain)
            .disabled(uploading || attachments.count >= Media.maxAttachments)
            if let error {
                Text(error).font(Metric.font("2xs")).foregroundStyle(Palette.danger).lineLimit(1)
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await uploadPhoto(item) }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image, .movie, .audio]) { result in
            guard case .success(let url) = result else { return }
            Task { await uploadFile(url) }
        }
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        uploading = true; error = nil
        defer { uploading = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else { return }
            let type = item.supportedContentTypes.first
            let mime = type?.preferredMIMEType ?? "image/jpeg"
            let ext = type?.preferredFilenameExtension ?? "jpg"
            try await send(name: "attachment-\(Int(Date().timeIntervalSince1970)).\(ext)", mime: mime, data: data)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func uploadFile(_ url: URL) async {
        uploading = true; error = nil
        defer { uploading = false }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let type = UTType(filenameExtension: url.pathExtension)
            let mime = type?.preferredMIMEType ?? "application/octet-stream"
            try await send(name: url.lastPathComponent, mime: mime, data: data)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func send(name: String, mime: String, data: Data) async throws {
        let connections = Media.connections(app)
        await connections.load()
        guard let provider = Media.destination(connections.value) else {
            error = "Connect Google Drive or Dropbox in Settings → Cloud Storage to attach media."
            return
        }
        let asset = try await Media.upload(app, rootId: rootId, provider: provider, name: name, mimeType: mime, data: data)
        if asset != .null { attachments.append(asset) }
    }
}
