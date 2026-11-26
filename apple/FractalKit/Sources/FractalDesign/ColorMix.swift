import SwiftUI

/// CSS `color-mix(in srgb, a p%, b)` over tokens, hex colours and `transparent`, in whichever theme is
/// showing: the web draws its badges and tints with it.
public struct ColorMix: ShapeStyle, Sendable {
    public enum Source: Sendable, ExpressibleByStringLiteral {
        /// A design token by its CSS name, without the `--`.
        case token(String)
        /// "#rrggbb", as user colours are stored.
        case hex(String)
        case transparent

        public init(stringLiteral value: String) {
            self = value.hasPrefix("#") ? .hex(value) : value == "transparent" ? .transparent : .token(value)
        }

        func rgba(dark: Bool) -> [Double] {
            switch self {
            case .token(let name):
                guard let value = DesignTokens.shared.rgba(name, dark: dark) else { return [0, 0, 0, 0] }
                return [value.red, value.green, value.blue, value.alpha]
            case .hex(let hex):
                guard let rgb = ThemeColors.parse(hex) else { return [0, 0, 0, 0] }
                return rgb + [1]
            case .transparent:
                return [0, 0, 0, 0]
            }
        }
    }

    let first: Source
    let percent: Double
    let second: Source

    /// `color-mix(in srgb, first percent%, second)`.
    public init(_ first: Source, _ percent: Double, _ second: Source) {
        self.first = first
        self.percent = percent
        self.second = second
    }

    public func resolve(in environment: EnvironmentValues) -> Color { color(dark: environment.colorScheme == .dark) }

    /// Premultiplied, as CSS mixes colours with alpha.
    public func color(dark: Bool) -> Color {
        let (a, b, p) = (first.rgba(dark: dark), second.rgba(dark: dark), percent / 100)
        let alpha = a[3] * p + b[3] * (1 - p)
        guard alpha > 0 else { return .clear }
        let channel = { (index: Int) in (a[index] * a[3] * p + b[index] * b[3] * (1 - p)) / alpha }
        return Color(.sRGB, red: channel(0), green: channel(1), blue: channel(2), opacity: alpha)
    }
}
