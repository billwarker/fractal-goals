import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// Details | Goals tabs + Collapse, Compare two days switch, and every program day with its schedule,
/// status counts + consistency, colored session template badges, reorder/edit actions, and + New program day.
/// @web programs/days/ProgramDaysNavigator
struct ProgramDaysNavigator: View {
    let model: ProgramCalendarModel
    @Binding var path: [Route]
    @Binding var tab: String
    let edit: (ProgramSheet) -> Void
    let run: (@escaping () async throws -> Void) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app

    private func templateColor(for template: JSONValue) -> String {
        if let id = template["id"]?.string,
           let full = model.templates.first(where: { $0["id"]?.string == id }) {
            let color = SessionCardContent.templateColor(full)
            if color != SessionTime.defaultTemplateColor { return color }
        }
        return SessionCardContent.templateColor(template)
    }

    var body: some View {
        VStack(spacing: ProgramsWeb.none) {
            HStack(spacing: ProgramsWeb.sectionGap) {
                FGToggleTabs(items: [("details", "Details"), ("goals", "Goals")], selection: $tab, size: .fill, minTabHeight: ProgramsWeb.touchTarget)
                Button("Collapse", action: close)
                    .buttonStyle(.fg(.secondary, size: .sm))
            }
            .padding(.horizontal, Metric.spacing("lg"))
            .padding(.top, ProgramsWeb.navPadding + Metric.spacing("sm"))
            .padding(.bottom, ProgramsWeb.navPadding)
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }

            ScrollView {
                VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                    if tab == "goals" {
                        goalsTab
                    } else {
                        daysTab
                    }
                }
                .padding(Metric.spacing("lg"))
            }

            if tab == "details", let programId = model.displayProgram?["id"]?.string {
                Button {
                    close()
                    edit(.day(programId: programId, day: nil))
                } label: {
                    FGText("+ New program day", size: .sm, tone: .brand, weight: .medium)
                        .frame(maxWidth: .infinity, minHeight: ProgramsWeb.bulkButtonHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius)
                                .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: ProgramsWeb.hairline, dash: ProgramsWeb.dashedBorder))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("New program day")
                .padding(.horizontal, Metric.spacing("lg"))
                .padding(.vertical, ProgramsWeb.navPadding)
                .background(Palette.card)
                .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
            }
        }
    }

    @ViewBuilder private var daysTab: some View {
        let days = model.programDayDefinitions
        if days.isEmpty {
            FGText("Program days hold the sessions you plan. Give one weekdays and it repeats across the whole program.", size: .sm, tone: .muted)
        } else {
            // Compare two days toggle row (ProgramDaysNavigator.jsx .compareToggle).
            Button { model.compareDays.toggle() } label: {
                HStack {
                    FGText("Compare two days", size: .sm, tone: .primary, weight: .medium)
                    Spacer(minLength: ProgramsWeb.none)
                    Toggle("Compare two days", isOn: Binding(get: { model.compareDays }, set: { model.compareDays = $0 }))
                        .toggleStyle(.fgSwitch)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, Metric.spacing("md"))
                .padding(.vertical, Metric.spacing("xs"))
                .background(
                    model.compareDays ? AnyShapeStyle(ColorMix("color-brand-primary", 16, "color-bg-card")) : AnyShapeStyle(Palette.card),
                    in: RoundedRectangle(cornerRadius: Metric.radius("md"))
                )
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(model.compareDays ? Palette.brand : Palette.border, lineWidth: ProgramsWeb.hairline))
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel("Compare two days")
            .accessibilityAddTraits(model.compareDays ? .isSelected : [])

            let selected = model.selectedDay?["id"]?.string
            let programId = model.displayProgram?["id"]?.string
            // .days: 4 apart; each .day 4 in, its name 6 and 8 in, its stats and templates 8 in with room below.
            VStack(spacing: Metric.spacing("xs")) {
                ForEach(Array(days.enumerated()), id: \.offset) { idx, day in
                    let dayId = day["id"]?.string ?? "\(idx)"
                    let isSelected = dayId == selected
                    let name = day["name"]?.string ?? "Program day"
                    let templates = day["templates"]?.array ?? []
                    // plan-occurrences (list_program_occurrences) dates only the days with a session template, so a
                    // day without one has no status counts and no next date.
                    let dates = model.occurrenceDates(of: dayId) ?? (templates.isEmpty ? [] : model.dates(of: day))
                    let counts = Dictionary(grouping: dates.compactMap(model.status(on:)), by: { $0 }).mapValues(\.count)
                    let done = counts[.complete] ?? 0
                    let missed = counts[.missed] ?? 0
                    let observed = done + missed
                    let pctText = observed > 0 ? "\(Int(round(Double(done) / Double(observed) * 100)))%" : "—"

                    VStack(alignment: .leading, spacing: ProgramsWeb.none) {
                        HStack(alignment: .top, spacing: Metric.spacing("xs")) {
                            Button {
                                model.selectedDayId = day["id"]?.string
                                close()
                            } label: {
                                VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
                                    // .dayName: md, 500 (600 when it's the chosen day).
                                    FGText(name, size: .md, weight: isSelected ? .semibold : .medium)
                                    FGText(scheduleLabel(day, dates: model.dates(of: day), dated: !templates.isEmpty), size: .xs, tone: .muted)
                                }
                                .padding(.vertical, ProgramsWeb.dayNamePadY)
                                .padding(.horizontal, Metric.spacing("sm"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(BareButtonStyle())
                            .accessibilityAddTraits(isSelected ? .isSelected : [])

                            if let programId {
                                HStack(spacing: ProgramsWeb.none) {
                                    if days.count > 1 {
                                        Button {
                                            reorder(days: days, programId: programId, from: idx, to: idx - 1)
                                        } label: {
                                            FGIcon(WebIcons.chevronUp, size: ProgramsWeb.iconMd)
                                                .foregroundStyle(Palette.textSecondary)
                                                .opacity(idx > 0 ? 1 : ProgramsWeb.disabledOpacity)
                                                .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(BareButtonStyle())
                                        .disabled(idx == 0)
                                        .accessibilityLabel("Move \(name) up")

                                        Button {
                                            reorder(days: days, programId: programId, from: idx, to: idx + 1)
                                        } label: {
                                            FGIcon(WebIcons.chevronDown, size: ProgramsWeb.iconMd)
                                                .foregroundStyle(Palette.textSecondary)
                                                .opacity(idx < days.count - 1 ? 1 : ProgramsWeb.disabledOpacity)
                                                .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(BareButtonStyle())
                                        .disabled(idx == days.count - 1)
                                        .accessibilityLabel("Move \(name) down")
                                    }
                                    Button {
                                        close()
                                        edit(.day(programId: programId, day: day))
                                    } label: {
                                        FGIcon(WebIcons.edit, size: ProgramsWeb.iconLg)
                                            .foregroundStyle(Palette.textSecondary)
                                            .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.iconTargetSm)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(BareButtonStyle())
                                    .accessibilityLabel("Edit \(name)")
                                }
                            }
                        }

                        if !dates.isEmpty {
                            HStack(spacing: Metric.spacing("sm")) {
                                HStack(spacing: ProgramsWeb.sectionGap) {
                                    ForEach([ProgramCalendarModel.Status.complete, .missed, .rest, .scheduled], id: \.self) { status in
                                        HStack(spacing: ProgramsWeb.cellGap) {
                                            ProgramStatusMark(status: status, size: .sm)
                                            FGText("\(counts[status] ?? 0)", size: .xs, tone: .secondary, weight: .semibold).monospacedDigit()
                                        }
                                    }
                                }
                                Spacer(minLength: ProgramsWeb.none)
                                HStack(alignment: .firstTextBaseline, spacing: Metric.spacing("xs")) {
                                    FGText(pctText, size: .sm, tone: .primary, weight: .bold).monospacedDigit()
                                    if observed > 0 {
                                        FGText("\(done)/\(observed)", size: .xxs, tone: .muted).monospacedDigit()
                                    }
                                }
                            }
                            .padding(.horizontal, Metric.spacing("sm"))
                            .padding(.bottom, Metric.spacing("sm"))
                        }

                        if !templates.isEmpty {
                            FlowLayout(spacing: Metric.spacing("xs"), lineSpacing: Metric.spacing("xs")) {
                                ForEach(Array(templates.enumerated()), id: \.offset) { _, template in
                                    let tName = template["name"]?.string ?? "Template"
                                    Button {
                                        model.selectedDayId = day["id"]?.string
                                        close()
                                    } label: {
                                        FeedTemplateBadge(name: tName, color: templateColor(for: template))
                                    }
                                    .buttonStyle(BareButtonStyle())
                                    .accessibilityLabel("Plan \(tName) for \(name)")
                                }
                            }
                            .padding(.horizontal, Metric.spacing("sm"))
                            .padding(.bottom, ProgramsWeb.dayNamePadY)
                        } else {
                            FGText("Add a session template to plan this day.", size: .xs, tone: .muted)
                                .padding(.horizontal, Metric.spacing("sm"))
                                .padding(.bottom, ProgramsWeb.dayNamePadY)
                        }
                    }
                    .padding(Metric.spacing("xs"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isSelected ? AnyShapeStyle(ColorMix("color-brand-primary", 10, "color-bg-card")) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: Metric.radius("md"))
                    )
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.brand, lineWidth: ProgramsWeb.hairline)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        model.selectedDayId = day["id"]?.string
                        close()
                    }
                }
            }
        }
    }

    /// scheduleSummary: the day's schedule from its own dates, and "Next …" only when plan-occurrences dates it
    /// (`dated`: it has a session template).
    private func scheduleLabel(_ day: JSONValue, dates: [String], dated: Bool) -> String {
        let weekdays = day["day_of_week"]?.array ?? []
        if weekdays.isEmpty, dates.count == 1, let only = dates.first {
            if dated, only >= model.today { return "\(model.shortDate(only)) · Next \(model.nextDate(only))" }
            return model.shortDate(only)
        }
        return model.dayScheduleSummary(day, dates: dated ? dates : [])
    }

    private func reorder(days: [JSONValue], programId: String, from: Int, to: Int) {
        guard days.indices.contains(from), days.indices.contains(to) else { return }
        run {
            var ids = days.compactMap { $0["id"]?.string }
            guard ids.indices.contains(from), ids.indices.contains(to) else { return }
            ids.swapAt(from, to)
            _ = try await OnlineAction.send(
                app, "PUT", "\(model.rootId)/programs/\(programId)/days/reorder",
                body: ["day_ids": .array(ids.map(JSONValue.string))]
            )
            Haptics.tick()
            await app.syncNow()
        }
    }

    @ViewBuilder private var goalsTab: some View {
        PlanGoalHierarchyPanel(model: model, path: $path, close: close)
    }
}
