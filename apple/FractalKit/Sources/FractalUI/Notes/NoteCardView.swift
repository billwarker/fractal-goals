import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// components/notes/NoteCard.jsx in the feed's timeline form at phone width: the heading and the
/// note's kind, its context, its time, then its text; "···" for edit, pin to next time and delete.
struct NoteCardView: View {
    let content: NoteCardContent
    let model: NotesModel
    @Binding var path: [Route]
    /// A rule under every note but the last of its run.
    let separator: Bool
    @State private var editing = false
    @State private var draft = ""
    @State private var deleting = false
    @FocusState private var focused: Bool
    @Environment(AppModel.self) private var app

    private var note: JSONValue { content.note }

    var body: some View {
        Group {
            if deleting {
                Text("Deleting…").font(Metric.font("md")).italic().foregroundStyle(Palette.textMuted)
                    .padding(.vertical, 10).opacity(0.5)
            } else {
                card
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasTopRow {
                VStack(alignment: .leading, spacing: 7) {
                    VStack(alignment: .leading, spacing: 6) {
                        heading.frame(minHeight: 18, alignment: .leading)
                        if !content.badges.isEmpty { badges }
                    }
                    // .headerActions keeps its row (1 pt of padding) even when it has nothing to show.
                    FlowLayout(spacing: 5, lineSpacing: 5) {
                        if let type = content.typeLabel {
                            Text(type).font(Metric.font(size: 10)).foregroundStyle(Palette.textSecondary).lineHeight(10, 15.5)
                        }
                        if let pin = content.pin { PinBadge(label: pin) }
                    }
                    .padding(.top, 1)
                }
                .padding(.bottom, Metric.spacing("xs"))
            }
            NoteContextLineView(content: content, path: $path)
            Text(model.time(note))
                .font(Metric.font(size: 10)).foregroundStyle(Palette.textSecondary)
                .frame(minHeight: 18, alignment: .leading)
                .padding(.bottom, Metric.spacing("xs"))
            if editing { editor } else { text }
        }
        .padding(.top, 13)
        .padding(.bottom, 15)
        .padding(.trailing, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) { menu.padding(.top, 13).padding(.trailing, 6) }
        .overlay(alignment: .bottom) {
            if separator { Rectangle().fill(ColorMix("color-border", 72, "transparent")).frame(height: 1) }
        }
    }

    /// A note without a heading of its own (in an activity group) starts at its time.
    private var hasTopRow: Bool {
        content.heading != .none || content.typeLabel != nil || content.pin != nil || !content.badges.isEmpty
    }

    @ViewBuilder private var heading: some View {
        switch content.heading {
        case .goal(let name, let prefix, let status):
            FlowLayout(spacing: 6, lineSpacing: 4) {
                if let prefix { Text("\(prefix):").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary) }
                Button {
                    if let goal = note["goal_id"]?.string { path.append(.page("/\(model.rootId)/goals?goal=\(goal)")) }
                } label: {
                    Text(name).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        .multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)
                if let status { ReviewStatusBadge(status: status) }
            }
        case .sessionBadge(let name, let color):
            FeedTemplateBadge(name: name, color: color ?? SessionTime.defaultTemplateColor)
        case .program(let name, let color, let date, let dateColor, let programId):
            ProgramHeading(name: name, color: color, date: date, dateColor: dateColor) {
                if let programId { path.append(.page("/\(model.rootId)/programs/\(programId)")) }
            }
        case .text(let label):
            Text(label).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary).lineLimit(1)
        case .none:
            EmptyView()
        }
    }

    private var badges: some View {
        FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: 4) {
            ForEach(Array(content.badges.enumerated()), id: \.offset) { _, badge in
                switch badge {
                case .text(let label):
                    Text(label).font(Metric.font(size: 10)).foregroundStyle(Palette.textSecondary).lineLimit(1)
                        .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, 7)
                        .frame(maxWidth: 180)
                        .fixedSize()
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 10))
                case .session(let name, let color):
                    FeedTemplateBadge(name: name, color: color ?? SessionTime.defaultTemplateColor)
                }
            }
        }
    }

    @ViewBuilder private var text: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let review = content.review {
                ReviewBody(review: review)
            } else {
                NoteMarkdown(text: note["content"]?.string ?? "")
                    .italic(note["isCarried"]?.bool == true)
            }
            let attachments = note["attachments"]?.array ?? []
            MediaAttachmentsView(app: app, rootId: model.rootId, attachments: attachments,
                                 textForEmbeds: note["content"]?.string ?? "")
        }
    }

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 6) {
            TextField("", text: $draft, axis: .vertical)
                .inputFont(14)
                .foregroundStyle(Palette.textPrimary)
                .focused($focused)
                .padding(.vertical, 6)
                .padding(.horizontal, Metric.spacing("sm"))
                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(focused ? Palette.brand : Palette.border, lineWidth: 1))
                .onSubmit(save)
            HStack(spacing: 6) {
                editButton(systemImage: "checkmark", label: "Save note", action: save)
                editButton(systemImage: "xmark", label: "Cancel editing") { editing = false }
            }
        }
    }

    private func editButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.textSecondary)
                .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, 9)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func save() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        editing = false
        Task { try? await model.save(note, content: text) }
    }

    /// NoteOptionsMenu: the actions this note allows.
    private var menu: some View {
        Menu {
            if content.canEdit {
                Button("Edit") {
                    draft = note["content"]?.string ?? ""
                    editing = true
                    focused = true
                }
            } else if let goal = note["goal_id"]?.string {
                // A guided review is edited in its goal's review form.
                let reviewQuery = note["id"]?.string.map { "&review=\($0)" } ?? ""
                Button("Edit") { path.append(.page("/\(model.rootId)/goals?goal=\(goal)\(reviewQuery)")) }
            }
            if let carry = content.carryAction {
                Button(carry) {
                    Task {
                        if (try? await model.setCarryForward(note, on: note["carry_forward"]?.string != "pending")) != nil {
                            Haptics.tick()
                        }
                    }
                }
            }
            Button("Delete", role: .destructive) {
                deleting = true
                Task {
                    do {
                        try await model.delete(note)
                        Haptics.destructive()
                    } catch { deleting = false }
                }
            }
        } label: {
            Text("···").font(Metric.font("lg")).tracking(1).foregroundStyle(Palette.textMuted).opacity(0.72)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Note options")
    }
}

/// NoteContextLine: a goal note's path, a grouped note's set values, the link to where it was written,
/// and the activity's recorded values.
struct NoteContextLineView: View {
    let content: NoteCardContent
    @Binding var path: [Route]

    var body: some View {
        let line = content.goalPath != nil || content.setValues != nil || content.link != nil
        let activity = !content.instanceSets.isEmpty || content.instanceValues != nil
        if line || activity {
            VStack(alignment: .leading, spacing: 6) {
                if line {
                    FlowLayout(spacing: Metric.spacing("md"), lineSpacing: 4, alignment: .bottom) {
                        if let goalPath = content.goalPath {
                            Text(goalPath).font(Metric.font("xs")).foregroundStyle(Palette.textMuted).lineHeight(12, 18.6)
                        }
                        if let values = content.setValues {
                            Text(values).font(Metric.font("xs", weight: .semibold).monospacedDigit()).foregroundStyle(Palette.textSecondary)
                        }
                        if let link = content.link {
                            Button { path.append(.page(link.path)) } label: {
                                Text(link.label).font(Metric.font("xs", weight: .semibold)).underline()
                                    .foregroundStyle(Palette.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if activity {
                    VStack(alignment: .leading, spacing: 6) {
                        if !content.instanceSets.isEmpty {
                            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                ForEach(Array(content.instanceSets.enumerated()), id: \.offset) { _, set in
                                    HStack(spacing: 10) {
                                        Text(set.label).foregroundStyle(Palette.textMuted).frame(minWidth: 44, alignment: .leading)
                                        Text(set.values).foregroundStyle(set.current ? Palette.textPrimary : Palette.textSecondary)
                                    }
                                    .fontWeight(set.current ? .semibold : .regular)
                                    .padding(.vertical, Metric.spacing("2xs")).padding(.horizontal, 6)
                                    .background(set.current ? AnyShapeStyle(ColorMix("color-brand-primary", 14, "transparent")) : AnyShapeStyle(.clear),
                                                in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                }
                            }
                            .font(Metric.font("xs").monospacedDigit())
                        } else if let values = content.instanceValues {
                            Text(values).font(Metric.font("xs", weight: .semibold).monospacedDigit()).foregroundStyle(Palette.textSecondary)
                        }
                        if let plan = content.planNote {
                            Text("Plan: \(plan)").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                        }
                    }
                    .padding(.vertical, 9)
                    .padding(.horizontal, 11)
                    .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
            }
            .padding(.bottom, 6)
        }
    }
}

/// PinBadge: a pin and what the note is pinned to, on the brand's soft tint.
struct PinBadge: View {
    let label: String

    var body: some View {
        HStack(spacing: Metric.spacing("xs")) {
            PinIcon().stroke(Palette.brand, style: StrokeStyle(lineWidth: 2.25 / 2, lineCap: .round, lineJoin: .round))
                .frame(width: 12, height: 12)
            Text(label).font(Metric.font("2xs", weight: .semibold)).foregroundStyle(Palette.brand).lineLimit(1)
        }
        .frame(minHeight: 18)
        .padding(.vertical, 1)
        .padding(.leading, 6)
        .padding(.trailing, Metric.spacing("sm"))
        .background(ColorMix("color-brand-primary", 14, "transparent"), in: Capsule())
    }
}

/// A program note's heading, leading to its program: the name in its colour, a date in its block's.
struct ProgramHeading: View {
    let name: String
    let color: String?
    let date: String?
    let dateColor: String?
    let open: () -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let tint = { (hex: String?) -> Color in
            hex.map { Color(hex: ThemeColors.adapt($0, dark: dark, minContrast: ThemeColors.textContrast)) }
                ?? Palette.textPrimary.color(dark: dark)
        }
        Button(action: open) {
            (Text(name).foregroundStyle(tint(color))
                + Text(date.map { _ in " · " } ?? "").foregroundStyle(Palette.textPrimary.color(dark: dark))
                + Text(date ?? "").foregroundStyle(tint(dateColor)))
                .font(Metric.font("sm", weight: .semibold))
                .lineLimit(1)
        }
        .buttonStyle(.plain)
    }
}

/// ReviewStatusBadge: "On track", "At risk" or "Off track" on a tint of its colour.
struct ReviewStatusBadge: View {
    let status: String

    var body: some View {
        if let label = GoalReview.statuses.first(where: { $0.value == status })?.label {
            let token = status == "on_track" ? "color-brand-success" : status == "at_risk" ? "color-brand-warning" : "color-brand-danger"
            Text(label).font(Metric.font("2xs", weight: .bold)).foregroundStyle(ThemeColor(token))
                .padding(.vertical, 1).padding(.horizontal, Metric.spacing("sm"))
                .background(ColorMix(.token(token), 14, "transparent"), in: Capsule())
        }
    }
}

/// ReviewNoteBody: a guided review's answers, never its derived text.
struct ReviewBody: View {
    let review: JSONValue

    var body: some View {
        let answers = GoalReview.prompts.filter { !(review[$0.key]?.string ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        VStack(alignment: .leading, spacing: 6) {
            ForEach(answers, id: \.key) { prompt in
                VStack(alignment: .leading, spacing: 0) {
                    Text(prompt.heading).font(Metric.font("2xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                    Text(review[prompt.key]?.string ?? "").font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                        .lineHeight(13, 13 * 1.45)
                }
            }
        }
    }
}

/// MarkdownNoteContent: paragraphs half a line apart, line breaks kept, inline markdown, headings bold.
struct NoteMarkdown: View {
    let text: String

    var body: some View {
        let blocks = text.split(separator: /\n[ \t]*\n/).map(String.init)
            .map { $0.trimmingCharacters(in: .newlines) }.filter { !$0.isEmpty }
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                if let match = block.firstMatch(of: /^(#{1,6})\s+(.*)$/) {
                    Text(Self.inline(String(match.2)))
                        .font(Metric.font(size: match.1.count == 1 ? 16.1 : match.1.count == 2 ? 14.7 : 14, weight: .bold))
                        .foregroundStyle(Palette.textPrimary)
                } else {
                    Text(Self.inline(block))
                        .font(Metric.font("md"))
                        .foregroundStyle(Palette.textPrimary)
                        .lineHeight(14, 21)
                        .tint(Palette.brand)
                }
            }
        }
        .textSelection(.enabled)
    }

    static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

// MARK: The feed's icons, from their 24-unit SVGs (AnalyticsIcons.jsx, AppIcons.jsx)

struct SVGIcon: Shape {
    let paths: [String]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for data in paths { path.addPath(SVGPath.parse(data)) }
        let scale = min(rect.width, rect.height) / 24
        return path.applying(CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: rect.minX / scale, y: rect.minY / scale))
    }
}

func TimerIcon() -> SVGIcon {
    SVGIcon(paths: ["M9 2.75h6", "M12 7.5v5l3.1 2.1", "M17.5 5.8 19 4.3",
                    "M12 21.25a8.25 8.25 0 1 0 0-16.5 8.25 8.25 0 0 0 0 16.5Z"])
}

func LightningIcon() -> SVGIcon { SVGIcon(paths: ["M13.2 2.8 4.8 13.1h6.1l-1.2 8.1 9.5-11.7h-6.4l.4-6.7Z"]) }

func CalendarIcon() -> SVGIcon {
    SVGIcon(paths: ["M7 5h10a3 3 0 0 1 3 3v9a3 3 0 0 1-3 3H7a3 3 0 0 1-3-3V8a3 3 0 0 1 3-3Z", "M8 3.5v3", "M16 3.5v3",
                    "M4 9h16", "M8 13h2", "M14 13h2", "M8 17h2"])
}

func PinIcon() -> SVGIcon { SVGIcon(paths: ["m14.5 4.5 5 5-3 3 1 3-2 2-4-4-5.5 5.5", "m9 6 9 9"]) }
