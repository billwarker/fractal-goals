import FractalDesign
import SwiftUI

/// The web's Button atom, measured (ComponentSpecs "button.<variant>.<size>", a chip's ".active" when on). The
/// web measures the five main variants at sm, md and lg, chip, dangerOutline and link at sm, and secondary at xs:
/// other combinations have no spec.
/// @web atoms/Button
struct FGButtonStyle: ButtonStyle {
    /// The measured specimen; a size the web doesn't measure for this variant takes its sm (a Debug build stops
    /// on it; apple/scripts/check-native-reuse.mjs fails on it), so a Release build never traps drawing a button.
    static func spec(variant: Variant, size: Size, active: Bool) -> ComponentSpec {
        let suffix = variant == .chip && active ? ".active" : ""
        if let spec = ComponentSpecs.all["button.\(variant.rawValue).\(size.rawValue)\(suffix)"] { return spec }
        assertionFailure("No button.\(variant.rawValue).\(size.rawValue) spec")
        return ComponentSpecs.all["button.\(variant.rawValue).sm\(suffix)"] ?? ComponentSpecs.named("button.primary.md")
    }

    enum Variant: String, CaseIterable { case primary, secondary, success, danger, ghost, chip, dangerOutline, link }
    enum Size: String, CaseIterable { case xs, sm, md, lg }

    var variant: Variant = .primary
    var size: Size = .md
    var fullWidth = false
    /// Optional minimum control height override (e.g. 44pt mobile footer buttons in GoalPickerModal).
    var minHeight: CGFloat? = nil
    /// Optional corner radius override (e.g. 6pt footer buttons in GoalPicker.module.css).
    var cornerRadius: CGFloat? = nil
    /// Optional disabled opacity override (e.g. 0.55 in GoalPicker.module.css).
    var disabledOpacity: Double? = nil
    /// A chip that's on (`active`, aria-pressed on the web).
    var active = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let box = Self.spec(variant: variant, size: size, active: active).root
        configuration.label
            .specLabel(box)
            .lineLimit(1)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: minHeight)
            .specFrame(box, .control, radius: cornerRadius)
            .contentShape(Rectangle())
            // The web nudges a pressed button down a point and dims a disabled one.
            .offset(y: configuration.isPressed ? 1 : 0)
            .compositingGroup()
            .opacity(enabled ? 1 : (disabledOpacity ?? ComponentSpecs.buttonPrimaryMdDisabled.root.opacity))
    }
}

/// The web's IconButton atom: a square, icon-only button. Give it an accessibility label.
/// @web atoms/IconButton
/// @web atoms/CloseButton
/// @web atoms/RemoveButton
/// @web atoms/DisclosureButton
struct FGIconButtonStyle: ButtonStyle {
    enum Variant: String, CaseIterable { case ghost, plain, subtle, danger }
    enum Size: String, CaseIterable { case sm, md, lg }

    var variant: Variant = .ghost
    var size: Size = .md
    var dimension: CGFloat? = nil
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let box = ComponentSpecs.named("iconButton.\(variant.rawValue).\(size.rawValue)").root
        let w = dimension ?? box.width
        let h = dimension ?? box.height
        configuration.label
            .foregroundStyle(box.foreground)
            .frame(width: w, height: h)
            .background(box.background, in: RoundedRectangle(cornerRadius: box.radius))
            .overlay {
                if let border = box.border, !border.isClear {
                    RoundedRectangle(cornerRadius: box.radius).strokeBorder(border, lineWidth: box.borderWidth)
                }
            }
            .contentShape(Rectangle())
            .compositingGroup()
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : ComponentSpecs.buttonPrimaryMdDisabled.root.opacity)
    }
}

/// The web's HeaderButton: the compact buttons in page headers and footers.
/// @web layout/HeaderButton
struct FGHeaderButtonStyle: ButtonStyle {
    enum Variant: String, CaseIterable { case secondary, primary, tertiary, danger }

    var variant: Variant = .secondary
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let box = ComponentSpecs.named("headerButton.\(variant.rawValue)").root
        configuration.label
            .specLabel(box)
            .lineLimit(1)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .specFrame(box, .control)
            .contentShape(Rectangle())
            .compositingGroup()
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : ComponentSpecs.buttonPrimaryMdDisabled.root.opacity)
    }
}

/// A one-line button drawn from a single measured specimen: the web's smaller button components, each
/// with its own CSS.
/// @web atoms/DeleteButton
/// @web atoms/AddItemButton
/// @web common/SidePaneHeaderButton
struct FGSpecButtonStyle: ButtonStyle {
    /// The measured button: a specimen's root, or a part of a larger one (a page footer's button).
    let box: SpecBox
    var fullWidth = false
    var alignment: Alignment = .center
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .specLabel(box)
            .lineLimit(1)
            .frame(maxWidth: fullWidth ? .infinity : nil, alignment: alignment)
            .specFrame(box, .control)
            .contentShape(Rectangle())
            .offset(y: configuration.isPressed ? 1 : 0)
            .compositingGroup()
            .opacity(enabled ? 1 : ComponentSpecs.buttonPrimaryMdDisabled.root.opacity)
    }
}

/// The web's CardCornerActionButton: a small round icon button in a card's corner.
/// @web common/CardCornerActionButton
struct FGCornerActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let box = ComponentSpecs.cardCornerAction.root
        configuration.label
            .foregroundStyle(box.foreground)
            .frame(width: box.width, height: box.height)
            .background(box.background, in: Circle())
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == FGSpecButtonStyle {
    /// The web's DeleteButton: muted, outlined, small.
    static var fgDelete: FGSpecButtonStyle { FGSpecButtonStyle(box: ComponentSpecs.deleteButton.root) }
    /// The web's AddItemButton: a full-width tinted "+ Add …" row.
    static var fgAddItem: FGSpecButtonStyle { FGSpecButtonStyle(box: ComponentSpecs.addItemButton.root, fullWidth: true) }

    /// The web's SidePaneHeaderButton.
    static func fgSidePane(primary: Bool = false) -> FGSpecButtonStyle {
        FGSpecButtonStyle(box: (primary ? ComponentSpecs.sidePaneHeaderButtonPrimary : ComponentSpecs.sidePaneHeaderButtonSecondary).root)
    }
}

extension ButtonStyle where Self == FGCornerActionStyle {
    static var fgCornerAction: FGCornerActionStyle { FGCornerActionStyle() }
}

extension ButtonStyle where Self == FGButtonStyle {
    /// The web's Button atom.
    static func fg(_ variant: FGButtonStyle.Variant = .primary, size: FGButtonStyle.Size = .md, fullWidth: Bool = false,
                   minHeight: CGFloat? = nil, cornerRadius: CGFloat? = nil, disabledOpacity: Double? = nil, active: Bool = false) -> FGButtonStyle {
        FGButtonStyle(variant: variant, size: size, fullWidth: fullWidth, minHeight: minHeight, cornerRadius: cornerRadius, disabledOpacity: disabledOpacity, active: active)
    }
}

extension ButtonStyle where Self == FGIconButtonStyle {
    /// The web's IconButton atom.
    static func fgIcon(_ variant: FGIconButtonStyle.Variant = .ghost, size: FGIconButtonStyle.Size = .md,
                       dimension: CGFloat? = nil) -> FGIconButtonStyle {
        FGIconButtonStyle(variant: variant, size: size, dimension: dimension)
    }
}

extension ButtonStyle where Self == FGHeaderButtonStyle {
    /// The web's HeaderButton.
    static func fgHeader(_ variant: FGHeaderButtonStyle.Variant = .secondary, fullWidth: Bool = false) -> FGHeaderButtonStyle {
        FGHeaderButtonStyle(variant: variant, fullWidth: fullWidth)
    }
}
