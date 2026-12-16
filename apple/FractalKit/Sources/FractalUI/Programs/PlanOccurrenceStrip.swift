import FractalDesign
import FractalFeatures
import SwiftUI

/// Horizontal date chip strip with previous/next buttons for stepping through a program day's occurrences.
/// @web programs/days/PlanOccurrenceStrip
struct PlanOccurrenceStrip: View {
    let model: ProgramCalendarModel
    let dates: [String]
    let chosen: String
    @Binding var planDate: String?
    /// The rail's name (ProgramDaysView's railLabel), and the day whose plans mark its dates.
    var label = "Program day dates"
    var dayId: String?

    /// PlanOccurrenceStrip's STATUS_LABEL.
    private static let statusWords: [ProgramCalendarModel.Status: String] = [
        .complete: "completed", .missed: "missed", .rest: "rest day", .scheduled: "scheduled",
    ]

    var body: some View {
        let chosenIndex = dates.firstIndex(of: chosen)
        HStack(spacing: ProgramsWeb.toolbarGap) {
            Button {
                if let idx = chosenIndex, idx > 0 { planDate = dates[idx - 1] }
            } label: {
                FGIcon(WebIcons.chevronRight, size: ProgramsWeb.iconSm, rotation: .degrees(180))
                    .foregroundStyle((chosenIndex ?? 0) > 0 ? Palette.textPrimary : Palette.textMuted)
                    .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.compactButtonHeight)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                    .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            }
            .buttonStyle(BareButtonStyle())
            .disabled((chosenIndex ?? 0) <= 0)
            .accessibilityLabel("\(label): previous date")

            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: ProgramsWeb.toolbarGap) {
                        ForEach(dates, id: \.self) { date in
                            let selected = date == chosen
                            Button { planDate = date } label: {
                                HStack(spacing: ProgramsWeb.dateChipGap) {
                                    FGText(date == model.today ? "Today" : model.shortDate(date), size: .xs, weight: selected ? .semibold : .normal)
                                    if let status = model.status(on: date) {
                                        ProgramStatusMark(status: status, size: .sm)
                                    }
                                }
                                .padding(.horizontal, ProgramsWeb.navPadding)
                                .frame(minHeight: ProgramsWeb.compactButtonHeight)
                                .background(
                                    selected ? AnyShapeStyle(ColorMix("color-brand-primary", 14, "color-bg-card")) : AnyShapeStyle(Palette.card),
                                    in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius)
                                        .strokeBorder(selected ? Palette.brand : Palette.border, lineWidth: selected ? ProgramsWeb.selectedBorderWidth : ProgramsWeb.hairline)
                                )
                            }
                            .buttonStyle(BareButtonStyle())
                            .id(date)
                            .accessibilityLabel([
                                model.weekdayDate(date),
                                Self.statusWords[model.status(on: date) ?? .scheduled] ?? "scheduled",
                                dayId.map { model.isPlanned(dayId: $0, on: date) } == true ? "planned" : "not planned yet",
                                date == model.today ? "today" : nil,
                            ].compactMap { $0 }.joined(separator: ", "))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                .onAppear { reader.scrollTo(chosen, anchor: .center) }
                .onChange(of: chosen) { _, next in
                    withAnimation { reader.scrollTo(next, anchor: .center) }
                }
            }

            Button {
                if let idx = chosenIndex, idx < dates.count - 1 { planDate = dates[idx + 1] }
            } label: {
                FGIcon(WebIcons.chevronRight, size: ProgramsWeb.iconSm)
                    .foregroundStyle((chosenIndex ?? dates.count) < dates.count - 1 ? Palette.textPrimary : Palette.textMuted)
                    .frame(width: ProgramsWeb.iconTargetSm, height: ProgramsWeb.compactButtonHeight)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
                    .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            }
            .buttonStyle(BareButtonStyle())
            .disabled((chosenIndex ?? dates.count) >= dates.count - 1)
            .accessibilityLabel("\(label): next date")
        }
    }
}
