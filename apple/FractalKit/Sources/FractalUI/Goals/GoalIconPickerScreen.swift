import FractalDesign
import SwiftUI

// @web goals/GoalIconPickerView
/// components/goals/GoalIconPickerView.jsx: in-place goal shape picker with reflective quotes.
struct GoalIconPickerScreen: View {
    @Binding var selectedIcon: String?
    let levelDefaultIcon: String
    let accentColor: String
    let secondaryColor: String
    let isSmart: Bool
    let animated: Bool
    let isRootGoal: Bool

    private static let tightGap: CGFloat = 2 // web: client/src/components/goals/GoalIconPickerView.module.css .subheading
    private static let copyGap: CGFloat = 6 // web: client/src/components/goals/GoalIconPickerView.module.css .previewCopy
    private static let gridGap: CGFloat = 8 // web: client/src/components/goals/GoalIconPickerView.module.css .grid
    private static let previewFrameSize: CGFloat = 64 // web: client/src/components/goals/GoalIconPickerView.module.css .previewIconFrame
    private static let previewIconSize: CGFloat = 52 // web: client/src/components/goals/GoalIconPickerView.jsx
    private static let tileIconSize: CGFloat = 36 // web: client/src/components/goals/GoalIconPickerView.jsx
    private static let tileMinHeight: CGFloat = 86 // web: client/src/components/goals/GoalIconPickerView.module.css .tile
    private static let tileHorizontalPad: CGFloat = 4 // web: client/src/components/goals/GoalIconPickerView.module.css .tile
    private static let defaultDotSize: CGFloat = 6 // web: client/src/components/goals/GoalIconPickerView.module.css .defaultDot
    private static let defaultDotInset: CGFloat = 7 // web: client/src/components/goals/GoalIconPickerView.module.css .defaultDot
    private static let resetVerticalPad: CGFloat = 6 // web: client/src/components/goals/GoalIconPickerView.module.css .resetButton
    private static let previewTintOpacity: Double = 0.08 // web: client/src/components/goals/GoalIconPickerView.module.css .previewCard
    private static let previewBorderOpacity: Double = 0.35 // web: client/src/components/goals/GoalIconPickerView.module.css .previewCard
    private static let selectedTintOpacity: Double = 0.12 // web: client/src/components/goals/GoalIconPickerView.module.css .tileSelected
    private static let defaultDotOpacity: Double = 0.7 // web: client/src/components/goals/GoalIconPickerView.module.css .defaultDot

    private var normalizedDefault: String { GoalIconCatalog.normalize(levelDefaultIcon) }
    private var activeShape: String { GoalIconCatalog.normalize(selectedIcon ?? normalizedDefault) }
    private var isUsingDefault: Bool { selectedIcon == nil || GoalIconCatalog.normalize(selectedIcon ?? "") == normalizedDefault }
    private var activeInfo: GoalIconShapeInfo {
        GoalIconCatalog.info(for: activeShape)
            ?? GoalIconCatalog.shapes.first
            ?? GoalIconShapeInfo(value: "circle", label: "Circle", quote: "")
    }
    private let columns = [
        GridItem(.flexible(), spacing: Self.gridGap),
        GridItem(.flexible(), spacing: Self.gridGap),
        GridItem(.flexible(), spacing: Self.gridGap),
    ]

    var body: some View {
        let accent = Color(hex: accentColor)
        let secondary = Color(hex: secondaryColor)
        VStack(alignment: .leading, spacing: Metric.spacing("md")) {
            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                VStack(alignment: .leading, spacing: Self.tightGap) {
                    FGText("Choose goal shape", size: .md, weight: .semibold)
                    FGText(isRootGoal
                           ? "Choose the shape for this fractal's root goal."
                           : "Override this goal's icon, or keep its level default.", size: .xs, tone: .muted)
                }
                Spacer(minLength: 0)
                if !isRootGoal && !isUsingDefault {
                    Button("Reset to level default") { selectedIcon = nil }
                        .buttonStyle(FGButtonStyle(variant: .secondary, size: .sm))
                }
            }

            HStack(alignment: .top, spacing: Metric.spacing("md")) {
                ZStack {
                    RoundedRectangle(cornerRadius: Metric.radius("md"))
                        .fill(ThemeColor("color-bg-surface"))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).stroke(Palette.border, lineWidth: 1))
                    GoalIcon(shape: activeInfo.value, color: accent, secondaryColor: secondary, isSmart: isSmart, size: Self.previewIconSize, animated: isSmart && animated)
                        .frame(width: Self.previewIconSize, height: Self.previewIconSize)
                }
                .frame(width: Self.previewFrameSize, height: Self.previewFrameSize)

                VStack(alignment: .leading, spacing: Self.copyGap) {
                    HStack(spacing: Metric.spacing("xs")) {
                        FGText(activeInfo.label, size: .md, weight: .semibold)
                        if !isRootGoal && activeInfo.value == normalizedDefault {
                            FGText("Level default", size: .xs, tone: .secondary, weight: .medium)
                                .padding(.horizontal, Metric.spacing("xs"))
                                .padding(.vertical, Self.tightGap)
                                .background(ThemeColor("color-bg-surface"))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Palette.border, lineWidth: 1))
                        }
                    }
                    FGText("“\(activeInfo.quote)”", size: .sm, tone: .secondary)
                        .italic()
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Metric.spacing("md"))
            .background(accent.opacity(Self.previewTintOpacity))
            .background(ThemeColor("color-bg-card"))
            .clipShape(RoundedRectangle(cornerRadius: Metric.radius("md")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).stroke(accent.opacity(Self.previewBorderOpacity), lineWidth: 1))

            LazyVGrid(columns: columns, spacing: Metric.spacing("sm")) {
                ForEach(GoalIconCatalog.shapes, id: \.value) { shape in
                    shapeTile(shape, accent: accent, secondary: secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func shapeTile(_ shape: GoalIconShapeInfo, accent: Color, secondary: Color) -> some View {
        let isSelected = activeShape == shape.value
        let isDefault = shape.value == normalizedDefault
        ZStack(alignment: .topTrailing) {
            VStack(spacing: Metric.spacing("xs")) {
                GoalIcon(shape: shape.value, color: accent, secondaryColor: secondary, isSmart: isSmart, size: Self.tileIconSize, animated: isSmart && animated)
                    .frame(width: Self.tileIconSize, height: Self.tileIconSize)
                FGText(shape.label, size: .xs, tone: isSelected ? .primary : .secondary, weight: .medium)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: Self.tileMinHeight)
            .padding(.vertical, Metric.spacing("sm"))
            .padding(.horizontal, Self.tileHorizontalPad)

            if !isRootGoal && isDefault {
                Circle()
                    .fill(Palette.textMuted.opacity(Self.defaultDotOpacity))
                    .frame(width: Self.defaultDotSize, height: Self.defaultDotSize)
                    .padding(Self.defaultDotInset)
            }
        }
        .background(ThemeColor("color-bg-card"))
        .overlay(isSelected ? accent.opacity(Self.selectedTintOpacity) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: Metric.radius("md")))
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Metric.radius("md"))
                    .stroke(accent, lineWidth: 2)
            } else {
                RoundedRectangle(cornerRadius: Metric.radius("md"))
                    .stroke(Palette.border, lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            selectedIcon = (!isRootGoal && isDefault) ? nil : shape.value
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(shape.label)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
