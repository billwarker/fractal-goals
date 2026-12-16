import Foundation

/// Theme adaptation for user-chosen colours (goal levels, completion, templates, programs), as
/// client/src/utils/themeColors.js: a colour too pale for a light surface is darkened in OKLCH (or one too
/// dark for a dark surface lightened) until it reaches the contrast it needs. Both are checked against
/// tests/fixtures/theme_color_cases.json.
public enum ThemeColors {
    public static let lightCard = "#fafaf9"
    public static let lightCanvas = "#ededec"
    public static let darkCard = "#1c242e"
    /// Marks (icons, dots, lines, borders): WCAG 1.4.11.
    public static let markContrast = 3.0
    /// Text in a user colour: WCAG 1.4.3.
    public static let textContrast = 4.5

    public static func adapt(_ hex: String, dark: Bool, minContrast: Double = markContrast) -> String {
        guard parse(hex) != nil else { return hex }
        let against = dark ? darkCard : (minContrast >= textContrast ? lightCanvas : lightCard)
        return ensureContrast(hex, against: against, minContrast: minContrast)
    }

    public static func parse(_ hex: String) -> [Double]? {
        var digits = hex.trimmingCharacters(in: .whitespaces)
        if digits.hasPrefix("#") { digits.removeFirst() }
        guard [3, 6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { digits = digits.map { "\($0)\($0)" }.joined() }
        let chars = Array(digits)
        return [0, 2, 4].map { Double(Int(String(chars[$0..<$0 + 2]), radix: 16)!) / 255 }
    }

    static func hex(_ rgb: [Double]) -> String {
        "#" + rgb.map { String(format: "%02x", Int(($0 * 255).rounded(.toNearestOrAwayFromZero))) }.joined()
    }

    static func linear(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    static func gamma(_ channel: Double) -> Double {
        channel <= 0.0031308 ? channel * 12.92 : 1.055 * pow(channel, 1 / 2.4) - 0.055
    }

    static func luminance(_ rgb: [Double]) -> Double {
        let channels = rgb.map(linear)
        return 0.2126 * channels[0] + 0.7152 * channels[1] + 0.0722 * channels[2]
    }

    public static func contrast(_ foreground: String, _ background: String) -> Double? {
        guard let first = parse(foreground), let second = parse(background) else { return nil }
        let values = [luminance(first), luminance(second)].sorted(by: >)
        return (values[0] + 0.05) / (values[1] + 0.05)
    }

    static func oklab(_ rgb: [Double]) -> [Double] {
        let c = rgb.map(linear)
        let l = cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459929 * c[2])
        let m = cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2])
        let s = cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2])
        return [
            0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
        ]
    }

    static func rgb(oklab value: [Double]) -> [Double] {
        let (lightness, a, b) = (value[0], value[1], value[2])
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        let red = 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s
        let green = -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s
        let blue = -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
        return [red, green, blue].map(gamma)
    }

    static func inGamut(_ rgb: [Double]) -> Bool { rgb.allSatisfy { $0 >= -0.0001 && $0 <= 1.0001 } }

    /// The highest chroma at this lightness that stays inside sRGB.
    static func gamutMapped(_ lightness: Double, _ a: Double, _ b: Double) -> [Double] {
        if inGamut(rgb(oklab: [lightness, a, b])) { return rgb(oklab: [lightness, a, b]) }
        var low = 0.0, high = 1.0
        for _ in 0..<20 {
            let scale = (low + high) / 2
            if inGamut(rgb(oklab: [lightness, a * scale, b * scale])) { low = scale } else { high = scale }
        }
        return rgb(oklab: [lightness, a * low, b * low]).map { min(1, max(0, $0)) }
    }

    static let yellowHues = [70.0, 120].map { $0 * .pi / 180 }
    static let goldHue = 75.0 * .pi / 180

    /// Darkened yellow turns olive; easing it toward gold keeps it reading as yellow.
    static func yellowHueShift(_ hue: Double, _ progress: Double) -> Double {
        hue < yellowHues[0] || hue > yellowHues[1] ? 0 : (goldHue - hue) * min(1, progress)
    }

    public static func ensureContrast(_ hex: String, against: String, minContrast: Double) -> String {
        guard let color = parse(hex), let background = parse(against) else { return hex }
        if let ratio = contrast(hex, against), ratio >= minContrast { return hex }
        let lab = oklab(color)
        let (lightness, a, b) = (lab[0], lab[1], lab[2])
        let chroma = hypot(a, b), hue = atan2(b, a)
        if luminance(background) < 0.2 {
            var next = lightness + 0.01
            while next < 0.99 {
                let candidate = self.hex(gamutMapped(next, a, b))
                if let ratio = contrast(candidate, against), ratio >= minContrast { return candidate }
                next += 0.01
            }
            return "#ffffff"
        }
        var next = lightness - 0.01
        while next > 0.05 {
            let shifted = hue + yellowHueShift(hue, (lightness - next) / 0.3)
            let candidate = self.hex(gamutMapped(next, chroma * cos(shifted), chroma * sin(shifted)))
            if let ratio = contrast(candidate, against), ratio >= minContrast { return candidate }
            next -= 0.01
        }
        return "#000000"
    }

    /// `adjustBrightness` (GoalLevelsContext.jsx): each channel moved by `percent` of itself.
    public static func adjustBrightness(_ hex: String, _ percent: Double) -> String {
        guard let rgb = parse(hex) else { return hex }
        return "#" + rgb.map { channel -> String in
            let value = channel * 255
            let moved = min(255, max(0, value + value * percent))
            return String(format: "%02x", Int(moved.rounded(.toNearestOrAwayFromZero)))
        }.joined()
    }

    /// '#1a1a1a' on a bright colour, white on a dark one (YIQ), as getGoalTextColor.
    public static func textColor(on hex: String) -> String {
        guard let rgb = parse(hex) else { return "#FFFFFF" }
        let yiq = (rgb[0] * 255 * 299 + rgb[1] * 255 * 587 + rgb[2] * 255 * 114) / 1000
        return yiq >= 128 ? "#1a1a1a" : "#FFFFFF"
    }
}
