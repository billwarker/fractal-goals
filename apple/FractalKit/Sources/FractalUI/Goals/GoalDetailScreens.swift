import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// The goal panel's views besides the goal itself (GoalDetailModalRenderSurface's view states).
enum GoalDetailScreen: Equatable {
    case goal, edit, create, complete, uncomplete, options, move, convert, sequence, delete, review
}

/// GoalCompletionModal / GoalUncompletionModal: when, the completion note, the programs it touches, the
/// sequence's next step, and how the goal completes.
struct GoalCompletionScreen: View {
    let model: GoalDetailModel
    let completing: Bool
    let color: String
    @Binding var note: String
    @Binding var sequenceChoice: Bool
    let sequenceStep: JSONValue?
    @Environment(\.colorScheme) private var scheme

    private enum Web {
        static let attachIconSize: CGFloat = 16 // web: client/src/components/notes/AttachableField.jsx
        static let attachButtonSize: CGFloat = 38 // web: client/src/components/notes/MediaAttachment.module.css .attachButton
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            if completing {
                section("Will be marked as completed:") {
                    infoBox { Image(systemName: "calendar"); Text(Self.webDate(Date(), seconds: true)) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    sectionLabel("Goal Completion Note (optional):")
                    HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                        FGTextField("Goal Completion Note (optional):", text: $note,
                                    placeholder: "Capture what changed, what worked, or what to remember from completing this goal.",
                                    axis: .vertical, rows: 5, size: .bare)
                        Button {} label: {
                            Image(systemName: "paperclip")
                                .font(.system(size: Web.attachIconSize, weight: .medium))
                                .foregroundStyle(Palette.textSecondary)
                                .frame(width: Web.attachButtonSize, height: Web.attachButtonSize)
                                .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Attach pictures, video or audio")
                    }
                    FGText("Paste a YouTube, Instagram, Google Drive, or direct video link on its own line to embed it as evidence.",
                           size: .xs, tone: .muted)
                }
                .padding(.top, Metric.spacing("md"))
            } else if let completedAt = model.goal?["completed_at"]?.string.flatMap(SessionCardContent.parseDate) {
                section("Was completed on:") {
                    infoBox { Image(systemName: "calendar"); Text(Self.webDate(completedAt, seconds: false)) }
                }
            }
            if !completing, let completionNote = model.completionNote {
                section("Goal completion note:") {
                    Text(completionNote["content"]?.string ?? "").font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                }
            }
            section(completing ? "Programs that will log this completion:" : "Programs that will remove this completion:") {
                let programs = model.programsAffected(completing: completing)
                if programs.isEmpty {
                    Text(completing ? "No active programs will log this completion"
                         : "No programs have this completion in their date window")
                        .font(Metric.font("xs")).italic().foregroundStyle(Palette.textMuted)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(programs.enumerated()), id: \.offset) { _, program in
                            let accent = program["color"]?.string.map { ThemeColors.adapt($0, dark: scheme == .dark) } ?? color
                            HStack(spacing: Metric.spacing("sm")) {
                                Image(systemName: "folder").foregroundStyle(Color(hex: accent))
                                Text(program["name"]?.string ?? "").font(Metric.font("sm", weight: .medium))
                                    .foregroundStyle(ColorMix(.hex(accent), 82, "color-text-primary"))
                            }
                            .padding(.vertical, 10).padding(.horizontal, Metric.spacing("md"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(ThemeColor("color-bg-surface"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
                        }
                    }
                }
            }
            if let step = sequenceStep {
                Button { sequenceChoice.toggle() } label: {
                    HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                        PickerCheck(checked: sequenceChoice).scaleEffect(0.8).frame(width: 16, height: 16).padding(.top, Metric.spacing("2xs"))
                        (Text(completing ? "Begin next goal in sequence: " : "Pause next goal in sequence: ")
                            + Text(step["name"]?.string ?? "").bold() + Text(completing ? "" : " again"))
                            .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
                    }
                    .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            section("How this goal completes:") {
                infoBox { Text(model.completionMethod) }
                if model.completesOnItsOwn, completing {
                    Text("If its condition isn’t met yet, this is recorded as a manual override.")
                        .font(Metric.font("xs")).foregroundStyle(Palette.textMuted).padding(.top, 6)
                }
            }
        }
    }

    /// "11/27/2026 at 12:53:05 PM", as toLocaleDateString and toLocaleTimeString write it.
    static func webDate(_ date: Date, seconds: Bool) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = seconds ? "M/d/yyyy 'at' h:mm:ss a" : "M/d/yyyy 'at' hh:mm a"
        return formatter.string(from: date)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
    }

    private func section<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionLabel(label)
            content()
        }
    }

    private func infoBox<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Metric.spacing("sm")) { content() }
            .font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
            .padding(Metric.spacing("md"))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ThemeColor("color-bg-surface"), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: 1))
    }
}

/// GoalOptionsView's list: Copy, Pause/Resume, Move, Sequence, Convert Level, Delete.
struct GoalOptionsScreen: View {
    let model: GoalDetailModel
    let color: String
    let go: (GoalDetailScreen) -> Void
    let run: (@escaping () async throws -> Void) -> Void
    let openCopy: (String) -> Void

    var body: some View {
        let convert = model.convertibleLevels
        let position = GoalDetailModel.field(model.goal, "sequence_position")?.number
        let siblings = model.sequenceCandidates.count - 1
        VStack(spacing: Metric.spacing("md")) {
            option("Copy Goal", "Duplicate the current goal and open the copy in edit mode.", tint: .hex(color)) {
                run { if let id = try await model.copy() { Haptics.add(); openCopy(id) } }
            }
            option(model.paused ? "Resume Goal" : "Pause Goal",
                   model.paused ? "Resume progress and re-enable completion controls."
                       : "Pause progress tracking and block completion until resumed.",
                   tint: .hex(model.paused ? "#16a34a" : "#2563eb")) {
                run { try await model.setPaused(!model.paused); Haptics.action(); go(.goal) }
            }
            option("Move Goal", "Choose any eligible parent from the hierarchy.") { go(.move) }
            option("Sequence", position != nil ? "Step \(Int(position!)) of a sequence. Reorder it or change its steps."
                       : siblings > 0 ? "Order this goal with same-level siblings so each begins when the one before completes."
                       : "No sibling goals at this level to sequence with.",
                   disabled: position == nil && siblings < 1) { go(.sequence) }
            if convert.convertible {
                option("Convert Level", convert.levels.isEmpty ? "No compatible level changes are available for this goal."
                           : "Change the goal level without allowing conversion into the root tier.",
                       disabled: convert.levels.isEmpty) { go(.convert) }
            }
            if model.isRoot {
                FGText("This goal is the fractal itself. To delete it with everything inside, use Delete Fractal on the page that lists your fractals.",
                       size: .xs, tone: .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                option("Delete Goal", "Remove this goal and its descendants.", tint: .hex("#d32f2f")) { go(.delete) }
            }
        }
    }

    private func option(_ title: String, _ description: String, tint: ColorMix.Source? = nil, disabled: Bool = false,
                        action: @escaping () -> Void) -> some View {
        OptionCard(title: title, description: description, tint: tint, action: action).disabled(disabled).opacity(disabled ? 0.55 : 1)
    }
}

/// .optionButton: a title over a description on the card-alt surface, edged in its tint when it has one.
struct OptionCard: View {
    let title: String
    var description: String?
    var tint: ColorMix.Source?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                Text(title).font(Metric.font("sm", weight: .bold))
                    .foregroundStyle(tint.map { AnyShapeStyle(ColorMix($0, 100, "transparent")) } ?? AnyShapeStyle(Palette.textPrimary))
                if let description {
                    Text(description).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary).lineHeight(13, 13 * 1.45)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.vertical, Metric.spacing("md")).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                .strokeBorder(tint.map { AnyShapeStyle(ColorMix($0, 100, "transparent")) } ?? AnyShapeStyle(Palette.border), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// The sub-views' "← Back", heading and hint.
struct OptionsHeading: View {
    let title: String
    let hint: String?
    let back: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            Button(action: back) {
                FGText("← Back", size: .sm, tone: .muted)
                    .padding(.vertical, Metric.spacing("xs"))
                    .padding(.horizontal, Metric.spacing("xs"))
                    .background(Color.clear)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, Metric.spacing("2xs"))
            Text(title).font(Metric.font("base", weight: .bold)).foregroundStyle(Palette.textPrimary)
            if let hint {
                Text(hint).font(Metric.font("xs")).foregroundStyle(Palette.textSecondary).lineHeight(12, 12 * 1.45)
            }
        }
    }
}

/// GoalMoveSubView: search the eligible parents, pick one, confirm.
struct GoalMoveScreen: View {
    let model: GoalDetailModel
    let back: () -> Void
    let run: (@escaping () async throws -> Void) -> Void
    @State private var search = ""
    @State private var parents: [JSONValue]?
    @State private var selected: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let levels = model.levels
        let current = GoalDetailModel.field(model.goal, "parent_id")?.string
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            OptionsHeading(title: "Move Goal", hint: "Choose any eligible parent from the hierarchy.", back: back)
            TextField("Search eligible parents...", text: $search).inputFont(14).inputBox(height: 40)
            if let parents {
                if parents.isEmpty {
                    Text("No eligible parents found.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                }
                ForEach(Array(parents.enumerated()), id: \.offset) { _, parent in
                    let id = parent["id"]?.string ?? ""
                    let chosen = id == selected || id == current
                    Button { if id != current { selected = id } } label: {
                        HStack(spacing: Metric.spacing("sm")) {
                            GoalIcon(shape: levels.icon(for: parent), color: Color(hex: levels.color(for: parent, dark: scheme == .dark)),
                                     secondaryColor: Color(hex: levels.secondaryColor(for: parent, dark: scheme == .dark)),
                                     isSmart: SmartGoals.isSmart(parent), size: 18)
                            Text(parent["name"]?.string ?? "").font(Metric.font("md", weight: .semibold))
                                .foregroundStyle(Palette.textPrimary).underline(chosen)
                            Spacer()
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(id == current)
                }
            } else {
                ProgressView("Loading eligible parents…").font(Metric.font("sm"))
            }
            if let selected {
                Button { run { try await model.move(to: selected); back() } } label: {
                    Text("Confirm Move").font(Metric.font("md", weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 40).background(Palette.brand, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                }
                .buttonStyle(.plain)
                .padding(.top, Metric.spacing("sm"))
            }
        }
        .task(id: search) {
            try? await Task.sleep(for: .milliseconds(search.isEmpty ? 0 : 300))
            parents = (try? await model.eligibleParents(search: search)) ?? parents ?? []
        }
    }
}

/// GoalConvertSubView: an eligible level, then confirm.
struct GoalConvertScreen: View {
    let model: GoalDetailModel
    let back: () -> Void
    let run: (@escaping () async throws -> Void) -> Void
    @State private var pending: JSONValue?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let levels = model.convertibleLevels.levels
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            if let pending {
                OptionsHeading(title: "Confirm Conversion",
                               hint: "This will change the goal's level. Any children will remain at their current levels.") { self.pending = nil }
                levelChip(pending)
                Button { run { try await model.convert(to: pending["id"]?.string ?? ""); back() } } label: {
                    Text("Confirm Convert").font(Metric.font("md", weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color(hex: model.levels.color(for: ["level_id": pending["id"] ?? .null, "type": .string(type(pending))],
                                                                  dark: scheme == .dark)), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                }
                .buttonStyle(.plain)
            } else {
                OptionsHeading(title: "Convert Level", hint: "Compatible levels only. The fractal root tier is excluded.", back: back)
                if levels.isEmpty {
                    Text("No compatible level conversions are available right now.").font(Metric.font("sm")).foregroundStyle(Palette.textMuted)
                }
                ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                    Button { pending = level } label: { levelChip(level) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func type(_ level: JSONValue) -> String { (level["name"]?.string ?? "").replacingOccurrences(of: " ", with: "") }

    private func levelChip(_ level: JSONValue) -> some View {
        let goal: JSONValue = ["type": .string(type(level))]
        let color = model.levels.color(for: goal, dark: scheme == .dark)
        return HStack(spacing: Metric.spacing("sm")) {
            GoalIcon(shape: level["icon"]?.string ?? model.levels.icon(for: goal), color: Color(hex: color),
                     secondaryColor: Color(hex: model.levels.secondaryColor(for: goal, dark: scheme == .dark)), isSmart: false, size: 20)
            Text(level["name"]?.string ?? "").font(Metric.font("md", weight: .semibold)).foregroundStyle(Color(hex: color))
        }
        .padding(.vertical, 10).padding(.horizontal, Metric.spacing("md"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: color), lineWidth: 1))
    }
}

/// GoalDeleteConfirmSubView: danger-tinted confirmation card listing associations to be removed,
/// typed confirmation when it has children, and Delete Goal registered in the modal footer.
struct GoalDeleteScreen: View {
    let model: GoalDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    let closePanel: () -> Void
    @Binding var primary: (label: String, enabled: Bool, action: () -> Void)?
    @State private var typed = ""
    @State private var preview: GoalDeletePreview?
    @State private var previewFailed = false
    @State private var beginNext = true
    @State private var deleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            FGText("Delete goal?", size: .md, weight: .bold).accessibilityAddTraits(.isHeader)
            FGText("“\(model.name)” will be deleted. You can undo this right after.", size: .sm, tone: .secondary)

            if preview == nil {
                if previewFailed {
                    CreateErrorBanner(messages: ["Couldn’t check what this would delete."]) {
                        Button("Try again") { Task { await loadPreview() } }.buttonStyle(.fg(.secondary, size: .sm))
                    }
                } else {
                    FGLoadingState(label: "Checking what this deletes…")
                }
            }

            if let preview {
                if !preview.impact.isEmpty {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        FGText("What goes with it", size: .xs, weight: .bold)
                        ForEach(preview.impact, id: \.self) { FGText("•  \($0)", size: .xs, tone: .secondary) }
                    }
                    .padding(.top, Metric.spacing("sm"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) {
                        Rectangle().fill(ColorMix("color-brand-danger", 24, "color-border")).frame(height: SidePaneWeb.hairline)
                    }
                }
                if let next = preview.nextStep {
                    Button { beginNext.toggle() } label: {
                        HStack(spacing: Metric.spacing("sm")) {
                            PickerCheck(checked: beginNext)
                            (Text("Begin next goal in sequence: ") + Text(next).bold())
                                .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(beginNext ? [.isToggle, .isSelected] : .isToggle)
                }
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    (Text("Type ") + Text("delete").bold() + Text(" to confirm"))
                        .font(Metric.font("xs")).foregroundStyle(Palette.textSecondary)
                        .accessibilityHidden(true)
                    FGTextField("Type delete to confirm", text: $typed, placeholder: "delete", labelHidden: true)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                }
            }
        }
        .padding(Metric.spacing("lg"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ColorMix("color-brand-danger", 7, "color-bg-card-alt"),
                    in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
            .strokeBorder(ColorMix("color-brand-danger", 42, "color-border"), lineWidth: SidePaneWeb.hairline))
        .task { await loadPreview() }
        .onChange(of: typed) { updatePrimary() }
        .onChange(of: beginNext) { updatePrimary() }
        .onChange(of: preview) { updatePrimary() }
        .onDisappear { primary = nil }
    }

    private func loadPreview() async {
        updatePrimary()
        previewFailed = false
        do { preview = try await model.deletePreview() } catch { previewFailed = true }
    }

    /// The footer's button, which waits until the server has said what would go.
    private func updatePrimary() {
        let choice = preview?.nextStep == nil ? nil : beginNext
        primary = (deleting ? "Deleting…" : "Delete Goal", !deleting && preview?.confirms(typed) == true, {
            guard !deleting else { return }
            deleting = true
            updatePrimary()
            run {
                defer { deleting = false; updatePrimary() }
                try await model.delete(beginNext: choice)
                Haptics.destructive()
                closePanel()
            }
        })
    }
}

/// GoalDetailModal.module.css's sequence rules.
enum SequenceWeb {
    static let rowGap: CGFloat = 6 // web: client/src/components/GoalDetailModal.module.css .sequenceSteps / .sequenceAdd
    static let gap: CGFloat = 10 // web: client/src/components/GoalDetailModal.module.css .sequenceStep gap
    static let padX: CGFloat = 10 // web: client/src/components/GoalDetailModal.module.css .sequenceStep padding
    static let handle: CGFloat = 14 // web: client/src/components/GoalDetailModal.module.css .sequenceStep grid
    static let number: CGFloat = 20 // web: client/src/components/GoalDetailModal.module.css .sequenceStepNumber
    static let numberTint: Double = 0.22 // web: client/src/components/GoalDetailModal.module.css .sequenceStepNumber (22% accent)
    static let icon: CGFloat = 20 // web: client/src/components/goals/GoalSequenceSubView.jsx SequenceGoalIcon size
    static let action: CGFloat = 36 // web: client/src/components/GoalDetailModal.module.css .sequenceStepActions > button (pointer: coarse)
    static let doneOpacity: Double = 0.5 // web: client/src/components/GoalDetailModal.module.css .sequenceStep[data-completed]
    static let addDoneOpacity: Double = 0.75 // web: client/src/components/GoalDetailModal.module.css .sequenceAddCard[data-completed]
    static let disabledOpacity: Double = 0.5 // web: client/src/components/GoalDetailModal.module.css .sequenceStepActions button:disabled
    static let dash: [CGFloat] = [4, 3] // web: client/src/components/GoalDetailModal.module.css .sequenceAddCard (dashed)
}

/// SequenceGoalIcon: a sibling's level icon, in the completed colours once done.
struct SequenceGoalIcon: View {
    let goal: JSONValue?
    let levels: GoalLevels
    /// Overrides the goal's own SMART mark (a goal still being created).
    var isSmart: Bool?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let goal = goal ?? [:]
        let done = goal["completed"]?.bool == true
        GoalIcon(shape: levels.icon(for: goal),
                 color: Color(hex: done ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)),
                 secondaryColor: Color(hex: done ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: goal, dark: dark)),
                 isSmart: isSmart ?? SmartGoals.isSmart(goal), size: SequenceWeb.icon)
            .frame(width: SequenceWeb.icon, height: SequenceWeb.icon)
    }
}

/// .sequenceStep: a step's handle, number, level icon, name, status and ↑ ↓ ×; dragged to reorder. Without
/// `move` it only shows a step (.sequencePreviewStep, a sequence that could be joined).
struct SequenceStepRow: View {
    let index: Int
    var count = 0
    let id: String
    let name: String
    let status: String
    let done: Bool
    var current = false
    let accent: String
    let icon: SequenceGoalIcon
    var removable = true
    var move: ((_ from: Int, _ to: Int) -> Void)?
    var indexOf: (String) -> Int? = { _ in nil }
    var remove: () -> Void = {}

    var body: some View {
        let row = HStack(spacing: SequenceWeb.gap) {
            if move != nil {
                FGText("⠿", size: .md, tone: .muted).frame(width: SequenceWeb.handle).accessibilityHidden(true)
            }
            FGText("\(index + 1)", size: .xxs, weight: .bold).monospacedDigit()
                .frame(width: SequenceWeb.number, height: SequenceWeb.number)
                .background(Color(hex: accent).opacity(SequenceWeb.numberTint), in: Circle())
                .accessibilityHidden(true)
            icon.accessibilityHidden(true)
            FGText(name, size: .sm).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Step \(index + 1), \(name), \(status)")
            FGText(status, size: .xxs, tone: .muted).accessibilityHidden(true)
            if let move {
                HStack(spacing: Metric.spacing("2xs")) {
                    FGReorderButtons(labels: ("Move \(name) earlier", "Move \(name) later"), isFirst: index == 0, isLast: index == count - 1) {
                        move(index, index + $0)
                    }
                    action("×", label: "Remove \(name) from the sequence", disabled: !removable) { remove(); Haptics.remove() }
                }
            }
        }
        .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, SequenceWeb.padX)
        .background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
            .strokeBorder(current ? AnyShapeStyle(Color(hex: accent)) : AnyShapeStyle(Palette.border), lineWidth: SidePaneWeb.hairline))
        .opacity(done ? SequenceWeb.doneOpacity : 1)
        if let move {
            row.draggable(id)
                .dropDestination(for: String.self) { dropped, _ in
                    guard let from = dropped.first.flatMap(indexOf), from != index else { return false }
                    move(from, index)
                    Haptics.tick()
                    return true
                }
        } else {
            row
        }
    }

    /// .sequenceStepActions button: a small bordered square, touchable for the row's whole height.
    private func action(_ glyph: String, label: String, disabled: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            FGText(glyph, size: .sm, tone: .secondary)
                .frame(minWidth: SequenceWeb.action, minHeight: SequenceWeb.action)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SidePaneWeb.hairline))
                .padding(.vertical, Metric.spacing("sm"))
                .contentShape(Rectangle())
                .padding(.vertical, -Metric.spacing("sm"))
        }
        .buttonStyle(BareButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? SequenceWeb.disabledOpacity : 1)
        .accessibilityLabel(label)
    }
}

/// .sequenceAddCard: a sibling that could join, dashed, its level icon, name and "+ Add".
struct SequenceAddCard: View {
    let goal: JSONValue
    let levels: GoalLevels
    let add: () -> Void

    var body: some View {
        let done = goal["completed"]?.bool ?? false
        let name = goal["name"]?.string ?? ""
        Button {
            add()
            Haptics.add()
        } label: {
            HStack(spacing: SequenceWeb.gap) {
                SequenceGoalIcon(goal: goal, levels: levels)
                FGText(name, size: .sm).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FGText(done ? "+ Add (done)" : "+ Add", size: .xxs, tone: .muted)
            }
            .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, SequenceWeb.padX)
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: SidePaneWeb.hairline, dash: SequenceWeb.dash)))
            .contentShape(Rectangle())
            .opacity(done ? SequenceWeb.addDoneOpacity : 1)
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel("Add \(name)\(done ? " (completed)" : "")")
    }
}

/// GoalSequenceSubView: order same-level siblings so each begins when the one before completes.
struct GoalSequenceScreen: View {
    let model: GoalDetailModel
    let back: () -> Void
    let run: (@escaping () async throws -> Void) -> Void
    @Binding var primary: (label: String, enabled: Bool, action: () -> Void)?
    @State private var saved: [String] = []
    @State private var draft: [String]?
    @State private var loaded = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let candidates = model.sequenceCandidates
        let byId = Dictionary(candidates.compactMap { goal in goal["id"]?.string.map { ($0, goal) } }, uniquingKeysWith: { first, _ in first })
        let track = GoalDetailModel.field(model.goal, "sequence_track_id")?.string
        let steps = draft ?? saved
        let active = steps.first { !(byId[$0]?["completed"]?.bool ?? false) }
        let unsequenced = candidates.filter { goal in
            GoalDetailModel.field(goal, "sequence_track_id")?.string == nil && !steps.contains(goal["id"]?.string ?? "")
        }
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            OptionsHeading(title: "Sequence", hint: "Each goal begins when the one before it completes. Later goals wait, paused, until then.",
                           back: back)
            // .sequenceSteps: each step a row (handle, number, level icon, name, status, ↑ ↓ ×); drag to reorder.
            VStack(spacing: SequenceWeb.rowGap) {
                ForEach(Array(steps.enumerated()), id: \.element) { index, id in
                    stepRow(index: index, id: id, steps: steps, byId: byId, active: active, track: track)
                }
            }
            if !unsequenced.isEmpty {
                // .sequenceAdd: each sibling a dashed card, its level icon, name and "+ Add".
                VStack(alignment: .leading, spacing: SequenceWeb.rowGap) {
                    FGText("Add a sibling at the same level:", size: .xs, tone: .secondary)
                    ForEach(Array(unsequenced.enumerated()), id: \.offset) { _, goal in
                        addCard(goal, steps: steps, byId: byId)
                    }
                }
            }
            if let track {
                OptionCard(title: "Break entire sequence", tint: "color-brand-danger") {
                    run { try await model.breakSequence(track: track); Haptics.destructive(); back() }
                }
            }
        }
        .task {
            if track != nil, let sequence = await model.loadSequence() {
                saved = (sequence["steps"]?.array ?? []).compactMap { $0["id"]?.string }
            } else {
                saved = [model.goalId]
            }
            loaded = true
        }
        .onChange(of: draft) { updatePrimary(track: track) }
        .onChange(of: saved) { updatePrimary(track: track) }
        .onDisappear { primary = nil }
    }

    /// One step of the sequence, dragged or stepped into place.
    private func stepRow(index: Int, id: String, steps: [String], byId: [String: JSONValue], active: String?, track: String?) -> some View {
        let goal = byId[id]
        let done = goal?["completed"]?.bool ?? false
        return SequenceStepRow(index: index, count: steps.count, id: id, name: goal?["name"]?.string ?? "Goal",
                               status: done ? "Done" : id == active ? "Active" : "Waits", done: done, current: id == model.goalId,
                               accent: accent, icon: SequenceGoalIcon(goal: goal, levels: model.levels),
                               removable: !(track == nil && id == model.goalId),
                               move: { from, to in
                                   var next = steps
                                   next.insert(next.remove(at: from), at: to)
                                   draft = next
                               },
                               indexOf: { steps.firstIndex(of: $0) },
                               remove: { draft = steps.filter { $0 != id } })
    }

    /// A sibling that could join. A done one goes before the first open step.
    private func addCard(_ goal: JSONValue, steps: [String], byId: [String: JSONValue]) -> some View {
        SequenceAddCard(goal: goal, levels: model.levels) {
            guard let id = goal["id"]?.string else { return }
            let firstOpen = goal["completed"]?.bool == true ? steps.firstIndex { !(byId[$0]?["completed"]?.bool ?? false) } : nil
            var next = steps
            if let firstOpen { next.insert(id, at: firstOpen) } else { next.append(id) }
            draft = next
        }
    }

    /// The goal detail's accent (--goal-detail-accent): this goal's level colour.
    private var accent: String { model.levels.color(for: model.goal ?? [:], dark: scheme == .dark) }

    private func updatePrimary(track: String?) {
        let steps = draft ?? saved
        let changed = draft != nil && draft != saved
        if let track {
            primary = (steps.count < 2 ? "Save (ends the sequence)" : "Save sequence", changed && loaded, {
                run { try await model.setSequence(track: track, steps); Haptics.add(); back() }
            })
        } else {
            primary = ("Create sequence", steps.count >= 2 && loaded, {
                run { try await model.createSequence(steps); Haptics.add(); back() }
            })
        }
    }
}

/// CompletionConditionSummary: how the goal completes, its progress toward it, the "already meets
/// this" prompt, and for a goal completed by its children, one icon per child.
struct GoalCompletionSummary: View {
    let model: GoalDetailModel
    let color: String
    let completeNow: () -> Void
    let openGoal: (String) -> Void
    @State private var read: CachedRead?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let progress = read?.value?["goals"]?[model.goalId]
        let children = model.children
        let byChildren = (GoalDetailModel.field(model.goal, "completion_condition")?.string == "children") && !children.isEmpty
        let accent = Color(hex: color)
        // A threshold's progress is the carousel's "Progress toward …" chart; only the prompt stays here.
        let chartShowsProgress = GoalDetailModel.field(model.goal, "completion_condition")?.string == "activity_threshold"
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            if !chartShowsProgress {
            HStack {
                Text("Completion").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Spacer()
                if let source = model.completionSource {
                    Text(source).font(Metric.font("xs")).foregroundStyle(Color(hex: ThemeColors.adapt(color, dark: scheme == .dark,
                                                                                                         minContrast: ThemeColors.textContrast)))
                }
            }
            if byChildren {
                childIcons(children)
            } else {
                (model.conditionName.map { Text($0).bold() + Text(" · ") } ?? Text(""))
                    .font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                    + Text(model.completionHeadline).font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                if model.tracksProgress, let progress {
                    let fraction = model.completed ? 1 : max(0, min(1, progress["progress"]?.number ?? 0))
                    let met = model.completed || progress["met"]?.bool == true
                    let label = model.progressLabel(progress)
                    HStack(spacing: 10) {
                        GeometryReader { box in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Palette.input).overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                                Capsule().fill(met ? accent : accent.opacity(0.75)).frame(width: box.size.width * fraction)
                            }
                        }
                        .frame(height: 8)
                        .accessibilityElement()
                        .accessibilityLabel(label.isEmpty ? "Progress" : "Progress: \(label)")
                        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
                        if !label.isEmpty {
                            Text(label).font(Metric.font("xs")).foregroundStyle(Palette.textMuted).monospacedDigit().lineLimit(1)
                        }
                    }
                }
            }
            }
            if !model.completed && !model.paused && progress?["met"]?.bool == true {
                HStack {
                    Text("Your logged activity already meets this.").font(Metric.font("sm")).foregroundStyle(Palette.textPrimary)
                    Spacer(minLength: 8)
                    Button("Mark complete", action: completeNow)
                        .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        .padding(.horizontal, 10).frame(minHeight: 32)
                        .background(accent.opacity(0.28), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(accent, lineWidth: 1))
                }
                .padding(.vertical, Metric.spacing("sm")).padding(.horizontal, 10)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
            }
        }
        .task {
            guard model.tracksProgress else { return }
            let next = model.makeConditionProgress()
            read = next
            await next.load()
        }
    }

    /// ChildGoalIconRow: a 34pt icon per child in its level's colours (the completed colours once done),
    /// with its step number when sequenced.
    private func childIcons(_ children: [JSONValue]) -> some View {
        let dark = scheme == .dark
        let levels = model.levels
        let done = children.filter { $0["completed"]?.bool == true }.count
        return FlowLayout(spacing: Metric.spacing("sm"), lineSpacing: 8) {
            ForEach(children, id: \.self) { child in
                let completed = child["completed"]?.bool == true
                let step = GoalDetailModel.field(child, "sequence_track_id") != nil
                    ? GoalDetailModel.field(child, "sequence_position")?.number.map { Int($0) } : nil
                let name = child["name"]?.string ?? ""
                Button { if let id = child["id"]?.string { openGoal(id) } } label: {
                    VStack(spacing: Metric.spacing("2xs")) {
                        if let step {
                            Text("\(step)").font(Metric.font(size: 10, weight: .bold)).foregroundStyle(Palette.textSecondary)
                                .frame(minWidth: 16, minHeight: 16)
                                .overlay(Capsule().strokeBorder(Palette.border, lineWidth: 1))
                        }
                        GoalIcon(shape: levels.icon(for: child),
                                 color: Color(hex: completed ? levels.completedColor(dark: dark) : levels.color(for: child, dark: dark)),
                                 secondaryColor: Color(hex: completed ? levels.completedSecondaryColor(dark: dark) : levels.secondaryColor(for: child, dark: dark)),
                                 isSmart: SmartGoals.isSmart(child), size: 34)
                            .frame(width: 34, height: 34)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(step.map { "Step \($0): " } ?? "")\(name)\(completed ? " (complete)" : "")")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Child goals: \(done) of \(children.count) complete")
    }
}

/// GoalReviewPrompt: "Reviews are off… Turn on", or GoalReviewBanner once a review is due.
struct GoalReviewPrompt: View {
    let model: GoalDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    let review: () -> Void

    var body: some View {
        if let missed = model.missedDeadline {
            banner("Deadline missed", "\(missed). Review the goal and decide what’s next.")
        } else if model.reviewsOff {
            HStack(spacing: Metric.spacing("sm")) {
                Text("Reviews are off for this goal.").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                Button("Turn on") { run { try await model.setReviewsOn(true) } }
                    .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand)
                    .frame(minHeight: 44)
            }
        } else if model.reviewDue {
            banner("Review due", "Reviewed \(model.reviewCadence). Look back at the goal and what’s changed.")
        }
    }

    /// GoalReviewBanner.
    private func banner(_ title: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                FGText(title, size: .sm, weight: .bold)
                FGText(text, size: .xs, tone: .secondary)
            }
            Spacer(minLength: 0)
            Button("Review", action: review)
                .buttonStyle(.fg(.primary, size: .sm, minHeight: ProgramsWeb.touchTarget))
                .fixedSize()
        }
        .padding(.vertical, 10).padding(.horizontal, Metric.spacing("md"))
        .background(ColorMix("color-brand-warning", 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(ColorMix("color-brand-warning", 45, "color-border"), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// GoalReviewForm: how the goal is going, and the review's three questions.
struct GoalReviewScreen: View {
    let model: GoalDetailModel
    @Binding var status: String?
    @Binding var answers: [String: String]
    /// Asked by a new review of a missed deadline only.
    @Binding var next: GoalMissedDeadlineChoice.Value?

    var body: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.description.isEmpty ? "No description yet." : model.description)
                    .font(Metric.font("sm")).foregroundStyle(model.description.isEmpty ? Palette.textMuted : Palette.textSecondary)
            }
            if let value = next {
                GoalMissedDeadlineChoice(model: model, value: Binding(get: { next ?? value }, set: { next = $0 }))
            }
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                Text("How is this goal going?").font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                HStack(spacing: 6) {
                    ForEach(GoalReview.statuses, id: \.value) { option in
                        let on = status == option.value
                        Button { status = on ? nil : option.value } label: {
                            Text(option.label).font(Metric.font("sm", weight: .medium))
                                .foregroundStyle(on ? ThemeColor("color-text-inverse") : Palette.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(on ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.card), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(on ? Palette.brand : Palette.border, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            ForEach(GoalReview.prompts, id: \.key) { prompt in
                VStack(alignment: .leading, spacing: 6) {
                    Text(prompt.label).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    TextField("", text: Binding(get: { answers[prompt.key] ?? "" }, set: { answers[prompt.key] = String($0.prefix(2000)) }),
                              axis: .vertical)
                        .inputFont(13).lineLimit(3...8)
                        .padding(10)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Palette.border, lineWidth: 1))
                        .accessibilityLabel(prompt.label)
                }
            }
        }
    }
}
