import FractalAPI
import FractalDesign
import FractalFeatures
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// NoteCard in a session: its text, its pictures, video or audio, "Pinned to next …", and a menu to pin
/// it to next time or delete it. A note carried in from an earlier session offers only to unpin it.
struct SessionNoteRow: View {
    let model: SessionDetailModel
    let note: JSONValue
    var carried = false
    let run: (@escaping () async throws -> Void) -> Void
    @State private var editing = false
    @State private var draft = ""
    @State private var showingOptions = false

    static let menuMargin: CGFloat = 8 // web: client/src/hooks/useAnchoredPortalPosition.js margin

    /// What the note's "···" offers: Edit, Pin or Unpin to next time, Delete (carried notes only pin).
    private var options: [(title: String, danger: Bool, action: () -> Void)] {
        let id = note["id"]?.string ?? ""
        var list: [(title: String, danger: Bool, action: () -> Void)] = []
        if !carried {
            list.append(("Edit", false, { draft = note["content"]?.string ?? ""; editing = true }))
        }
        if SessionDetailModel.canCarry(note) {
            let pinned = note["carry_forward"]?.string == "pending"
            let target = note["context_type"]?.string == "session" ? "session" : note["activity_definition_name"]?.string ?? "activity"
            list.append((pinned ? "Unpin from next \(target)" : "Pin to next \(target)", false, {
                run { try await model.setCarryForward(id, on: !pinned) }
            }))
        }
        if !carried {
            list.append(("Delete", true, { run { try await model.deleteNote(id) } }))
        }
        return list
    }

    var body: some View {
        let id = note["id"]?.string ?? ""
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                    if carried {
                        Text("From an earlier session").font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.brand)
                    }
                    if let index = note["set_index"]?.number {
                        Text("Set #\(Int(index) + 1)").font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                    }
                    if editing {
                        VStack(alignment: .trailing, spacing: 6) {
                            TextField("Edit note...", text: $draft, axis: .vertical)
                                .inputFont(13)
                                .padding(6)
                                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.brand, lineWidth: 1))
                            HStack(spacing: Metric.spacing("sm")) {
                                Button("Cancel") { editing = false }
                                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                                Button("Save") {
                                    let updated = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !updated.isEmpty else { return }
                                    editing = false
                                    run { try await model.updateNote(id, content: updated) }
                                }
                                .font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.brand)
                            }
                        }
                    } else if let text = note["content"]?.string, !text.isEmpty {
                        Text(text).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                // NoteCard's options: the web's DropdownMenu.
                Button { showingOptions.toggle() } label: {
                    FGText("···", tone: .muted, weight: .bold)
                        .frame(width: 44, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("Note options")
                .fgDropdown(isPresented: $showingOptions, hug: true, align: .right, margin: SessionNoteRow.menuMargin) {
                    FGDropdownMenu {
                        ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                            FGDropdownMenuItem(option.title, danger: option.danger, first: index == 0) {
                                showingOptions = false
                                option.action()
                            }
                        }
                    }
                }
            }
            let attachments = note["attachments"]?.array ?? []
            if !attachments.isEmpty { AttachmentStrip(model: model, attachments: attachments) }
            if let label = SessionDetailModel.carryLabel(note) {
                Label(label, systemImage: "pin.fill").font(Metric.font("2xs", weight: .medium)).foregroundStyle(Palette.brand)
            }
        }
        .padding(Metric.spacing("sm"))
        .background(carried ? AnyShapeStyle(ColorMix("color-brand-primary", 6, "color-bg-card")) : AnyShapeStyle(Palette.card),
                    in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(carried ? AnyShapeStyle(ColorMix("color-brand-primary", 40, "color-border")) : AnyShapeStyle(Palette.border),
                                                                 lineWidth: 1))
    }
}

/// NoteMedia: each attachment's picture (or its preview frame), opening the original when tapped.
struct AttachmentStrip: View {
    let model: SessionDetailModel
    let attachments: [JSONValue]
    @State private var token: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(attachments.enumerated()), id: \.offset) { _, item in
                    let assetId = (item["id"] ?? item["asset_id"])?.string ?? ""
                    let mime = item["mime_type"]?.string ?? ""
                    Button {
                        if let url = model.mediaURL(assetId, kind: "open", token: token) { openURL(url) }
                    } label: {
                        Group {
                            if mime.hasPrefix("audio") {
                                Image(systemName: "waveform").font(.system(size: 20)).foregroundStyle(Palette.textSecondary)
                            } else if let url = model.mediaURL(assetId, kind: mime.hasPrefix("video") ? "thumbnail" : "content", token: token) {
                                AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: {
                                    Image(systemName: mime.hasPrefix("video") ? "video" : "photo").foregroundStyle(Palette.textMuted)
                                }
                            }
                        }
                        .frame(width: 64, height: 64)
                        .background(Palette.cardAlt)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                        .overlay(alignment: .center) {
                            if mime.hasPrefix("video") { Image(systemName: "play.circle.fill").font(.system(size: 20)).foregroundStyle(.white) }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item["name"]?.string ?? "Attachment")
                }
            }
        }
        .task { token = await model.mediaToken() }
    }
}

/// NoteQuickAdd with useAttachmentDraft: text, and pictures, video or audio uploaded to the connected
/// storage as they're chosen; only finished uploads go with the note.
struct SessionNoteComposer: View {
    let model: SessionDetailModel
    let placeholder: String
    let send: (String, [JSONValue]) -> Void
    @State private var text = ""
    @State private var picks: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var attaching = false
    @State private var uploads: [Upload] = []
    @State private var connections: CachedRead?
    @State private var notice: String?

    struct Upload: Identifiable {
        let id = UUID()
        let name: String
        var progress: Double = 0
        var asset: JSONValue?
        var failure: String?
    }

    private var ready: [JSONValue] { uploads.compactMap(\.asset) }
    private var busy: Bool { uploads.contains { $0.asset == nil && $0.failure == nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !uploads.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(uploads) { upload in
                            HStack(spacing: Metric.spacing("xs")) {
                                if upload.asset != nil { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success) }
                                else if upload.failure != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger) }
                                else { ProgressView(value: upload.progress).frame(width: 30) }
                                Text(upload.name).lineLimit(1)
                                Button { uploads.removeAll { $0.id == upload.id } } label: { Image(systemName: "xmark") }
                                    .buttonStyle(.plain).accessibilityLabel("Remove \(upload.name)")
                            }
                            .font(Metric.font("2xs")).foregroundStyle(Palette.textSecondary)
                            .padding(.horizontal, Metric.spacing("sm")).frame(minHeight: 28)
                            .background(Palette.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                        }
                    }
                }
            }
            if let notice { Text(notice).font(Metric.font("2xs")).foregroundStyle(Palette.danger) }
            HStack(spacing: Metric.spacing("sm")) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .inputFont(14).lineLimit(1...4)
                    .padding(.horizontal, 13).padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ThemeColor("color-border-hover"), lineWidth: 1))
                    .onSubmit(submit)
                    .submitLabel(.send)
                Button(action: submit) {
                    Image(systemName: "square.and.pencil").font(.system(size: 15, weight: .medium))
                        .foregroundStyle(canSend ? Palette.brand : Palette.textMuted)
                        .frame(width: 38, height: 38)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel("Add note")
                // The composer's attach menu: the web's DropdownMenu, with the note templates as its last section.
                Button { attaching.toggle() } label: {
                    Image(systemName: "paperclip").font(.system(size: 16, weight: .semibold)).foregroundStyle(Palette.brand)
                        .frame(width: 38, height: 38)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(BareButtonStyle())
                .disabled(uploads.count >= Media.maxAttachments)
                .accessibilityLabel("Attach pictures, video or audio")
                .fgDropdown(isPresented: $attaching, hug: true, align: .right, margin: SessionNoteRow.menuMargin) {
                    FGDropdownMenu {
                        FGDropdownMenuItem("Photos or videos", first: true) { attaching = false; pickingPhotos = true }
                        FGDropdownMenuItem("Audio or files") { attaching = false; importing = true }
                        ForEach(Self.builtInTemplates, id: \.title) { template in
                            FGDropdownMenuItem("Template: \(template.title)") {
                                attaching = false
                                text = text.isEmpty ? template.body : "\(text)\n\(template.body)"
                            }
                        }
                    }
                }
            }
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $picks, maxSelectionCount: Media.maxAttachments - uploads.count,
                      matching: .any(of: [.images, .videos]))
        .onChange(of: picks) { _, items in
            picks = []
            for item in items { Task { await upload(item) } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio, .image, .movie], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls { Task { await upload(url) } }
        }
        .task {
            let read = model.makeStorageConnections()
            connections = read
            await read.load()
        }
    }

    @State private var pickingPhotos = false

    static let builtInTemplates: [(title: String, body: String)] = [
        ("Session reflection", "What went well:\nWhat to adjust next time:\n"),
        ("Form & cues", "Focus cue:\nFelt like:\n"),
        ("Energy & recovery", "Energy (1-10):\nSoreness / notes:\n"),
    ]

    private var canSend: Bool { (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !ready.isEmpty) && !busy }

    private func submit() {
        guard canSend else { return }
        let content = text, attachments = ready
        text = ""
        uploads = []
        send(content, attachments)
    }

    private func upload(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { notice = "That file couldn't be read."; return }
        let type = item.supportedContentTypes.first
        let ext = type?.preferredFilenameExtension ?? "jpg"
        await upload(data: data, name: "Attachment \(uploads.count + 1).\(ext)", mime: type?.preferredMIMEType ?? "image/jpeg")
    }

    private func upload(_ url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { notice = "That file couldn't be read."; return }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        await upload(data: data, name: url.lastPathComponent, mime: mime)
    }

    private func upload(data: Data, name: String, mime: String) async {
        notice = nil
        let entry = Upload(name: name)
        uploads.append(entry)
        let index = { uploads.firstIndex { $0.id == entry.id } }
        do {
            let asset = try await model.uploadAttachment(name: name, mimeType: mime, data: data, connections: connections?.value) { value in
                if let i = index() { uploads[i].progress = value }
            }
            if let i = index() { uploads[i].asset = asset }
        } catch {
            if let i = index() { uploads[i].failure = error.localizedDescription }
            notice = error.localizedDescription
        }
    }
}
