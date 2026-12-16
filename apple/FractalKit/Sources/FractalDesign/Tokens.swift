import CoreText
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The web's design tokens (client/src/design-tokens.css), exported by `npm run export:tokens` into
/// Tokens.json. The app's colours are the colours the web's contrast gate checks.
public struct DesignTokens: Sendable, Decodable {
    public struct Colors: Sendable, Decodable {
        public let dark: [String: String]
        public let light: [String: String]
    }

    public let colors: Colors
    public let spacing: [String: Double]
    public let radius: [String: Double]
    public let fontSize: [String: Double]
    public let lineHeight: [String: Double]
    public let fontWeight: [String: Double]
    public let shadows: Shadows

    /// `--shadow-*` in each theme: one or more layers.
    public struct Shadows: Sendable, Decodable {
        public let dark: [String: [Layer]]
        public let light: [String: [Layer]]
    }

    public struct Layer: Sendable, Decodable {
        public let x: Double
        public let y: Double
        public let blur: Double
        public let spread: Double
        /// "#rrggbbaa".
        public let color: String
    }

    public static let shared: DesignTokens = {
        guard let url = Bundle.module.url(forResource: "Tokens", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let tokens = try? JSONDecoder().decode(DesignTokens.self, from: data) else {
            preconditionFailure("Tokens.json is missing or malformed: run npm run export:tokens in client/")
        }
        return tokens
    }()

    /// "#rrggbbaa" as red, green, blue and alpha from 0 to 1.
    public func rgba(_ name: String, dark: Bool) -> (red: Double, green: Double, blue: Double, alpha: Double)? {
        guard let hex = (dark ? colors.dark : colors.light)[name], hex.count == 9,
              let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        let channel = { (shift: UInt32) in Double((value >> shift) & 0xFF) / 255 }
        return (channel(24), channel(16), channel(8), channel(0))
    }
}

/// A token's colour in whichever theme is showing.
public struct ThemeColor: ShapeStyle, Sendable {
    public let name: String

    public init(_ name: String) { self.name = name }

    public func resolve(in environment: EnvironmentValues) -> Color {
        color(dark: environment.colorScheme == .dark)
    }

    public func color(dark: Bool) -> Color {
        guard let rgba = DesignTokens.shared.rgba(name, dark: dark) else { return .pink }
        return Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}

/// The tokens screens use most, by the names the web's CSS uses.
public enum Palette {
    public static let appBackground = ThemeColor("color-bg-app")
    public static let card = ThemeColor("color-bg-card")
    public static let cardAlt = ThemeColor("color-bg-card-alt")
    public static let elevated = ThemeColor("color-bg-elevated")
    public static let header = ThemeColor("color-bg-header")
    public static let input = ThemeColor("color-bg-input")
    public static let border = ThemeColor("color-border")
    public static let textPrimary = ThemeColor("color-text-primary")
    public static let textSecondary = ThemeColor("color-text-secondary")
    public static let textMuted = ThemeColor("color-text-muted")
    public static let brand = ThemeColor("color-brand-primary")
    public static let success = ThemeColor("color-brand-success")
    public static let danger = ThemeColor("color-brand-danger")
    public static let warning = ThemeColor("color-brand-warning")
    public static let sessionActive = ThemeColor("color-session-active-bg")
    public static let sessionActiveText = ThemeColor("color-session-active-text")
    public static let sessionPaused = ThemeColor("color-session-paused-bg")
}

/// Spacing, radii and type sizes in points, as the web's CSS sets them.
public enum Metric {
    public static func spacing(_ name: String) -> CGFloat { CGFloat(DesignTokens.shared.spacing[name] ?? 8) }
    public static func radius(_ name: String) -> CGFloat { CGFloat(DesignTokens.shared.radius[name] ?? 8) }
    /// A web type size (a `--font-size-*` token) in points, for working out a line height from it.
    public static func fontSize(_ name: String) -> CGFloat { CGFloat(DesignTokens.shared.fontSize[name] ?? 15) }
    /// A web line height (a `--line-height-*` token), as a multiple of the type size.
    public static func lineHeight(_ name: String) -> CGFloat { CGFloat(DesignTokens.shared.lineHeight[name] ?? 1.55) }
    /// A web type size (a `--font-size-*` token) in DM Sans, the web's typeface, growing with Dynamic Type.
    public static func font(_ name: String, weight: Font.Weight = .regular) -> Font {
        font(size: DesignTokens.shared.fontSize[name] ?? 15, weight: weight)
    }

    /// A size in CSS pixels, for the places the web's CSS sets one directly.
    public static func font(size: Double, weight: Font.Weight = .regular) -> Font {
        _ = Typeface.register
        return .custom(Typeface.family, size: size, relativeTo: textStyle(size: size)).weight(weight)
    }

    /// iOS's default sizes: caption2 11, caption 12, footnote 13, subheadline 15, callout 16, body 17,
    /// title2 22, title 28.
    static func textStyle(_ name: String) -> Font.TextStyle {
        textStyle(size: DesignTokens.shared.fontSize[name] ?? 15)
    }

    /// The point size `font(size:)` draws at for `dynamicTypeSize`: it scales with the text style it's relative to,
    /// as iOS scales a custom font. For measuring text without drawing it (the goal tree's fit); 1:1 off iOS.
    public static func scaledFontSize(_ size: Double, for dynamicTypeSize: DynamicTypeSize) -> Double {
        #if canImport(UIKit)
        let style: UIFont.TextStyle = switch textStyle(size: size) {
        case .caption2: .caption2
        case .caption: .caption1
        case .footnote: .footnote
        case .subheadline: .subheadline
        case .callout: .callout
        case .body: .body
        case .title2: .title2
        default: .title1
        }
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
        return UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: traits)
        #else
        return size
        #endif
    }

    static func textStyle(size: Double) -> Font.TextStyle {
        switch size {
        case ..<11.5: .caption2
        case ..<12.5: .caption
        case ..<13.5: .footnote
        case ..<15.5: .subheadline
        case ..<16.5: .callout
        case ..<19.5: .body
        case ..<25: .title2
        default: .title
        }
    }
}

/// DM Sans (Fonts/DMSans.ttf, SIL Open Font License, Fonts/OFL.txt): the typeface the web loads from
/// Google Fonts. One variable font carries every weight.
public enum Typeface {
    public static let family = "DM Sans"

    /// Registers the bundled font with the process once.
    public static let register: Void = {
        guard let url = Bundle.module.url(forResource: "DMSans", withExtension: "ttf", subdirectory: "Fonts") else { return }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }()
}

/// A `--shadow-*` token in whichever theme is showing, every layer. CSS blur is twice SwiftUI's radius;
/// spread has no SwiftUI equivalent.
public struct TokenShadow: ViewModifier {
    let name: String
    @Environment(\.colorScheme) private var scheme

    public init(_ name: String) { self.name = name }

    public func body(content: Content) -> some View {
        let layers = (scheme == .dark ? DesignTokens.shared.shadows.dark : DesignTokens.shared.shadows.light)[name] ?? []
        layers.reduce(AnyView(content)) { view, layer in
            let value = UInt32(layer.color.dropFirst(), radix: 16) ?? 0
            let channel = { (shift: UInt32) in Double((value >> shift) & 0xFF) / 255 }
            return AnyView(view.shadow(color: Color(.sRGB, red: channel(24), green: channel(16), blue: channel(8), opacity: channel(0)),
                                       radius: layer.blur / 2, x: layer.x, y: layer.y))
        }
    }
}
