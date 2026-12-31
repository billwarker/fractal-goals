import FractalDesign
import FractalFeatures
import SwiftUI

/// Move day and Remove from this date actions for a scheduled occurrence on a calendar date.
/// @web programs/ProgramDayScheduleActions
struct ProgramDayScheduleActions: View {
    let model: ProgramCalendarModel
    let programId: String
    let dayId: String
    let date: String
    @Binding var moving: String?
    @Binding var moveTo: String
    @Binding var confirmingRemove: String?
    let run: (@escaping () async throws -> Void) -> Void
    let reload: () async -> Void

    /// The program's first and last days, which bound the destination (the web's min/max).
    private var programBounds: (start: String, end: String) {
        let program = model.displayProgram
        return (String((program?["start_date"]?.string ?? "").prefix(10)), String((program?["end_date"]?.string ?? "").prefix(10)))
    }

    /// formatLiteralDate: "Dec 20, 2026".
    private func literalDate(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let value = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: TimeZone(identifier: "UTC"),
                                                             year: parts[0], month: parts[1], day: parts[2]).date else { return day }
        return value.formatted(.dateTime.year().month(.abbreviated).day().locale(Locale(identifier: "en_US")))
    }

    /// The form's notes (.form p): secondary, xs.
    private func note(_ text: String) -> some View {
        FGText(text, size: .xs, tone: .secondary).fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        if moving == dayId {
            let bounds = programBounds
            let valid = !moveTo.isEmpty && moveTo != date && moveTo >= bounds.start && moveTo <= bounds.end
            // The day already on the destination, which moving there replaces.
            let displaced = valid ? model.programDayDefinitions.first { $0["id"]?.string != dayId && model.dates(of: $0).contains(moveTo) } : nil
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                FGDateField("Move to date", day: $moveTo, earliest: bounds.start, latest: bounds.end)
                note("Moving replaces any program day scheduled on the destination date. Saved plans move with this day; logged sessions stay on their original dates.")
                if let displaced {
                    note("\(displaced["name"]?.string ?? "Program day") on \(literalDate(moveTo)) will be removed from that date.")
                }
                note("Manual Complete/Rest statuses on affected dates will be cleared.")
                HStack(spacing: Metric.spacing("sm")) {
                    Button(displaced == nil ? "Move" : "Move and replace") {
                        let target = moveTo
                        moving = nil
                        run { try await model.move(programId: programId, dayId: dayId, from: date, to: target); Haptics.add(); await reload() }
                    }
                    .buttonStyle(.fg(.primary, size: .sm))
                    .disabled(!valid)
                    Button("Cancel") { moving = nil }
                        .buttonStyle(.fg(.secondary, size: .sm))
                }
            }
        } else if confirmingRemove == dayId {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                note("Remove only this occurrence on \(literalDate(date))? Other scheduled dates, saved plans, and logged sessions are kept.")
                note("Manual Complete/Rest statuses on affected dates will be cleared.")
                HStack(spacing: Metric.spacing("sm")) {
                    Button("Remove day") {
                        confirmingRemove = nil
                        run { try await model.unschedule(programId: programId, dayId: dayId, on: date); Haptics.destructive(); await reload() }
                    }
                    .buttonStyle(.fg(.danger, size: .sm))
                    Button("Cancel") { confirmingRemove = nil }
                        .buttonStyle(.fg(.secondary, size: .sm))
                }
            }
        } else {
            HStack(spacing: ProgramsWeb.actionGap) {
                Button {
                    moving = dayId
                    // The web's form starts empty: the destination is chosen, never assumed.
                    moveTo = ""
                } label: {
                    FGText("Move day", size: .xs, weight: .medium)
                        .padding(.horizontal, ProgramsWeb.navPadding)
                        .frame(minHeight: ProgramsWeb.touchTarget)
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                }
                .buttonStyle(BareButtonStyle())

                Button {
                    confirmingRemove = dayId
                } label: {
                    FGText("Remove from this date", size: .xs, tone: .danger, weight: .medium)
                        .frame(minHeight: ProgramsWeb.touchTarget)
                }
                .buttonStyle(BareButtonStyle())
            }
        }
    }
}
