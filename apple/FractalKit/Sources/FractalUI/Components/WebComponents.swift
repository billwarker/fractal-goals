import FractalAPI
import FractalDesign
import SwiftUI

extension View {
    /// CSS `line-height`: DM Sans sets a line 1.302 of its size, so the rest is shared above and below
    /// the line and between lines.
    func lineHeight(_ size: CGFloat, _ lineHeight: CGFloat) -> some View {
        let extra = max(0, lineHeight - size * 1.302)
        return self.lineSpacing(extra).padding(.vertical, extra / 2)
    }
}

/// components/common/CompletionCheckBadge.jsx: a tick when done, bars when paused, a turning ring while
/// in progress, an empty circle otherwise.
struct CompletionCheckBadge: View {
    let checked: Bool
    var inProgress = false
    var paused = false
    var label: String?

    var body: some View {
        let tone: (fill: ColorMix, border: ColorMix, mark: AnyShapeStyle) =
            paused ? (ColorMix("color-warning", 18, "transparent"), ColorMix("color-warning", 62, "transparent"),
                      AnyShapeStyle(ThemeColor("color-warning")))
            : checked ? (ColorMix("color-brand-success", 16, "transparent"), ColorMix("color-brand-success", 55, "transparent"),
                         AnyShapeStyle(Palette.success))
            : inProgress ? (ColorMix("color-brand-primary", 16, "transparent"), ColorMix("color-brand-primary", 58, "transparent"),
                            AnyShapeStyle(Palette.brand))
            : (ColorMix("color-bg-input", 100, "transparent"), ColorMix("color-border", 100, "transparent"),
               AnyShapeStyle(Palette.textMuted))
        Circle()
            .fill(tone.fill)
            .overlay(Circle().strokeBorder(tone.border, lineWidth: 1))
            .overlay {
                if paused {
                    PauseMark().fill(tone.mark).frame(width: 18, height: 18)
                } else if inProgress {
                    ProgressRing()
                } else if checked {
                    TickMark().stroke(tone.mark, style: StrokeStyle(lineWidth: 2.4 * 18 / 24, lineCap: .square))
                        .frame(width: 18, height: 18)
                }
            }
            .frame(width: 24, height: 24)
            .accessibilityElement()
            .accessibilityLabel(label ?? (paused ? "Paused" : checked ? "Completed" : inProgress ? "In progress" : "Incomplete"))
    }

    /// CompletionCheckIcon's path in its 24-unit box.
    struct TickMark: Shape {
        func path(in rect: CGRect) -> Path {
            let scale = rect.width / 24
            var path = Path()
            path.move(to: CGPoint(x: 5.5 * scale, y: 12.25 * scale))
            path.addLine(to: CGPoint(x: 10 * scale, y: 16.75 * scale))
            path.addLine(to: CGPoint(x: 18.75 * scale, y: 7.25 * scale))
            return path
        }
    }

    struct PauseMark: Shape {
        func path(in rect: CGRect) -> Path {
            let scale = rect.width / 24
            var path = Path()
            path.addRect(CGRect(x: 8 * scale, y: 7 * scale, width: 2.8 * scale, height: 10 * scale))
            path.addRect(CGRect(x: 13.2 * scale, y: 7 * scale, width: 2.8 * scale, height: 10 * scale))
            return path
        }
    }

    /// The in-progress mark: a 14 pt ring fading round to full colour, turning every 1.25 s.
    struct ProgressRing: View {
        @State private var turning = false
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let color = Palette.brand.color(dark: scheme == .dark)
            Circle()
                .strokeBorder(AngularGradient(stops: [.init(color: color.opacity(0.24), location: 0),
                                                      .init(color: color.opacity(0.48), location: 130 / 360),
                                                      .init(color: color.opacity(0.78), location: 230 / 360),
                                                      .init(color: color, location: 318 / 360),
                                                      .init(color: color, location: 1)],
                                              center: .center, angle: .degrees(-90)), lineWidth: 2.5)
                .frame(width: 14, height: 14)
                .rotationEffect(.degrees(turning ? 360 : 0))
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) { turning = true }
                }
        }
    }
}

/// components/layout/HeaderButton.jsx at phone width: 44 pt tall, 12 pt text.
struct HeaderButton: View {
    enum Variant { case primary, secondary }

    let title: String
    var variant: Variant = .secondary
    var fill = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Metric.font(size: 12, weight: variant == .primary ? .semibold : .medium))
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(maxWidth: fill ? .infinity : nil, minHeight: 44)
                .background(variant == .primary ? Palette.card : Palette.input, in: RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.border, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// components/layout/MobilePageFooter.jsx: the bar fixed along the bottom holding the page's pane toggle.
struct MobilePageFooter: View {
    let label: String
    let expanded: Bool
    let action: () -> Void
    /// --mobile-page-footer-height without the safe area.
    static let height: CGFloat = 68

    var body: some View {
        HeaderButton(title: label, fill: true, action: action)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .padding(.top, 8)
            .padding(.horizontal, Metric.spacing("md"))
            .padding(.bottom, Metric.spacing("md"))
            .frame(height: Self.height, alignment: .top)
            .frame(maxWidth: .infinity)
            .background(Rectangle().fill(Palette.elevated).ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: 1) }
    }
}

/// components/common/SessionTemplateNameBadge.jsx: the template's name on a tint of its colour, made
/// legible in the theme (useReadableColor's mark and tinted-text roles).
struct TemplateNameBadge: View {
    let name: String
    let color: String
    var fontSize: CGFloat = 14
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        let mark = ThemeColors.adapt(color, dark: dark)
        let text = ThemeColors.adapt(color, dark: dark, minContrast: 5.5)
        Text(name)
            .font(Metric.font(size: fontSize, weight: .bold))
            .foregroundStyle(Color(hex: text))
            .lineHeight(fontSize, fontSize * 1.3)
            // The label's 1 pt, the badge's 2 pt and its border.
            .padding(.vertical, 4)
            .padding(.horizontal, 13)
            .frame(minHeight: 28)
            .background(ColorMix(.hex(mark), 10, "color-bg-card"), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: mark), lineWidth: 1))
    }
}

/// components/common/ActivityTagBadges.jsx: small tags tinted with their own colour.
struct TagBadges: View {
    let tags: [JSONValue]

    var body: some View {
        FlowLayout(spacing: 4, lineSpacing: 4) {
            ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in
                let color: ColorMix.Source = tag["color"]?.string.map { .hex($0) } ?? "color-brand-primary"
                let border: ColorMix.Source = tag["color"]?.string.map { .hex($0) } ?? "color-border"
                let archived = tag["archived"]?.bool ?? false
                Text(tag["name"]?.string ?? "")
                    .font(Metric.font(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .frame(maxWidth: 180, minHeight: 20)
                    .fixedSize(horizontal: true, vertical: false)
                    .background(ColorMix(color, 14, "transparent"), in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(ColorMix(border, 66, "color-border"), style: StrokeStyle(lineWidth: 1, dash: archived ? [3, 2] : [])))
                    .opacity(archived ? 0.72 : 1)
            }
        }
    }
}

/// index.css at 768 and below: text fields at 16 pt or more, the web's one global override of type sizes.
struct InputFont: ViewModifier {
    let size: CGFloat
    var weight: Font.Weight = .regular
    @Environment(\.viewport) private var viewport

    func body(content: Content) -> some View {
        content.font(Metric.font(size: viewport.isMobile ? max(16, size) : size, weight: weight))
    }
}

extension View {
    func inputFont(_ size: CGFloat) -> some View { modifier(InputFont(size: size)) }
}
