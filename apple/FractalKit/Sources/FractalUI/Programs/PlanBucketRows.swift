import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// Block and week bucket switcher above the Days date strip.
/// @web programs/days/PlanBucketRows
struct PlanBucketRows: View {
    let buckets: (blocks: [ProgramCalendarModel.DayBlockBucket], outside: [String])
    let chosen: String
    @Binding var planDate: String?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let activeBlock = buckets.blocks.first { $0.start <= chosen && chosen <= $0.end }
        let activeOutside = activeBlock == nil && buckets.outside.contains(chosen)
        let dark = scheme == .dark

        if !buckets.blocks.isEmpty {
            VStack(spacing: ProgramsWeb.none) {
                HStack(spacing: ProgramsWeb.none) {
                    ForEach(Array(buckets.blocks.enumerated()), id: \.element.id) { idx, block in
                        let selected = activeBlock?.id == block.id
                        let empty = block.dates.isEmpty
                        let blockHex = block.color ?? ProgramsWeb.defaultBlockHex
                        let labelColor = Color(hex: ThemeColors.adapt(blockHex, dark: dark, minContrast: ProgramsWeb.minContrast))
                        if idx > 0 { Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline) }
                        Button {
                            if let first = block.dates.first { planDate = first }
                        } label: {
                            FGText(block.name, size: .xs, weight: selected ? .semibold : .medium)
                                .foregroundStyle(empty ? AnyShapeStyle(Palette.textMuted) : AnyShapeStyle(labelColor))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, minHeight: ProgramsWeb.compactButtonHeight)
                                .padding(.horizontal, ProgramsWeb.toolbarGap)
                                .background(selected ? AnyShapeStyle(ColorMix(.hex(blockHex), 16, "color-bg-card")) : AnyShapeStyle(Palette.card))
                                .opacity(empty ? ProgramsWeb.emptyBucketOpacity : 1)
                        }
                        .buttonStyle(BareButtonStyle())
                        .disabled(empty)
                    }
                    if !buckets.outside.isEmpty {
                        Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline)
                        Button {
                            if let first = buckets.outside.first { planDate = first }
                        } label: {
                            FGText("Outside blocks", size: .xs, weight: activeOutside ? .semibold : .medium)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, ProgramsWeb.navPadding)
                                .frame(minHeight: ProgramsWeb.compactButtonHeight)
                                .background(activeOutside ? AnyShapeStyle(ColorMix("color-brand-primary", 18, "color-bg-card")) : AnyShapeStyle(Palette.card))
                        }
                        .buttonStyle(BareButtonStyle())
                    }
                }
                .frame(height: ProgramsWeb.compactButtonHeight)

                if let activeBlock, !activeBlock.weeks.isEmpty {
                    let blockHex = activeBlock.color ?? ProgramsWeb.defaultBlockHex
                    Rectangle()
                        .fill(Color(hex: ThemeColors.adapt(blockHex, dark: dark)).opacity(ProgramsWeb.subtleBorderOpacity))
                        .frame(height: ProgramsWeb.hairline)
                    HStack(spacing: ProgramsWeb.none) {
                        ForEach(Array(activeBlock.weeks.enumerated()), id: \.element.id) { wIdx, week in
                            let weekSelected = week.start <= chosen && chosen <= week.end
                            let empty = week.dates.isEmpty
                            if wIdx > 0 { Rectangle().fill(Palette.border).frame(width: ProgramsWeb.hairline) }
                            Button {
                                if let first = week.dates.first { planDate = first }
                            } label: {
                                FGText("W\(week.index)", size: .xxs, tone: empty ? .muted : .primary, weight: weekSelected ? .semibold : .normal)
                                    .frame(maxWidth: .infinity, minHeight: ProgramsWeb.weekStripHeight)
                                    .background(weekSelected ? AnyShapeStyle(ColorMix(.hex(blockHex), 16, "color-bg-card")) : AnyShapeStyle(Palette.cardAlt))
                                    .opacity(empty ? ProgramsWeb.disabledOpacity : 1)
                            }
                            .buttonStyle(BareButtonStyle())
                            .disabled(empty)
                        }
                    }
                    .frame(height: ProgramsWeb.weekStripHeight)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius))
            .overlay(RoundedRectangle(cornerRadius: ProgramsWeb.footerRadius).strokeBorder(Palette.border, lineWidth: ProgramsWeb.hairline))
        }
    }
}
