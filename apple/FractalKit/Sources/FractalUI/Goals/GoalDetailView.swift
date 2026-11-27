import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// components/GoalDetailModal.jsx at phone width: a full panel under the app header, edged in the goal's
/// colour — the header (icon, name, SMART, status, dates) and its tabs, the tab's content, and the
/// footer's Edit, Options and "+ Add …".
struct GoalDetailView: View {
    @State var model: GoalDetailModel
    let activeLineage: Set<String>?
    @Binding var path: [Route]
    let close: () -> Void
    @State private var editing = false
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }

    var body: some View {
        let goal = model.goal ?? [:]
        let levels = model.levels
        let color = model.completed ? levels.completedColor(dark: dark) : levels.color(for: goal, dark: dark)
        VStack(spacing: 0) {
            // .modalContent's top border in the goal's colour.
            Rectangle().fill(Color(hex: color)).frame(height: 4)
            if editing {
                GoalEditForm(model: model, color: color, close: { editing = false })
            } else {
                header(goal: goal, color: color)
                ScrollView {
                    content(color: color)
                        .padding(.top, 8)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(Palette.appBackground)
                if model.tab == .notes { composer } else { footer(color: color) }
            }
        }
        .background(ThemeColor("color-bg-surface"))
        .task { await model.observe() }
    }

    // MARK: The header (GoalHeader.jsx)

    private func header(goal: JSONValue, color: String) -> some View {
        let levels = model.levels
        let text = Color(hex: ThemeColors.adapt(color, dark: dark, minContrast: ThemeColors.textContrast))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                GoalIcon(shape: levels.icon(for: goal), color: Color(hex: color),
                         secondaryColor: Color(hex: model.completed ? levels.completedSecondaryColor(dark: dark)
                                                : levels.secondaryColor(for: goal, dark: dark)),
                         isSmart: model.isSmart, size: 28)
                    .frame(width: 28, height: 28)
                Text(model.name).font(Metric.font(size: 22, weight: .bold)).foregroundStyle(text)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(action: close) {
                    SessionCardView.CloseMark().stroke(Palette.textSecondary, style: StrokeStyle(lineWidth: 2.4 * 20 / 24, lineCap: .round))
                        .frame(width: 20, height: 20).frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            metaRail(color: color, text: text)
            tabs.padding(.top, 4)
        }
        .padding(.top, 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .background(ThemeColor("color-bg-surface"))
    }

    /// The badges and dates, panning sideways on phones.
    private func metaRail(color: String, text: Color) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                smartBadge(color: color)
                statusBadge
                HStack(spacing: 16) {
                    ForEach(model.dates, id: \.label) { row in
                        HStack(spacing: 6) {
                            Text(row.label.uppercased()).font(Metric.font(size: 10, weight: .bold)).tracking(0.5).foregroundStyle(text)
                            Text(row.value).font(Metric.font(size: 12, weight: .medium)).foregroundStyle(Palette.textSecondary)
                        }
                        .fixedSize()
                    }
                }
            }
            .frame(minWidth: 358)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Goal status and dates")
    }

    /// SmartBadge: S M A R T, each met letter in the goal's colour, the border too once all are met.
    private func smartBadge(color: String) -> some View {
        let letters = model.smart
        let all = letters.allSatisfy(\.met)
        return HStack(spacing: 1) {
            ForEach(letters, id: \.letter) { item in
                Text(item.letter).foregroundStyle(item.met ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.textSecondary))
            }
        }
        .font(Metric.font(size: 12, weight: .bold)).tracking(0.5)
        .frame(width: 76, height: 19)
        .background(ColorMix("color-bg-card", 72, "transparent"), in: Capsule())
        .overlay(Capsule().strokeBorder(all ? AnyShapeStyle(Color(hex: color)) : AnyShapeStyle(Palette.border), lineWidth: 1))
        .accessibilityLabel("SMART: \(letters.filter(\.met).map(\.letter).joined())")
    }

    private var statusBadge: some View {
        let status = model.status(activeLineage: activeLineage)
        let (label, border, fill, text): (String, ColorMix, ColorMix, ThemeColor) = switch status {
        case "paused": ("Paused", ColorMix("color-brand-primary", 62, "color-border"), ColorMix("color-brand-primary", 14, "transparent"),
                        Palette.brand)
        case "inactive": ("Inactive", ColorMix("color-border", 100, "transparent"), ColorMix("color-bg-card", 72, "transparent"),
                          Palette.textSecondary)
        default: ("Active", ColorMix("color-brand-success", 62, "color-border"), ColorMix("color-brand-success", 10, "transparent"),
                  Palette.textPrimary)
        }
        return Text(label).font(Metric.font(size: 12, weight: .bold)).foregroundStyle(text)
            .frame(width: 76, height: 19)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
    }

    /// ViewToggleTabs: the four tabs on a track, the chosen one raised.
    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(GoalDetailModel.Tab.allCases, id: \.self) { tab in
                let active = model.tab == tab
                Button {
                    switch tab {
                    // Not native yet (apple/PARITY.md): these open the goal on the web.
                    case .timeline, .activities: path.append(.web("/\(model.rootId)/goals?goal=\(model.goalId)"))
                    default: model.tab = tab
                    }
                } label: {
                    Text(tab.rawValue).font(Metric.font(size: 13, weight: .semibold))
                        .foregroundStyle(active ? Palette.textPrimary : Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(active ? AnyShapeStyle(Palette.card) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 4))
                        .shadow(color: active ? .black.opacity(0.16) : .clear, radius: 1)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(ThemeColor("color-toggle-track"), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(ThemeColor("color-toggle-track-border"), lineWidth: 1))
    }

    // MARK: The tabs

    @ViewBuilder private func content(color: String) -> some View {
        switch model.tab {
        case .notes: notesTab
        default: details(color: color)
        }
    }

    /// GoalViewMode: the description, programs, analytics and how the goal completes.
    private func details(color: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                label("Description")
                if model.description.isEmpty {
                    Text("No description").italic().foregroundStyle(Palette.textMuted)
                        .font(Metric.font(size: 13))
                } else {
                    Text(model.description).font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary).lineHeight(13, 18.2)
                        .textSelection(.enabled)
                }
            }
            if !model.associatedPrograms.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    label("Associated Programs")
                    ForEach(Array(model.associatedPrograms.enumerated()), id: \.offset) { _, program in
                        Button {
                            if let id = program["id"]?.string { path.append(.web("/\(model.rootId)/programs/\(id)")) }
                        } label: {
                            Label(program["name"]?.string ?? "", systemImage: "folder")
                                .font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    label("Analytics")
                    Button("+ Add chart") { path.append(.web("/\(model.rootId)/goals?goal=\(model.goalId)")) }
                        .font(Metric.font(size: 12, weight: .medium)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                }
                Text("Track this goal with a saved analytics chart.").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
            }
            VStack(alignment: .leading, spacing: 8) {
                label("Completion")
                Text(model.completionHeadline).font(Metric.font(size: 13)).foregroundStyle(Palette.textPrimary).lineHeight(13, 20.15)
            }
        }
        .padding(.top, 0)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(Metric.font(size: 12, weight: .bold)).foregroundStyle(Palette.textPrimary).lineHeight(12, 18.6)
    }

    /// GoalNotesView: which notes to include, then the goal's notes on the timeline.
    private var notesTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            FlowLayout(spacing: 16, lineSpacing: 14) {
                toggle("Goal Notes", \.includeGoalNotes)
                toggle("Activity Instance Notes", \.includeActivityNotes)
                toggle("Include Children Data", \.includeDescendants)
            }
            NoteTimelineList(model: model.notes, path: $path, empty: "No notes on this goal yet.")
                .padding(.leading, -16)
        }
    }

    private func toggle(_ title: String, _ key: WritableKeyPath<GoalNoteScope, Bool>) -> some View {
        let on = model.notes.goalScope?[keyPath: key] ?? false
        return Button {
            model.notes.goalScope?[keyPath: key].toggle()
        } label: {
            HStack(spacing: 8) {
                PickerCheck(checked: on).scaleEffect(0.8).frame(width: 16, height: 16)
                Text(title).font(Metric.font(size: 14)).foregroundStyle(on ? Palette.textPrimary : Palette.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The Notes tab's footer: a note on the goal, sent with Return.
    private var composer: some View {
        GoalNoteComposer { try await model.notes.addGoalNote($0) }
            .padding(16)
            .background(ThemeColor("color-bg-sidebar"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    // MARK: The footer (GoalDetailModalFooter.jsx)

    private func footer(color: String) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                footerButton("Edit", color: color) { editing = true }
                // Not native yet (apple/PARITY.md): completion, pausing, sequences and deletion are on the web.
                footerButton("Options", color: color) { path.append(.web("/\(model.rootId)/goals?goal=\(model.goalId)")) }
                if let child = model.childTypeName, !model.completed {
                    footerButton("+ Add \(child)", color: color) { path.append(.web("/\(model.rootId)/goals?goal=\(model.goalId)")) }
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }

    private func footerButton(_ title: String, color: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font(size: 13, weight: .heavy)).foregroundStyle(Palette.textPrimary).lineLimit(1)
                .padding(.horizontal, 15)
                .frame(minWidth: 134, minHeight: 44)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: color), lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// GoalEditForm's name, description and due date, saved with Save; queued, so it works offline.
struct GoalEditForm: View {
    let model: GoalDetailModel
    let color: String
    let close: () -> Void
    @State private var name = ""
    @State private var description = ""
    @State private var hasDeadline = false
    @State private var deadline = Date()
    @State private var saving = false
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Edit \(model.name)").font(Metric.font(size: 18, weight: .bold)).foregroundStyle(Palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    field("Name") {
                        TextField("Name", text: $name).inputFont(15).fontWeight(.bold).inputBox(height: 40)
                    }
                    field("Description") {
                        TextField("What does this goal mean?", text: $description, axis: .vertical)
                            .inputFont(13).lineLimit(3...10).padding(.vertical, 8).inputBox()
                    }
                    field("Due date") {
                        HStack {
                            if hasDeadline {
                                DatePicker("Due date", selection: $deadline, displayedComponents: .date)
                                    .labelsHidden()
                                    .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                                Spacer()
                                Button("Clear") { hasDeadline = false }
                                    .font(Metric.font(size: 13, weight: .semibold)).foregroundStyle(Palette.brand)
                            } else {
                                Button("+ Add a due date") { hasDeadline = true }
                                    .font(Metric.font(size: 13, weight: .semibold)).foregroundStyle(Palette.brand)
                            }
                        }
                    }
                    if let failure { Text(failure).font(Metric.font(size: 12)).foregroundStyle(Palette.danger) }
                }
                .padding(16)
            }
            HStack(spacing: 8) {
                button("Cancel", primary: false, action: close)
                button("Save", primary: true, action: save)
                    .disabled(saving || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(ThemeColor("color-bg-sidebar"))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
        }
        .onAppear {
            name = model.name
            description = model.description
            if let day = model.deadline?.prefix(10), let date = CalendarHeatmapView.date(String(day)) {
                hasDeadline = true
                deadline = date
            }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(Metric.font(size: 12, weight: .bold)).foregroundStyle(Palette.textPrimary)
            content()
        }
    }

    private func button(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font(size: 13, weight: .heavy))
                .foregroundStyle(Palette.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(primary ? AnyShapeStyle(ColorMix(.hex(color), 16, "transparent")) : AnyShapeStyle(.clear),
                            in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: color), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func save() {
        saving = true
        Task {
            do {
                try await model.save(name: name, description: description,
                                     deadline: hasDeadline ? CalendarHeatmapView.format(deadline) : nil)
                close()
            } catch {
                failure = (error as? APIError)?.message ?? "The goal could not be saved. Try again."
            }
            saving = false
        }
    }
}

/// NoteComposer in the goal panel's footer: "Add a goal note...", sent with Return.
struct GoalNoteComposer: View {
    let submit: (String) async throws -> Void
    @State private var text = ""
    @State private var sending = false

    var body: some View {
        TextField("Add a goal note...", text: $text, axis: .vertical)
            .inputFont(16)
            .lineLimit(1...6)
            .submitLabel(.send)
            .onSubmit(send)
            .padding(.vertical, 10)
            .inputBox(height: 44)
            .disabled(sending)
            .padding(12)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border, lineWidth: 1))
    }

    private func send() {
        let content = text
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        sending = true
        Task {
            do {
                try await submit(content)
                text = ""
            } catch {}
            sending = false
        }
    }
}
