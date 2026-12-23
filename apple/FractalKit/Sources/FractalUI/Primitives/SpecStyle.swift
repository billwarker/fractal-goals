import FractalDesign
import SwiftUI

// The shared layer under the primitives (planning/iphone-component-parity-system-2026-11-30.md §3): each
// primitive draws a web component from its measured spec (ComponentSpecs), never from literals.

extension ComponentSpecs {
    /// A specimen by gallery id. The primitives and the gallery name the same ids, so a missing one is a
    /// programming error (run `npm run parity:specs`): a Debug build stops on it, and a Release build draws one of
    /// its family instead of crashing (SpecCoverageTests and check-native-reuse.mjs catch it before then).
    static func named(_ id: String) -> ComponentSpec {
        if let spec = all[id] { return spec }
        assertionFailure("No component spec \(id): run npm run parity:specs in client/")
        let family = id.split(separator: ".").first.map(String.init) ?? id
        let kin = all.keys.filter { $0.hasPrefix("\(family).") }.sorted()
        return (kin.first.flatMap { all[$0] }) ?? all["button.primary.md"] ?? all.values.first!
    }
}

/// How a measured box takes its height.
enum SpecLayout {
    /// One line of a control (button, badge, tab): the web's measured height, centred, growing with
    /// Dynamic Type.
    case control
    /// Padding on every side around content that sizes itself.
    case container
}

private struct SpecFrame: ViewModifier {
    let box: SpecBox
    let layout: SpecLayout
    var radius: CGFloat? = nil
    @Environment(\.isEnabled) private var enabled

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? box.radius)
        // The web's boxes are border-box: a border, even a transparent one, takes its width inside the box.
        let inset = box.borderWidth
        return content
            .padding(.leading, box.padding.leading + inset)
            .padding(.trailing, box.padding.trailing + inset)
            .padding(.top, layout == .container ? box.padding.top + inset : 0)
            .padding(.bottom, layout == .container ? box.padding.bottom + inset : 0)
            .frame(minHeight: layout == .control ? box.height : box.minHeight.map { $0 > 0 ? $0 : 0 })
            .background {
                shape.fill(box.background).specShadow(box.shadow)
            }
            .overlay {
                if let border = box.border, box.borderWidth > 0, !border.isClear {
                    shape.strokeBorder(border, lineWidth: box.borderWidth)
                }
            }
            // CSS fades an element as one layer; SwiftUI fades each child unless they're composited first.
            .compositingGroup()
            .opacity(box.opacity)
    }
}

/// The web's box-shadow. CSS blur is twice SwiftUI's radius; spread has no SwiftUI equivalent.
private struct SpecShadowModifier: ViewModifier {
    let shadow: SpecShadow?
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if let shadow {
            content.shadow(color: shadow.color.color(dark: scheme == .dark), radius: shadow.blur / 2, x: shadow.x, y: shadow.y)
        } else {
            content
        }
    }
}

extension View {
    func specShadow(_ shadow: SpecShadow?) -> some View { modifier(SpecShadowModifier(shadow: shadow)) }
}

private struct SpecText: ViewModifier {
    let box: SpecBox
    var foreground: SpecColor? = nil

    func body(content: Content) -> some View {
        // The web gives every line its full line height, half the difference above the text and half
        // below; tighter than the font's own, the box shrinks.
        content
            .font(box.font)
            .tracking(box.letterSpacing ?? 0)
            .foregroundStyle(foreground ?? box.foreground)
            .lineSpacing(box.lineSpacing)
            .padding(.vertical, box.leading / 2)
    }
}

extension View {
    /// Draws this as the web draws a measured box: padding, height, fill, border, radius and opacity.
    func specFrame(_ box: SpecBox, _ layout: SpecLayout = .container, radius: CGFloat? = nil) -> some View {
        modifier(SpecFrame(box: box, layout: layout, radius: radius))
    }

    /// Sets text as the web sets it in a measured box: typeface, size, weight, colour and line height.
    func specText(_ box: SpecBox, foreground: SpecColor? = nil) -> some View {
        modifier(SpecText(box: box, foreground: foreground))
    }

    /// Type and colour only, for a one-line control whose height the box sets.
    func specLabel(_ box: SpecBox) -> some View {
        font(box.font).tracking(box.letterSpacing ?? 0).foregroundStyle(box.foreground)
    }

    /// `font-family: var(--font-family-mono)`: a clock's digits, which keep their width as they change.
    func timeText(size: CGFloat) -> some View {
        font(.system(size: size, design: .monospaced)).monospacedDigit()
    }
}

/// A button that draws only its label: the primitives own every pixel. (`.plain` dims a disabled label
/// itself, on top of the web's own opacity.)
struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(Rectangle())
    }
}

/// One of the web's line icons (WebIcons), drawn from its own path data in the current foreground style.
/// @web atoms/AppIcons
/// @web atoms/CheckIcon
/// @web atoms/ChevronIcon
/// @web atoms/CloseIcon
/// @web atoms/CompletionCheckIcon
/// @web atoms/CreateNoteIcon
/// @web atoms/EditIcon
/// @web atoms/ExpandIcon
/// @web atoms/LinkIcon
/// @web atoms/PlusIcon
/// @web atoms/TrashIcon
struct FGIcon: View {
    let icon: LineIcon
    var size: Double?
    var strokeWidth: Double?
    var rotation: Angle = .zero

    init(_ icon: LineIcon, size: Double? = nil, strokeWidth: Double? = nil, rotation: Angle = .zero) {
        self.icon = icon
        self.size = size
        self.strokeWidth = strokeWidth
        self.rotation = rotation
    }

    var body: some View {
        let side = size ?? icon.size
        let scale = side / 24
        ZStack {
            ForEach(Array(icon.paths.enumerated()), id: \.offset) { _, stroke in
                let width = (stroke.width ?? strokeWidth ?? icon.strokeWidth) * scale
                // The web's solid icons have no outline (`fill="currentColor" strokeWidth={0}`).
                if width == 0 {
                    IconPath(data: stroke.d).fill()
                } else {
                    IconPath(data: stroke.d).stroke(style: StrokeStyle(
                        lineWidth: width, lineCap: icon.round ? .round : .square, lineJoin: icon.round ? .round : .miter))
                }
            }
        }
        .frame(width: side, height: side)
        .rotationEffect(rotation)
        .accessibilityHidden(true)
    }
}

private struct IconPath: Shape {
    let data: String

    func path(in rect: CGRect) -> Path {
        SVGPath.parse(data).applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

/// A row of items sharing out its width as the web's flex rows do: `.equal` splits the offered width
/// evenly, `.hug` gives each the widest item's width, `.grow` gives each its own width plus an even share
/// of what's left, `.flex` splits the width evenly but never narrower than an item's own (`flex: 1`).
struct ShareRow: Layout {
    enum Mode { case equal, hug, grow, flex }
    let mode: Mode
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let widths = self.widths(proposal: proposal, subviews: subviews)
        let height = subviews.indices.map { subviews[$0].sizeThatFits(ProposedViewSize(width: widths[$0], height: nil)).height }.max() ?? 0
        return CGSize(width: widths.reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let widths = self.widths(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        var x = bounds.minX
        for index in subviews.indices {
            subviews[index].place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: widths[index], height: bounds.height))
            x += widths[index] + spacing
        }
    }

    private func widths(proposal: ProposedViewSize, subviews: Subviews) -> [CGFloat] {
        guard !subviews.isEmpty else { return [] }
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        let gaps = spacing * CGFloat(subviews.count - 1)
        let available = proposal.width.map { $0 - gaps }
        switch mode {
        case .hug:
            return Array(repeating: ideal.max() ?? 0, count: subviews.count)
        case .equal:
            guard let available else { return Array(repeating: ideal.max() ?? 0, count: subviews.count) }
            return Array(repeating: available / CGFloat(subviews.count), count: subviews.count)
        case .grow:
            guard let available else { return ideal }
            let share = max(0, available - ideal.reduce(0, +)) / CGFloat(subviews.count)
            return ideal.map { $0 + share }
        case .flex:
            guard let available else { return ideal }
            // An item wider than an even share keeps its width; the others split what that leaves.
            var kept = Set<Int>()
            while true {
                let share = (available - kept.reduce(0) { $0 + ideal[$1] }) / CGFloat(max(1, ideal.count - kept.count))
                let wider = ideal.indices.filter { !kept.contains($0) && ideal[$0] > share }
                if wider.isEmpty { return ideal.indices.map { kept.contains($0) ? ideal[$0] : share } }
                kept.formUnion(wider)
            }
        }
    }
}

/// Marks an overlay's panel for the surface recipes (tests/fixtures/surface_recipes.json): in UI tests only,
/// an element exactly the panel's size named `parity.<kind>`, so the runner reads the panel's own frame.
private struct ParitySurface: ViewModifier {
    /// None: not a surface now (a card that isn't the chosen one).
    let kind: String?
    static let testing = ProcessInfo.processInfo.arguments.contains("--ui-testing")

    func body(content: Content) -> some View {
        if Self.testing, let kind {
            content
                .background {
                    // The panel's own layout frame on screen, as the element's value (an accessibility frame can
                    // take in a child's enlarged touch area or the layer around it). Behind the content, so the
                    // panel's controls stay hittable.
                    GeometryReader { box in
                        let frame = box.frame(in: .global)
                        Color.clear.allowsHitTesting(false)
                            .accessibilityElement()
                            .accessibilityLabel(kind)
                            .accessibilityValue("\(frame.minX),\(frame.minY),\(frame.width),\(frame.height)")
                            .accessibilityIdentifier("parity.\(kind)")
                    }
                }
                // A group holding the panel's elements (and the marker), so the recipe driver lists only what's in
                // the panel, not the page behind it. Only in UI tests: it changes nothing VoiceOver reads.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("parity.panel.\(kind)")
        } else {
            content
        }
    }
}

extension View {
    func paritySurface(_ kind: String?) -> some View { modifier(ParitySurface(kind: kind)) }

    /// Marks a part of a page for the recipes (`surface: "region"`), as the web's `data-parity-region` does:
    /// measured, listed and captured as an overlay is, as `parity.region.<name>`. In UI tests only.
    func parityRegion(_ name: String?) -> some View { paritySurface(name.map { "region.\($0)" }) }

    /// A finger's reach around a control drawn smaller than 44pt (the web's coarse-pointer hit areas): taps within
    /// `inset` of it do `action`, while the control itself, and what VoiceOver and the recipes read, keep its
    /// drawn size (a larger `contentShape` would grow its accessibility frame too).
    func touchArea(_ inset: CGFloat, action: @escaping () -> Void) -> some View {
        background {
            Color.clear
                .padding(-inset)
                .contentShape(Rectangle())
                .onTapGesture(perform: action)
                .accessibilityHidden(true)
        }
    }
}

extension View {
    /// A tap that VoiceOver can perform too: `onTapGesture` alone gives assistive technology (and the recipe
    /// driver, apple/App/Sources/RecipeDriver.swift) nothing to activate. Only on a view with no controls in it:
    /// an accessibility action passes down to the elements inside and overrides their buttons. For a card, tap
    /// the card and put `.accessibilityAction(.default, …)` on its name (CatalogueCard). A backdrop's
    /// tap-to-close, hidden from accessibility, keeps `onTapGesture`.
    func onActivate(perform action: @escaping () -> Void) -> some View {
        onTapGesture(perform: action).accessibilityAction(.default, action)
    }
}

extension View {
    /// A scroll lowers the keyboard as it's dragged. Once per page and per modal. (Done is KeyboardBar's.)
    func scrollLowersKeyboard() -> some View {
        #if os(iOS)
        scrollDismissesKeyboard(.interactively)
        #else
        self
        #endif
    }
}
