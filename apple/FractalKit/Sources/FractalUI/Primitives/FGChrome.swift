import FractalDesign
import FractalFeatures
import SwiftUI

/// The web's SidePaneHeader: a title and subtitle with actions on the right, atop a side pane or sheet.
/// @web common/SidePaneHeader
struct FGSidePaneHeader<Actions: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        let spec = ComponentSpecs.sidePaneHeader
        let titleBox = spec[part: "title"] ?? spec.root
        let subtitleBox = spec[part: "subtitle"] ?? spec.root
        let actionsBox = spec[part: "actions"] ?? spec.root
        HStack(alignment: .top, spacing: spec.root.gap ?? 0) {
            VStack(alignment: .leading, spacing: titleBox.space(to: subtitleBox)) {
                Text(title).specText(titleBox).accessibilityAddTraits(.isHeader)
                if let subtitle { Text(subtitle).specText(subtitleBox) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: actionsBox.gap ?? 0) { actions }
        }
        .specFrame(spec.root)
    }
}

/// The web's PageHeader at phone width: the title, then the page's actions beneath it. (Phones don't show
/// its subtitle.)
/// @web layout/PageHeader
struct FGPageHeader<Actions: View>: View {
    let title: String
    @ViewBuilder var actions: Actions

    var body: some View {
        let spec = ComponentSpecs.pageHeader
        let titleBox = spec[part: "title"] ?? spec.root
        let actionsBox = spec[part: "actions"] ?? spec.root
        VStack(alignment: .leading, spacing: titleBox.space(to: actionsBox)) {
            Text(title).specText(titleBox).accessibilityAddTraits(.isHeader)
            HStack(spacing: actionsBox.gap ?? 0) { actions }
                .padding(.bottom, actionsBox.padding.bottom)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .specFrame(spec.root)
    }
}

/// The web's MobilePageFooter: the bar along the bottom holding the page's pane toggle.
/// @web layout/MobilePageFooter
struct FGMobilePageFooter: View {
    let label: String
    let expanded: Bool
    let action: () -> Void

    var body: some View {
        let spec = ComponentSpecs.mobilePageFooter
        let box = spec.root
        let button = spec[part: "button"] ?? box
        Button(label, action: action)
            .buttonStyle(FGSpecButtonStyle(box: button, fullWidth: true))
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .padding(.top, box.padding.top + box.borderWidth)
            .padding(.horizontal, box.padding.leading)
            .padding(.bottom, box.padding.bottom)
            .frame(maxWidth: .infinity)
            .background { Rectangle().fill(box.background).specShadow(box.shadow).ignoresSafeArea(edges: .bottom) }
            .overlay(alignment: .top) {
                if let border = box.border { Rectangle().fill(border).frame(height: box.borderWidth) }
            }
    }
}

/// The web's SheetHandle: the grab bar atop a bottom sheet.
/// @web layout/SheetHandle
struct FGSheetHandle: View {
    var body: some View {
        let box = ComponentSpecs.sheetHandle.root
        Capsule().fill(box.background).frame(width: box.width, height: box.height).accessibilityHidden(true)
    }
}

/// The web's ActionToast: a message with one action (Undo) and a dismiss button.
/// @web atoms/ActionToast
struct FGActionToast: View {
    let message: String
    var details: String?
    var actionLabel: String?
    var action: (() -> Void)?
    let dismiss: () -> Void

    var body: some View {
        let spec = ComponentSpecs.actionToastInfo
        let messageBox = spec[part: "message"] ?? spec.root
        let actionBox = spec[part: "action"] ?? spec.root
        let closeBox = spec[part: "close"] ?? spec.root
        HStack(spacing: spec.root.gap ?? 0) {
            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                Text(message).specText(messageBox)
                if let details { FGText(details, size: .xs, tone: .secondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let actionLabel, let action {
                Button(actionLabel) { dismiss(); action() }.buttonStyle(FGSpecButtonStyle(box: actionBox))
            }
            Button(action: dismiss) {
                Text("×").specText(closeBox).padding(.horizontal, closeBox.padding.leading)
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel("Dismiss")
        }
        .specFrame(spec.root)
        .accessibilityElement(children: .contain)
    }
}

/// The footers on screen, which the toast sits above. A page or panel without one leaves it at the screen's foot.
@MainActor @Observable
final class ToastFoot {
    static let shared = ToastFoot()
    private var footers: [UUID: CGFloat] = [:]
    var height: CGFloat { footers.values.max() ?? 0 }

    func set(_ height: CGFloat?, for id: UUID) {
        if footers[id] != height { footers[id] = height }
    }
}

private struct RaisesToast: ViewModifier {
    let active: Bool
    @Environment(\.mainPageShown) private var pageShown
    @State private var id = UUID()
    @State private var height: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            .onChange(of: active && pageShown ? height : nil, initial: true) { _, next in ToastFoot.shared.set(next, for: id) }
            .onDisappear { ToastFoot.shared.set(nil, for: id) }
    }
}

extension View {
    /// Marks a footer the toast must sit above while it is on screen.
    func raisesToast(_ active: Bool = true) -> some View { modifier(RaisesToast(active: active)) }
}

/// The app's one toast, along the foot of the screen, or just above the footer showing there, whose buttons stay in
/// reach (AppToaster, bottom-center).
/// @web common/AppToaster
struct ToastHost: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Web {
        static let margin: CGFloat = 16 // web: client/src/components/atoms/ActionToast.module.css .toast (100vw - 32px)
        static let maxWidth: CGFloat = 420 // web: client/src/components/atoms/ActionToast.module.css .toast
        static let fade: Double = 0.2 // web: client/src/components/atoms/ActionToast.module.css .toast transition
    }

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = app.toast {
                FGActionToast(message: toast.message, details: toast.details, actionLabel: toast.actionLabel, action: toast.action,
                              dismiss: { app.dismiss(toast.id) })
                    .frame(maxWidth: Web.maxWidth)
                    .padding(.horizontal, Web.margin)
                    .padding(.bottom, ToastFoot.shared.height + Web.margin)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                    .id(toast.id)
                    .onAppear { AccessibilityNotification.Announcement(toast.message).post() }
            }
        }
        .animation(.easeOut(duration: Web.fade), value: app.toast?.id)
        .animation(reduceMotion ? nil : .easeOut(duration: Web.fade), value: ToastFoot.shared.height)
    }
}

/// The web's SmartBadge: S M A R T, each met letter in the goal's colour, the border too once all are met.
/// @web atoms/SmartBadge
struct FGSmartBadge: View {
    /// Whether each of Specific, Measurable, Achievable, Reviewed and Time-bound is met.
    let met: [Bool]
    /// The goal's colour, "#rrggbb".
    let color: String

    var body: some View {
        let spec = met.allSatisfy { $0 } ? ComponentSpecs.smartBadgeAll : ComponentSpecs.smartBadgePartial
        let box = spec.root
        let letter = ComponentSpecs.smartBadgePartial[part: "met"] ?? box
        let unmet = ComponentSpecs.smartBadgePartial[part: "unmet"] ?? box
        let tint = Color(hex: color)
        HStack(spacing: box.gap ?? 0) {
            ForEach(Array(zip(["S", "M", "A", "R", "T"], met)), id: \.0) { item, isMet in
                Text(item).font(letter.font).tracking(box.letterSpacing ?? 0)
                    .foregroundStyle(isMet ? AnyShapeStyle(tint) : AnyShapeStyle(unmet.foreground))
            }
        }
        .padding(.horizontal, box.padding.leading + box.borderWidth)
        .frame(minHeight: box.height)
        .background(box.background, in: Capsule())
        .overlay(Capsule().strokeBorder(met.allSatisfy { $0 } ? AnyShapeStyle(tint) : AnyShapeStyle(box.border ?? .clear),
                                        lineWidth: box.borderWidth))
        .accessibilityElement()
        .accessibilityLabel("SMART: \(zip(["S", "M", "A", "R", "T"], met).filter(\.1).map(\.0).joined())")
    }
}

/// The web's GoalNameBadge: a goal's icon and name in a pill tinted with its colour.
/// @web common/GoalNameBadge
struct FGGoalNameBadge: View {
    let name: String
    /// "#rrggbb".
    let color: String
    var shape: String?
    var isSmart = false
    var completed = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let spec = ComponentSpecs.goalNameBadge
        let box = spec.root
        let icon = spec[part: "icon"] ?? box
        let label = spec[part: "name"] ?? box
        let pill = RoundedRectangle(cornerRadius: box.radius)
        HStack(alignment: .top, spacing: box.gap ?? 0) {
            GoalIcon(shape: shape, color: Color(hex: color),
                     secondaryColor: Palette.card.color(dark: scheme == .dark), isSmart: isSmart, size: icon.width)
                .padding(.top, icon.y - box.padding.top - box.borderWidth)
            Text(name).specText(label)
        }
        .padding(EdgeInsets(top: box.padding.top + box.borderWidth, leading: box.padding.leading + box.borderWidth,
                            bottom: box.padding.bottom + box.borderWidth, trailing: box.padding.trailing + box.borderWidth))
        .background(ColorMix(.hex(color), 12, "color-bg-card"), in: pill)
        .overlay(pill.strokeBorder(ColorMix(.hex(color), 45, "color-border"), lineWidth: box.borderWidth))
        .opacity(completed ? 0.65 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// The web's TagChipPicker: every tag as a chip; selected ones tinted with the tag's colour.
/// @web common/TagChipPicker
struct FGTagChipPicker: View {
    struct Tag: Identifiable, Hashable {
        let id: String
        let name: String
        /// "#rrggbb", or nil for the default.
        var color: String?
    }

    let tags: [Tag]
    @Binding var selection: Set<String>

    var body: some View {
        let spec = ComponentSpecs.tagChipPicker
        let chip = spec[part: "chip"] ?? spec.root
        let selected = spec[part: "selected"] ?? chip
        let gap = chip.space(toRight: selected)
        FlowLayout(spacing: gap, lineSpacing: gap) {
            ForEach(tags) { tag in
                let on = selection.contains(tag.id)
                let box = on ? selected : chip
                let tint: ColorMix.Source = tag.color.map { .hex($0) } ?? (on ? "color-brand-primary" : "color-border")
                Button {
                    if on { selection.remove(tag.id) } else { selection.insert(tag.id) }
                } label: {
                    Text(tag.name)
                        .specLabel(box)
                        .lineLimit(1)
                        .padding(.horizontal, box.padding.leading + box.borderWidth)
                        .frame(minHeight: box.height)
                        .background(on ? AnyShapeStyle(ColorMix(tint, 22, "transparent")) : AnyShapeStyle(.clear), in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? AnyShapeStyle(ColorMix(tint, 100, "transparent"))
                                                         : AnyShapeStyle(ColorMix(tint, 55, "color-border")), lineWidth: box.borderWidth))
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The web's Radio atom: the browser's radio in the brand colour (accent-color), with its label.
/// @web atoms/Radio
struct FGRadioStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    /// Chrome's own form-control colours, as measured from its radio (no design token sets them).
    private enum Browser {
        static let fill = SpecColor(token: nil, light: 0xFFFFFFFF, dark: 0x3B3B3BFF)
        static let ring = SpecColor(token: nil, light: 0x767676FF, dark: 0x858585FF)
    }

    func makeBody(configuration: Configuration) -> some View {
        let spec = configuration.isOn ? ComponentSpecs.radioChecked : ComponentSpecs.radioUnchecked
        let control = spec[part: "control"] ?? spec.root
        Button {
            configuration.isOn = true
        } label: {
            HStack(spacing: spec.root.gap ?? 0) {
                // Chrome's proportions: a ring a twelfth of the control, a gap an eighth, then the dot.
                ZStack {
                    Circle().fill(Browser.fill)
                    if configuration.isOn {
                        Circle().strokeBorder(Palette.brand, lineWidth: control.width / 12)
                        Circle().fill(Palette.brand).padding(control.width / 12 + control.width / 8)
                    } else {
                        Circle().strokeBorder(Browser.ring, lineWidth: control.width / 16)
                    }
                }
                .frame(width: control.width, height: control.height)
                configuration.label.specText(spec.root)
            }
        }
        .buttonStyle(BareButtonStyle())
        .compositingGroup()
        .opacity(enabled ? 1 : 0.6)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

extension ToggleStyle where Self == FGRadioStyle {
    static var fgRadio: FGRadioStyle { FGRadioStyle() }
}

/// The web's Linkify: text with its web addresses as links, in the brand colour and a medium weight.
/// @web atoms/Linkify
struct FGLinkText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        let spec = ComponentSpecs.linkify
        let link = spec[part: "link"] ?? spec.root
        // Inline on the web: its box is the text's own height, not the line's.
        Text(Self.linked(text, font: link.font)).specLabel(spec.root).modifier(LinkTint(link: link.foreground))
    }

    static func linked(_ text: String, font: Font) -> AttributedString {
        var result = AttributedString(text)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return result }
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let url = match.url, let range = Range(match.range, in: text),
                  let start = AttributedString.Index(range.lowerBound, within: result),
                  let end = AttributedString.Index(range.upperBound, within: result) else { continue }
            result[start..<end].link = url
            result[start..<end].font = font
        }
        return result
    }
}

/// Links in the theme's brand colour.
private struct LinkTint: ViewModifier {
    let link: SpecColor
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.tint(link.color(dark: scheme == .dark))
    }
}

/// The web's ProgramName: a program's name in its colour.
/// @web atoms/ProgramName
struct FGProgramName: View {
    let name: String
    /// "#rrggbb".
    let color: String

    var body: some View {
        Text(name).specLabel(ComponentSpecs.programName.root).foregroundStyle(Color(hex: color))
    }
}

extension SpecBox {
    /// The space from this part's right edge to another's left: the gap between items in a row.
    func space(toRight next: SpecBox) -> Double { next.x - (x + width) }
}

/// The web's PanningText: text that fits stays still; text that overflows pans to its end and back,
/// holding at each end (atoms/PanningText.jsx and its keyframes), still when motion is reduced.
/// @web atoms/PanningText
struct FGPanningText: View {
    let text: String
    /// A heading's own type (the goal header's title); the colour is the caller's. Else the atom's spec.
    var font: Font?
    @Environment(\.fgStill) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var overflow: CGFloat = 0

    init(_ text: String, font: Font? = nil) {
        self.text = text
        self.font = font
    }

    @ViewBuilder private func styled(_ line: Text) -> some View {
        if let font { line.font(font) } else { line.specText(ComponentSpecs.panningText.root) }
    }

    var body: some View {
        // Reserve time to read both ends, with a gentle speed for longer text.
        let duration = max(8, overflow / 14)
        styled(Text(text))
            .lineLimit(1)
            .fixedSize()
            .keyframeAnimator(initialValue: CGFloat.zero, repeating: overflow > 0 && !still && !reduceMotion) { content, x in
                content.offset(x: x)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(0, duration: duration * 0.15)
                    LinearKeyframe(-overflow, duration: duration * 0.35)
                    LinearKeyframe(-overflow, duration: duration * 0.15)
                    LinearKeyframe(0, duration: duration * 0.35)
                }
            }
            // The overflow is measured after the text first lays out (0 until then), and the animator only reads
            // `repeating` when it starts: restart it once the overflow is known (or changes).
            .id(overflow)
            // No wider than the space it's offered: the text keeps its full width inside, panning over it.
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            .background {
                // How far the text runs past the space it has.
                GeometryReader { viewport in
                    styled(Text(text)).lineLimit(1).fixedSize().hidden()
                        .onGeometryChange(for: CGFloat.self, of: { max(0, $0.size.width - viewport.size.width) }) { overflow = $0 }
                }
            }
            .accessibilityLabel(text)
    }
}
