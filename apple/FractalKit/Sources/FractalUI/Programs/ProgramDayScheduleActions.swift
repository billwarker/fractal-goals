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

    var body: some View {
        if moving == dayId {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                DayField(title: "Move to date", value: $moveTo, timeZone: model.timeZone)
                HStack(spacing: Metric.spacing("sm")) {
                    Button {
                        let target = moveTo
                        moving = nil
                        run { try await model.move(programId: programId, dayId: dayId, from: date, to: target); Haptics.add(); await reload() }
                    } label: {
                        FGText("Move", size: .xs, weight: .semibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, Metric.spacing("md"))
                            .frame(minHeight: ProgramsWeb.touchTarget)
                            .background(Palette.brand, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    .buttonStyle(BareButtonStyle())
                    .disabled(moveTo.isEmpty || moveTo == date)
                    Button {
                        moving = nil
                    } label: {
                        FGText("Cancel", size: .xs, weight: .medium)
                            .padding(.horizontal, Metric.spacing("md"))
                            .frame(minHeight: ProgramsWeb.touchTarget)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(BareButtonStyle())
                }
            }
        } else if confirmingRemove == dayId {
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                FGText(
                    "Remove only this occurrence on \(model.shortDate(date))? Other scheduled dates, saved plans, and logged sessions are kept.",
                    size: .xs,
                    tone: .secondary
                )
                HStack(spacing: Metric.spacing("sm")) {
                    Button {
                        confirmingRemove = nil
                        run { try await model.unschedule(programId: programId, dayId: dayId, on: date); Haptics.destructive(); await reload() }
                    } label: {
                        FGText("Remove day", size: .xs, weight: .semibold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, Metric.spacing("md"))
                            .frame(minHeight: ProgramsWeb.touchTarget)
                            .background(Palette.danger, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    .buttonStyle(BareButtonStyle())
                    Button {
                        confirmingRemove = nil
                    } label: {
                        FGText("Cancel", size: .xs, weight: .medium)
                            .padding(.horizontal, Metric.spacing("md"))
                            .frame(minHeight: ProgramsWeb.touchTarget)
                            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
                    }
                    .buttonStyle(BareButtonStyle())
                }
            }
        } else {
            HStack(spacing: ProgramsWeb.actionGap) {
                Button {
                    moving = dayId
                    moveTo = date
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
