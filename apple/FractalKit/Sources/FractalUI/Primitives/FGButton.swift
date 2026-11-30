import FractalDesign
import SwiftUI

/// The web's Button atom: five variants in three sizes, measured (ComponentSpecs "button.<variant>.<size>").
/// @web atoms/Button
struct FGButtonStyle: ButtonStyle {
    enum Variant: String, CaseIterable { case primary, secondary, success, danger, ghost }
    enum Size: String, CaseIterable { case sm, md, lg }

    var variant: Variant = .primary
    var size: Size = .md
    var fullWidth = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let box = ComponentSpecs.named("button.\(variant.rawValue).\(size.rawValue)").root
        configuration.label
            .specLabel(box)
            .lineLimit(1)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .specFrame(box, .control)
            .contentShape(Rectangle())
            // The web nudges a pressed button down a point and dims a disabled one.
            .offset(y: configuration.isPressed ? 1 : 0)
            .compositingGroup()
            .opacity(enabled ? 1 : ComponentSpecs.buttonPrimaryMdDisabled.root.opacity)
    }
}

/// The web's IconButton atom: a square, icon-only button. Give it an accessibility label.
/// @web atoms/IconButton
/// @web atoms/CloseButton
/// @web atoms/RemoveButton
struct FGIconButtonStyle: ButtonStyle {
    enum Variant: String, CaseIterable { case ghost, plain, subtle, danger }
    enum Size: String, CaseIterable { case sm, md, lg }

    var variant: Variant = .ghost
    var size: Size = .md
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let box = ComponentSpecs.named("iconButton.\(variant.rawValue).\(size.rawValue)").root
        configuration.label
            .foregroundStyle(box.foreground)
            .frame(width: box.width, height: box.height)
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
/// @web common/SidePaneHeaderButton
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

extension ButtonStyle where Self == FGButtonStyle {
    /// The web's Button atom.
    static func fg(_ variant: FGButtonStyle.Variant = .primary, size: FGButtonStyle.Size = .md, fullWidth: Bool = false) -> FGButtonStyle {
        FGButtonStyle(variant: variant, size: size, fullWidth: fullWidth)
    }
}

extension ButtonStyle where Self == FGIconButtonStyle {
    /// The web's IconButton atom.
    static func fgIcon(_ variant: FGIconButtonStyle.Variant = .ghost, size: FGIconButtonStyle.Size = .md) -> FGIconButtonStyle {
        FGIconButtonStyle(variant: variant, size: size)
    }
}

extension ButtonStyle where Self == FGHeaderButtonStyle {
    /// The web's HeaderButton.
    static func fgHeader(_ variant: FGHeaderButtonStyle.Variant = .secondary, fullWidth: Bool = false) -> FGHeaderButtonStyle {
        FGHeaderButtonStyle(variant: variant, fullWidth: fullWidth)
    }
}
