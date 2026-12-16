import FractalAPI
import FractalDesign
import FractalFeatures
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// NoteCard as session detail shows it (NoteTimeline's `flat`, `minimal`): no box, a rule under it, the set it
/// belongs to and any pin at the top, its time over its text, and "···" in the corner for Edit, Pin or Unpin to
/// next time and Delete. A note carried in from an earlier session says where from and offers only to unpin it.
struct SessionNoteRow: View {
    let model: SessionDetailModel
    let note: JSONValue
    var carried = false
    var past = false
    var contextBadge: String? = nil
    let run: (@escaping () async throws -> Void) -> Void
    @State private var editing = false
    @State private var draft = ""
    @State private var showingOptions = false
    @State private var managingMedia = false
    @FocusState private var focused: Bool

    static let menuMargin: CGFloat = 8 // web: client/src/hooks/useAnchoredPortalPosition.js margin

    /// NoteCard.module.css: .noteCard.flat's padding, .topRow's corner clearance, .optionsBtn on touch.
    private enum Web {
        static let padding: CGFloat = 10
        static let optionsSide: CGFloat = 36
        static let lineHeight: CGFloat = 1.5
        static let menuItemHeight: CGFloat = 33 // web: client/src/components/notes/NoteCard.module.css .optionsMenuItem
        static let menuMinWidth: CGFloat = 215 // web: client/src/components/notes/NoteCard.module.css .optionsMenu
        static let menuShadowOpacity: Double = 0.25 // web: client/src/components/notes/NoteCard.module.css .optionsMenu
        static let menuShadowColor: Color = .black // web: client/src/components/notes/NoteCard.module.css .optionsMenu
        static let menuShadowRadius: CGFloat = 12 // web: client/src/components/notes/NoteCard.module.css .optionsMenu
        static let menuShadowY: CGFloat = 4 // web: client/src/components/notes/NoteCard.module.css .optionsMenu
        static let menuBorderWidth: CGFloat = 1 // web: client/src/components/notes/NoteCard.module.css .optionsMenu
    }

    /// What the note's "···" offers: Edit, Manage/Attach media, Pin or Unpin to next time, Delete (past notes are read-only; carried notes only pin).
    private var options: [(title: String, danger: Bool, action: () -> Void)] {
        if past { return [] }
        let id = note["id"]?.string ?? ""
        var list: [(title: String, danger: Bool, action: () -> Void)] = []
        if !carried && note["review_data"].present == nil {
            list.append(("Edit", false, { draft = note["content"]?.string ?? ""; editing = true; focused = true }))
        }
        if !carried {
            let hasMedia = !(note["attachments"]?.array ?? []).isEmpty
            list.append((hasMedia ? "Manage attachments" : "Attach pictures, video or audio", false, { managingMedia = true }))
        }
        if SessionDetailModel.canCarry(note) {
            let pinned = note["carry_forward"]?.string == "pending"
            let target = note["context_type"]?.string == "session" ? "session" : note["activity_definition_name"]?.string ?? "activity"
            list.append((pinned ? "Unpin from next \(target)" : "Pin to next \(target)", false, {
                run { try await model.setCarryForward(id, on: !pinned); Haptics.tick() }
            }))
        }
        if !carried {
            list.append(("Delete", true, { run { try await model.deleteNote(id); Haptics.destructive() } }))
        }
        return list
    }

    /// The pin beside the menu: where a carried note came from, or what this one is pinned to.
    private var pin: String? {
        if carried {
            let from = SessionNoteRow.date(note["session_date"]?.string ?? note["created_at"]?.string, model.timeZone) ?? "last time"
            return "\(note["carry_forward"]?.string == "delivered" ? "Carried" : "Pinned") from \(from)"
        }
        return SessionDetailModel.carryLabel(note)
    }

    var body: some View {
        let setLabel = contextBadge ?? note["set_index"]?.number.map { "Set #\(Int($0) + 1)" }
        VStack(alignment: .leading, spacing: 0) {
            if setLabel != nil || pin != nil {
                // .topRow (minimal): the set and the pin, clear of the corner's menu.
                HStack(spacing: 10) {
                    if let setLabel { Text(setLabel).font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.textSecondary) }
                    if let pin { PinBadge(label: pin) }
                }
                .padding(.trailing, Metric.spacing("xl"))
                .padding(.bottom, 10)
            }
            // .timeLine: the time, directly over the text (with past session name when from an earlier session).
            HStack(spacing: Metric.spacing("xs")) {
                Text(SessionNoteRow.stamp(note["created_at"]?.string, model.timeZone))
                    .font(Metric.font("2xs")).foregroundStyle(Palette.textSecondary)
                if past, let sessionName = note["session_name"]?.string, !sessionName.isEmpty {
                    FGText("· \(sessionName)", size: .xxs, tone: .muted, weight: .medium)
                }
            }
            .frame(minHeight: 18, alignment: .leading)
            .padding(.bottom, Metric.spacing("xs"))
            if editing {
                editor
            } else if let text = note["content"]?.string, !text.isEmpty {
                Text(text).font(Metric.font("md")).italic(carried).foregroundStyle(Palette.textPrimary)
                    .lineHeight(14, 14 * Web.lineHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, carried || setLabel != nil || pin != nil ? 0 : Metric.spacing("xl"))
            }
            let attachments = note["attachments"]?.array ?? []
            if !attachments.isEmpty { AttachmentStrip(model: model, attachments: attachments).padding(.top, 6) }
        }
        .padding(.vertical, Web.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: 1) }
        .overlay(alignment: .topTrailing) {
            // .optionsWrapper (flat): 8 from the top, at the right edge.
            if !options.isEmpty { optionsButton.padding(.top, 8) }
        }
        .fgModal(isPresented: $managingMedia) {
            NoteAttachmentsSheet(model: model, note: note, run: run, close: { managingMedia = false })
        }
    }

    /// .editArea: the text, then a check to save and a cross to cancel.
    private var editor: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextField("", text: $draft, axis: .vertical)
                .font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                .focused($focused)
                .padding(.vertical, 6).padding(.horizontal, Metric.spacing("sm"))
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(focused ? Palette.brand : Palette.border, lineWidth: 1))
                .accessibilityLabel("Edit note")
            HStack(spacing: 6) {
                editButton(WebIcons.check, label: "Save note") {
                    let updated = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !updated.isEmpty, let id = note["id"]?.string else { return }
                    editing = false
                    run { try await model.updateNote(id, content: updated) }
                }
                editButton(WebIcons.close, label: "Cancel editing") { editing = false }
            }
        }
    }

    private func editButton(_ icon: LineIcon, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FGIcon(icon, size: 14).foregroundStyle(Palette.textSecondary)
                .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, Metric.spacing("sm"))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: Web.menuBorderWidth))
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel(label)
    }

    /// NoteOptionsMenu's "···": the web's DropdownMenu beside it.
    private var optionsButton: some View {
        Button { showingOptions.toggle() } label: {
            Text("···").font(Metric.font("lg")).tracking(1).foregroundStyle(Palette.textMuted)
                .frame(width: Web.optionsSide, height: Web.optionsSide).contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel("Note options")
        .fgDropdown(isPresented: $showingOptions, hug: true, align: .right, margin: SessionNoteRow.menuMargin) {
            // NoteCard.module.css .optionsMenu: flush 33pt items inside a 1pt bordered box (no outer menu padding).
            VStack(alignment: .leading, spacing: .zero) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    Button {
                        showingOptions = false
                        option.action()
                    } label: {
                        FGText(option.title, size: .sm, tone: option.danger ? .danger : .primary)
                            .lineLimit(1)
                            .padding(.horizontal, Metric.spacing("md"))
                            .frame(minWidth: Web.menuMinWidth, maxWidth: .infinity, minHeight: Web.menuItemHeight, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(BareButtonStyle())
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: Web.menuMinWidth, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: Web.menuBorderWidth))
            .shadow(color: Web.menuShadowColor.opacity(Web.menuShadowOpacity), radius: Web.menuShadowRadius, y: Web.menuShadowY)
        }
    }

    /// NoteCard's formatDate: the time today, else "Dec 1 · 1:30 PM".
    static func stamp(_ iso: String?, _ zone: TimeZone) -> String {
        guard let date = iso.flatMap(SessionCardContent.parseDate) else { return "" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "h:mm a"
        let time = formatter.string(from: date)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        if calendar.isDate(date, inSameDayAs: .now) { return time }
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: date)) · \(time)"
    }

    /// formatLiteralDate without the year: "Dec 1".
    static func date(_ iso: String?, _ zone: TimeZone) -> String? {
        guard let date = iso.flatMap(SessionCardContent.parseDate) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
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
    /// In the session's content (an activity's notes), not the side pane.
    var edge = false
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
            // .noteInputRow: the text, then add and attach, along the bottom.
            HStack(alignment: .bottom, spacing: Metric.spacing("sm")) {
                FGTextField(nil, text: $text, placeholder: placeholder, axis: .vertical, rows: 1, minHeight: Composer.inputHeight)
                    .accessibilityLabel("Add a note")
                Button(action: submit) {
                    composerButton(WebIcons.createNote, enabled: canSend)
                }
                .buttonStyle(BareButtonStyle())
                .disabled(!canSend)
                .accessibilityLabel("Add note")
                // AttachMenuButton: from this device, or from cloud storage.
                Button { attaching.toggle() } label: {
                    composerButton(WebIcons.paperclip, enabled: uploads.count < Media.maxAttachments)
                }
                .buttonStyle(BareButtonStyle())
                .disabled(uploads.count >= Media.maxAttachments)
                .accessibilityLabel("Attach pictures, video or audio")
                .fgDropdown(isPresented: $attaching, hug: true, align: .right, margin: SessionNoteRow.menuMargin) {
                    FGDropdownMenu {
                        FGDropdownMenuItem("From this device", detail: destination.map { "Saved to \($0)" }, first: true) {
                            attaching = false
                            choosingSource = true
                        }
                        FGDropdownMenuItem("From cloud storage") { attaching = false; browsingCloud = true }
                    }
                }
            }
        }
        // .noteQuickAdd: a box on the secondary background; in the session's content at phone width, edge to edge,
        // ruled above and below.
        .padding(edge ? Metric.spacing("sm") : Metric.spacing("md"))
        .background(ThemeColor("color-bg-secondary"), in: RoundedRectangle(cornerRadius: edge ? 0 : Metric.radius("md")))
        .overlay {
            if edge {
                VStack { Rectangle().fill(Palette.border).frame(height: 1); Spacer(); Rectangle().fill(Palette.border).frame(height: 1) }
            } else {
                RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: 1)
            }
        }
        .padding(.bottom, 20)
        // A phone browser's file input offers the photo library or files.
        .confirmationDialog("Attach from this device", isPresented: $choosingSource) {
            Button("Photo Library") { pickingPhotos = true }
            Button("Choose File") { importing = true }
        }
        .fgModal(isPresented: $browsingCloud) {
            CloudMediaPicker(rootId: model.rootId) { asset in
                browsingCloud = false
                uploads.append(Upload(name: asset["name"]?.string ?? "Attachment", progress: 1, asset: asset))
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
    @State private var choosingSource = false
    @State private var browsingCloud = false
    @FocusState private var typing: Bool

    /// NoteQuickAdd.module.css: the textarea's padding and the buttons' 38pt square, 6pt corners.
    private enum Composer {
        static let side: CGFloat = 38
        static let inputHeight: CGFloat = 44 // web: client/src/components/sessionDetail/NoteQuickAdd.module.css .noteInput
        static let padV: CGFloat = 10
        static let radius: CGFloat = 6
        static let icon: CGFloat = 20
    }

    /// .noteSubmitBtn: the input's background, the brand's icon; faded and muted while it can't be used.
    private func composerButton(_ icon: LineIcon, enabled: Bool) -> some View {
        FGIcon(icon, size: Composer.icon).foregroundStyle(enabled ? Palette.brand : Palette.textMuted)
            .frame(width: Composer.side, height: Composer.side)
            .background(Palette.input, in: RoundedRectangle(cornerRadius: Composer.radius))
            .overlay(RoundedRectangle(cornerRadius: Composer.radius).strokeBorder(Palette.border, lineWidth: 1))
            .opacity(enabled ? 1 : 0.3)
            .contentShape(Rectangle())
    }

    /// useAttachmentDraft's destinationLabel: the connected storage new files are saved to.
    private var destination: String? { Media.destination(connections?.value).map(Media.label) }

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
        Haptics.add()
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

/// NoteCard's `managingMedia` modal: review or remove existing attachments and add new ones from device or cloud storage.
struct NoteAttachmentsSheet: View {
    let model: SessionDetailModel
    let note: JSONValue
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @State private var items: [JSONValue] = []
    @State private var picks: [PhotosPickerItem] = []
    @State private var pickingPhotos = false
    @State private var importing = false
    @State private var browsingCloud = false
    @State private var connections: CachedRead?
    @State private var notice: String?

    private var noteId: String { note["id"]?.string ?? "" }

    var body: some View {
        WebModal(title: items.isEmpty ? "Attach pictures, video or audio" : "Manage attachments",
                 primary: "Save",
                 onClose: close,
                 primaryAction: {
                     let updated = items
                     close()
                     run { try await model.updateNoteAttachments(noteId, attachments: updated) }
                 }) {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                if let notice {
                    FGText(notice, size: .xs, tone: .danger)
                }
                if items.isEmpty {
                    FGText("No attachments yet.", size: .sm, tone: .muted)
                } else {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            HStack(spacing: Metric.spacing("sm")) {
                                FGText(item["name"]?.string ?? "Attachment \(index + 1)", size: .sm)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Button("Remove") {
                                    items.remove(at: index)
                                }
                                .buttonStyle(.fg(.ghost, size: .sm))
                                .accessibilityLabel("Remove \(item["name"]?.string ?? "attachment")")
                            }
                            .padding(.vertical, Metric.spacing("xs"))
                            .padding(.horizontal, Metric.spacing("sm"))
                            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        }
                    }
                }
                if items.count < Media.maxAttachments {
                    VStack(spacing: Metric.spacing("xs")) {
                        Button("Photo Library") { pickingPhotos = true }
                            .buttonStyle(.fg(.secondary, size: .sm, fullWidth: true))
                        Button("Choose File") { importing = true }
                            .buttonStyle(.fg(.secondary, size: .sm, fullWidth: true))
                        Button("From cloud storage") { browsingCloud = true }
                            .buttonStyle(.fg(.secondary, size: .sm, fullWidth: true))
                    }
                }
            }
        }
        .onAppear { items = note["attachments"]?.array ?? [] }
        .fgModal(isPresented: $browsingCloud) {
            CloudMediaPicker(rootId: model.rootId) { asset in
                browsingCloud = false
                items.append(asset)
            }
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $picks,
                      maxSelectionCount: max(1, Media.maxAttachments - items.count),
                      matching: .any(of: [.images, .videos]))
        .onChange(of: picks) { _, selected in
            picks = []
            for item in selected {
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self) else {
                        notice = "That file couldn't be read."
                        return
                    }
                    let type = item.supportedContentTypes.first
                    let ext = type?.preferredFilenameExtension ?? "jpg"
                    let name = "Attachment \(items.count + 1).\(ext)"
                    let mime = type?.preferredMIMEType ?? "image/jpeg"
                    do {
                        let asset = try await model.uploadAttachment(name: name, mimeType: mime, data: data, connections: connections?.value)
                        items.append(asset)
                    } catch {
                        notice = error.localizedDescription
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio, .image, .movie], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                Task {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard let data = try? Data(contentsOf: url) else {
                        notice = "That file couldn't be read."
                        return
                    }
                    let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                    do {
                        let asset = try await model.uploadAttachment(name: url.lastPathComponent, mimeType: mime, data: data, connections: connections?.value)
                        items.append(asset)
                    } catch {
                        notice = error.localizedDescription
                    }
                }
            }
        }
        .task {
            let read = model.makeStorageConnections()
            connections = read
            await read.load()
        }
    }
}
