import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// Day inspector drawer: centered date + block header with Collapse, occurrence cards with status popover,
/// completion counts, credited sessions, View/Edit plan link, schedule actions, and a docked quick-note composer.
/// @web programs/ProgramDayPane
struct ProgramDayPane: View {
    let model: ProgramCalendarModel
    let date: String
    @Binding var path: [Route]
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @State private var detail: CachedRead?
    @State private var moving: String?
    @State private var moveTo = ""
    @State private var confirmingRemove: String?
    @State private var showingStatusPopover = false
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var app

    private var programId: String? { model.program(on: date)?["id"]?.string }

    var body: some View {
        let status = model.status(on: date)
        let days = model.programDays(on: date)
        let manual = days.compactMap { $0["manual_status"]?.string }.first
        let info = detail?.value?["detail"]
        let blockName = model.block(on: date)?["name"]?.string

        VStack(spacing: ProgramsWeb.none) {
            ZStack {
                VStack(spacing: Metric.spacing("2xs")) {
                    FGText(model.longDate(date), size: .lg, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(ProgramsWeb.dayTitleMinScale)
                        .accessibilityAddTraits(.isHeader)
                    if let blockName, !blockName.isEmpty {
                        FGText(blockName, size: .xs, tone: .muted, weight: .semibold)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, Metric.spacing("md"))
                .padding(.trailing, ProgramsWeb.collapseClearance)
                HStack {
                    Spacer()
                    Button(action: close) {
                        FGText("Collapse", size: .xs, weight: .medium)
                            .padding(.horizontal, ProgramsWeb.navPadding)
                            .frame(minHeight: ProgramsWeb.touchTarget)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(BareButtonStyle())
                    .accessibilityLabel("Collapse")
                }
            }
            .padding(Metric.spacing("lg"))
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                    if let programId {
                        dayContent(programId: programId, info: info, status: status, manual: manual)
                        ProgramDayGoalCards(model: model, date: date, path: $path)
                        existingNotes(info: info)
                    } else {
                        FGText("No program runs on this day.", size: .sm, tone: .muted)
                        completedFromFeed
                        ProgramDayGoalCards(model: model, date: date, path: $path)
                    }
                }
                .padding(EdgeInsets(
                    top: Metric.spacing("lg") + ProgramsWeb.bodyTopPadExtra,
                    leading: Metric.spacing("lg"),
                    bottom: Metric.spacing("xl") + Metric.spacing("xs"),
                    trailing: Metric.spacing("lg")
                ))
            }

            if let programId {
                noteComposerFooter(programId: programId)
            }
        }
        .task(id: date) { await reload() }
    }

    /// ProgramDayStatusMenu's dropdown: the day's status, then a button for each status.
    private func dayStatusMenu(manual: String?, occurrences: Int) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            // `<strong>` at 13pt (the 700 renders as DM Sans 600), and the dropdown's own line heights: 1.55
            // for the title, 1.4 for its notes.
            Text("Day status").font(Metric.font("sm", weight: .semibold))
                .lineHeight(ProgramsWeb.dropdownLineHeightSm, ProgramsWeb.dropdownLineHeightSm * ProgramsWeb.lineHeightLoose)
                .foregroundStyle(Palette.textPrimary)
            Text(manual.map { "Manual \($0)" } ?? "Automatic from completed sessions").font(Metric.font("xs"))
                .lineHeight(ProgramsWeb.dropdownLineHeightXs, ProgramsWeb.dropdownLineHeightXs * ProgramsWeb.lineHeightSnug)
                .foregroundStyle(Palette.textSecondary)
            if occurrences > 1 {
                FGText("This status applies to every scheduled definition on this date.", size: .xs, tone: .secondary)
            }
            statusOption("Mark complete", mark: .complete, pressed: manual == "complete", disabled: date > model.today) {
                run { try await model.setStatus("complete", on: [date]); Haptics.add(); await reload() }
            }
            statusOption("Mark rest", mark: .rest, pressed: manual == "rest") {
                run { try await model.setStatus("rest", on: [date]); Haptics.action(); await reload() }
            }
            if manual != nil {
                statusOption("Use automatic status", mark: .scheduled, pressed: false) {
                    run { try await model.setStatus("automatic", on: [date]); Haptics.tick(); await reload() }
                }
            }
        }
        .padding(Metric.spacing("md") + ProgramsWeb.statusPadExtra)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
        .compositingGroup()
        .modifier(TokenShadow("shadow-lg"))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Day status options")
    }

    /// One `.dayStatusDropdown button`: the status's mark and its name, 44pt tall on phones.
    private func statusOption(_ title: String, mark: ProgramCalendarModel.Status, pressed: Bool, disabled: Bool = false,
                              action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metric.radius("sm"))
        return Button {
            showingStatusPopover = false
            action()
        } label: {
            HStack(spacing: ProgramsWeb.sectionGap) {
                ProgramStatusMark(status: mark)
                Text(title).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                Spacer(minLength: ProgramsWeb.none)
            }
            .padding(.horizontal, Metric.spacing("md") + ProgramsWeb.statusPadExtra)
            .frame(minHeight: ProgramsWeb.touchTarget)
            .background(pressed ? AnyShapeStyle(ThemeColor("color-brand-primary-soft")) : AnyShapeStyle(Palette.input), in: shape)
            .overlay(shape.strokeBorder(pressed ? Palette.brand : Palette.border, lineWidth: ProgramsWeb.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? ProgramsWeb.disabledOpacity : 1)
        .accessibilityAddTraits(pressed ? .isSelected : [])
    }

    private func reload() async {
        guard let programId else { return }
        let read = model.makeDayDetail(programId: programId, date: date)
        detail = read
        await read.load()
    }

    @ViewBuilder private func dayContent(programId: String, info: JSONValue?, status: ProgramCalendarModel.Status?, manual: String?) -> some View {
        let occurrences = info?["occurrences"]?.array ?? model.programDays(on: date).flatMap { $0["occurrences"]?.array ?? [] }
        let allSessions = info?["sessions"]?.array ?? model.completedSessions(on: date)
        let sessionsById = Dictionary(uniqueKeysWithValues: allSessions.compactMap { s in s["id"]?.string.map { ($0, s) } })
        let creditedIds = Set(allSessions.filter { $0["relation"]?.string == "credited" }.compactMap { $0["id"]?.string })
        let uncredited = allSessions.filter { !creditedIds.contains($0["id"]?.string ?? "") }
        let canEditCredits = info?["can_edit_credits"]?.bool == true
        let dayRequirements = info?["requirements"]
        let observed = date <= model.today

        if !occurrences.isEmpty {
            ForEach(Array(occurrences.enumerated()), id: \.offset) { index, occurrence in
                occurrenceCard(
                    programId: programId,
                    occurrence: occurrence,
                    index: index,
                    status: status,
                    manual: manual,
                    dayRequirements: dayRequirements,
                    sessionsById: sessionsById,
                    uncredited: index == 0 && observed ? uncredited : [],
                    observed: observed,
                    canEditCredits: canEditCredits
                )
            }
        } else {
            if observed && !uncredited.isEmpty {
                VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
                    FGText("Sessions", size: .base, weight: .semibold)
                    ForEach(Array(uncredited.enumerated()), id: \.offset) { _, session in
                        ProgramDaySessionRow(
                            model: model,
                            programId: programId,
                            date: date,
                            session: session,
                            canEdit: canEditCredits,
                            path: $path,
                            run: run,
                            reload: reload
                        )
                    }
                }
                .padding(ProgramsWeb.cardPad)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            } else if date < model.today {
                FGText("No sessions logged on this day.", size: .sm, tone: .muted)
            }
            if date >= model.today {
                planFreeDayCard(programId: programId)
            }
        }
    }

    private func occurrenceCard(
        programId: String,
        occurrence: JSONValue,
        index: Int,
        status: ProgramCalendarModel.Status?,
        manual: String?,
        dayRequirements: JSONValue?,
        sessionsById: [String: JSONValue],
        uncredited: [JSONValue],
        observed: Bool,
        canEditCredits: Bool
    ) -> some View {
        let dayId = occurrence["program_day_id"]?.string ?? ""
        let block = occurrence["block"].present ?? model.block(on: date)
        let blockColorHex = block?["color"]?.string
        let blockLabel: String? = block?["name"]?.string.map { name in
            if let wk = block?["week_index"]?.number { return "\(name) · Week \(Int(wk))" }
            return name
        }
        let req = occurrence["requirements"]
        let completedTemplateCount = req?["completed_template_ids"]?.array?.count ?? 0
        let occurrenceSessions: [JSONValue] = {
            var seen = Set<String>()
            var rows: [JSONValue] = []
            for credit in occurrence["credits"]?.array ?? [] {
                if let sid = credit["session_id"]?.string, seen.insert(sid).inserted, let s = sessionsById[sid] {
                    rows.append(s)
                }
            }
            return rows
        }()
        let hasTemplates = !(occurrence["templates"]?.array ?? []).isEmpty
        let dark = scheme == .dark

        return VStack(alignment: .leading, spacing: ProgramsWeb.sectionGap) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                if let blockLabel {
                    FGText(blockLabel, size: .xxs, weight: .medium)
                        .lineHeight(ProgramsWeb.blockLabelLineHeight, ProgramsWeb.blockLabelLineHeight * ProgramsWeb.lineHeightLoose)
                        .foregroundStyle(
                            blockColorHex.map { Color(hex: ThemeColors.adapt($0, dark: dark, minContrast: ProgramsWeb.minContrast)) }
                            ?? Palette.textMuted.color(dark: dark)
                        )
                }
                HStack(spacing: Metric.spacing("sm")) {
                    FGText(occurrence["name"]?.string ?? "Program day", size: .lg, weight: .bold)
                        .accessibilityAddTraits(.isHeader)
                    if index == 0, let status {
                        Button { showingStatusPopover.toggle() } label: {
                            ProgramStatusMark(status: status)
                                .frame(width: ProgramsWeb.touchTarget, height: ProgramsWeb.touchTarget)
                                .background(
                                    showingStatusPopover ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "transparent")) : AnyShapeStyle(.clear),
                                    in: RoundedRectangle(cornerRadius: Metric.radius("sm"))
                                )
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Change status")
                        .accessibilityValue(manual.map { "Manual \($0)" } ?? "Automatic from completed sessions")
                        .fgDropdown(isPresented: $showingStatusPopover, width: ProgramsWeb.dropdownWidth) {
                            dayStatusMenu(manual: manual, occurrences: model.programDays(on: date).count)
                        }
                    }
                    Spacer()
                }
            }

            if req != nil {
                VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
                    if let actCount = req?["item_count"]?.number, !(occurrence["activities"]?.array ?? []).isEmpty {
                        let doneCount = Int(req?["completed_item_count"]?.number ?? 0)
                        FGText("\(doneCount) of \(Int(actCount)) sessions and activities completed.", size: .xs, tone: .secondary)
                    } else {
                        FGText("\(completedTemplateCount) of this definition’s templates completed.", size: .xs, tone: .secondary)
                    }
                    if index == 0, let dayRequirements {
                        let done = Int(dayRequirements["completed_item_count"]?.number ?? Double(dayRequirements["completed_template_ids"]?.array?.count ?? 0))
                        let reqCount = Int(dayRequirements["required_item_count"]?.number ?? Double(dayRequirements["required_template_ids"]?.array?.count ?? 0))
                        let minNeeded = dayRequirements["completion_min_templates"]?.number.map(Int.init)
                        let suffix = minNeeded.map { "; \($0) needed to meet this day" } ?? ""
                        FGText("\(done) completed; \(reqCount) required\(suffix).", size: .xs, tone: .secondary)
                    }
                }
            }

            if observed && !occurrenceSessions.isEmpty {
                VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                    ForEach(Array(occurrenceSessions.enumerated()), id: \.offset) { _, session in
                        ProgramDaySessionRow(
                            model: model,
                            programId: programId,
                            date: date,
                            session: session,
                            canEdit: canEditCredits,
                            path: $path,
                            run: run,
                            reload: reload
                        )
                    }
                }
                .padding(.top, Metric.spacing("2xs"))
            }

            if !uncredited.isEmpty {
                VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
                    FGText("Off-plan sessions", size: .sm, weight: .semibold)
                        .accessibilityAddTraits(.isHeader)
                    FGText("These don’t count toward this day unless you count them as a scheduled template.", size: .xs, tone: .muted)
                    ForEach(Array(uncredited.enumerated()), id: \.offset) { _, session in
                        ProgramDaySessionRow(
                            model: model,
                            programId: programId,
                            date: date,
                            session: session,
                            canEdit: canEditCredits,
                            path: $path,
                            run: run,
                            reload: reload
                        )
                    }
                }
                .padding(.top, Metric.spacing("xs"))
            }

            if hasTemplates {
                Button {
                    model.selectedDayId = dayId
                    model.showingDays = true
                    close()
                } label: {
                    FGText(date < model.today ? "View plan" : "Edit plan", size: .xs, tone: .secondary, weight: .medium)
                        .underline()
                }
                .buttonStyle(BareButtonStyle())
                .padding(.top, Metric.spacing("2xs"))
            }

            if let defNote = occurrence["definition_note"]?.string, !defNote.isEmpty {
                FGText("Schedule note: \(defNote)", size: .xs, tone: .secondary)
            }

            Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline)
                .padding(.top, Metric.spacing("2xs"))

            ProgramDayScheduleActions(
                model: model,
                programId: programId,
                dayId: dayId,
                date: date,
                moving: $moving,
                moveTo: $moveTo,
                confirmingRemove: $confirmingRemove,
                run: run,
                reload: reload
            )
        }
        .padding(Metric.spacing("lg"))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
    }

    private func planFreeDayCard(programId: String) -> some View {
        let definitions = model.syncedProgram(programId)?["days"]?.array ?? []
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            FGText("Plan this day", size: .md, weight: .semibold)
            FGText("Schedule one of this program’s days here.", size: .xs, tone: .muted)
            ForEach(Array(definitions.enumerated()), id: \.offset) { _, day in
                if let dayId = day["id"]?.string {
                    Button {
                        run { try await model.schedule(programId: programId, dayId: dayId, on: date); Haptics.add(); await reload() }
                    } label: {
                        FGText("Schedule \(day["name"]?.string ?? "program day")", size: .xs, weight: .medium)
                            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.compactButtonHeight, alignment: .leading)
                            .padding(.horizontal, ProgramsWeb.navPadding)
                            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(BareButtonStyle())
                }
            }
        }
        .padding(ProgramsWeb.cardPad)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
    }

    @ViewBuilder private func existingNotes(info: JSONValue?) -> some View {
        let notes = info?["notes"]?.array ?? []
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                ForEach(Array(notes.enumerated()), id: \.offset) { _, entry in
                    HStack(alignment: .top) {
                        FGText(entry["content"]?.string ?? "", size: .sm)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button {
                            if let id = entry["id"]?.string { run { try await model.deleteNote(id); Haptics.destructive(); await reload() } }
                        } label: {
                            FGIcon(WebIcons.close, size: ProgramsWeb.iconSm)
                                .foregroundStyle(Palette.textMuted)
                                .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                        }
                        .buttonStyle(BareButtonStyle())
                        .accessibilityLabel("Delete note")
                    }
                    .padding(ProgramsWeb.navPadding)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                    .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                }
            }
        }
    }

    private func noteComposerFooter(programId: String) -> some View {
        GoalNoteComposer(app: app, rootId: model.rootId, placeholder: "Add a note for \(model.shortDate(date))…") { content, attachments in
            try await model.addDateNote(programId: programId, date: date, content: content, attachments: attachments)
            Haptics.add()
            await reload()
        }
        .padding(.horizontal, ProgramsWeb.cardPad)
        .padding(.vertical, ProgramsWeb.navPadding)
        .background(ThemeColor("color-bg-surface"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
    }

    /// Outside any program: just the completed sessions from the feed.
    @ViewBuilder private var completedFromFeed: some View {
        ForEach(Array(model.completedSessions(on: date).enumerated()), id: \.offset) { _, session in
            Button {
                if let id = session["id"]?.string { swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) } }
            } label: {
                let name = session["template_name"]?.string ?? session["name"]?.string ?? "Session"
                HStack {
                    FeedTemplateBadge(name: name, color: SessionCardContent.templateColor(session))
                    Spacer(minLength: ProgramsWeb.none)
                }
                .padding(Metric.spacing("md"))
                .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            }
            .buttonStyle(BareButtonStyle())
        }
    }
}
