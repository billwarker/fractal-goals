import FractalDesign
import FractalFeatures
import SwiftUI

/// Selection footer bar: selected count, Complete/Rest/Automatic/Cancel, Add Block, and Plan event.
/// @web programs/ProgramDayStatusBulkBar
struct ProgramDayStatusBulkBar: View {
    let model: ProgramCalendarModel
    let run: (@escaping () async throws -> Void) -> Void
    let onAddBlock: (String, String?, String?) -> Void
    let onPlanEvent: ([String]) -> Void

    var body: some View {
        let scheduled = model.scheduledSelection
        let future = scheduled.contains { $0 > model.today }
        let count = model.selectedDates.count
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            FGText("\(count) selected\(scheduled.count != count ? " · \(scheduled.count) scheduled" : "")", size: .sm, weight: .bold)
            HStack(spacing: ProgramsWeb.toolbarGap) {
                bulkButton("Complete", .complete, enabled: !scheduled.isEmpty && !future) {
                    run { try await model.applyToSelection("complete"); Haptics.add() }
                }
                bulkButton("Rest", .rest, enabled: !scheduled.isEmpty) {
                    run { try await model.applyToSelection("rest"); Haptics.action() }
                }
                bulkButton("Automatic", .scheduled, enabled: !scheduled.isEmpty) {
                    run { try await model.applyToSelection("automatic"); Haptics.tick() }
                }
                bulkButton("Cancel", nil, enabled: true) { model.selecting = false }
            }
            HStack(spacing: ProgramsWeb.toolbarGap) {
                bulkButton("+ Add Block", nil, enabled: model.selectedProgramId != nil) {
                    let dates = model.selectedDates.sorted()
                    if let id = model.selectedProgramId { onAddBlock(id, dates.first, dates.last) }
                }
                bulkButton("Plan event…", nil, enabled: true) { onPlanEvent(model.selectedDates.sorted()) }
            }
            if future {
                FGText("Future days cannot be marked complete; Rest or Automatic remains available.", size: .xs, tone: .muted)
            }
        }
        .padding(EdgeInsets(
            top: ProgramsWeb.navPadding,
            leading: Metric.spacing("md"),
            bottom: Metric.spacing("md"),
            trailing: Metric.spacing("md")
        ))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ThemeColor("color-bg-sidebar"))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: ProgramsWeb.hairline) }
        .parityRegion("programs-bulk-bar")
    }

    private func bulkButton(_ title: String, _ status: ProgramCalendarModel.Status?, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Metric.spacing("xs")) {
                if let status { ProgramStatusMark(status: status, size: .sm) }
                FGText(title, size: .sm, weight: .medium)
            }
            .frame(maxWidth: .infinity, minHeight: ProgramsWeb.bulkButtonHeight)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : ProgramsWeb.disabledOpacity)
    }
}
