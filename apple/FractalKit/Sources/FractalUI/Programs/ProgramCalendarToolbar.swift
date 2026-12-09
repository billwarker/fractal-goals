import FractalDesign
import FractalFeatures
import SwiftUI

/// Calendar navigation bar: ‹ › Today, Continuous toggle, and Select Days toggle.
/// @web programs/ProgramCalendarToolbar
struct ProgramCalendarToolbar: View {
    let model: ProgramCalendarModel

    var body: some View {
        VStack(spacing: ProgramsWeb.toolbarTitleGap) {
            HStack(spacing: ProgramsWeb.toolbarGap) {
                navButton("‹", label: "Previous month") { model.move(by: -1) }
                navButton("›", label: "Next month") { model.move(by: 1) }
                navButton("Today", label: "Today") { model.goToToday() }
                Toggle("Continuous", isOn: Binding(get: { model.continuous }, set: { model.continuous = $0 }))
                    .toggleStyle(.fgCheckbox)
                    .frame(minHeight: ProgramsWeb.touchTarget)
                    .fixedSize()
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
            FGText(model.title, size: .lg, weight: .bold)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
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
