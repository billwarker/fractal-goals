import FractalDesign
import FractalFeatures
import SwiftUI

/// Calendar navigation bar: ‹ › Today, Continuous toggle, and Select Days toggle.
/// @web programs/ProgramCalendarToolbar
struct ProgramCalendarToolbar: View {
    let model: ProgramCalendarModel

    var body: some View {
        HStack(spacing: ProgramsWeb.toolbarGap) {
            navButton("‹", label: "Previous month") { model.move(by: -1) }
            navButton("›", label: "Next month") { model.move(by: 1) }
            navButton("Today", label: "Today") { model.goToToday() }
            Button { model.continuous.toggle() } label: {
                HStack(spacing: ProgramsWeb.toolbarGap) {
                    PickerCheck(checked: model.continuous)
                        .scaleEffect(ProgramsWeb.checkboxScale)
                        .frame(width: ProgramsWeb.checkSize, height: ProgramsWeb.checkSize)
                    FGText("Continuous", size: .md, tone: .secondary, weight: .medium)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(minHeight: ProgramsWeb.touchTarget)
                .padding(.horizontal, Metric.spacing("xs"))
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityAddTraits(model.continuous ? .isSelected : [])
            Spacer(minLength: ProgramsWeb.none)
            Button { model.selecting.toggle() } label: {
                FGText(model.selecting ? "Selecting" : "Select Days", size: .sm, tone: .secondary, weight: .medium)
                    .foregroundStyle(model.selecting ? ThemeColor("color-text-inverse") : Palette.textSecondary)
                    .lineLimit(1)
                    .padding(.horizontal, ProgramsWeb.navPadding)
                    .frame(minHeight: ProgramsWeb.touchTarget)
                    .background(model.selecting ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(ThemeColor("color-bg-card-alt")))
                    .overlay(Rectangle().strokeBorder(model.selecting ? Palette.brand : Palette.border, lineWidth: ProgramsWeb.hairline))
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityAddTraits(model.selecting ? .isSelected : [])
        }
        .parityRegion("programs-calendar-toolbar")
    }

    private func navButton(_ title: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            FGText(title, size: .md, weight: .semibold)
                .frame(minWidth: ProgramsWeb.touchTarget, minHeight: ProgramsWeb.touchTarget)
                .padding(.horizontal, title.count > 1 ? ProgramsWeb.navPadding : ProgramsWeb.none)
                .background(ThemeColor("color-bg-card-alt"))
                .overlay(Rectangle().strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityLabel(label)
    }
}
