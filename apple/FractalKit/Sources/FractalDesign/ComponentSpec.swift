import CoreText
import SwiftUI

/// One web component specimen as the web renders it on a phone (390pt, touch), measured from the
/// component gallery into tests/fixtures/component_specs.json and generated into ComponentSpecs.swift.
/// The iPhone primitives take their sizes and colours from these, not from literals
/// (planning/iphone-component-parity-system-2026-11-30.md §2–3).
public struct ComponentSpec: Sendable {
    /// The gallery id, e.g. "button.primary.md"; the iPhone gallery renders the same id.
    public let id: String
    /// The catalogue id of the web component, e.g. "atoms/Button".
    public let component: String
    public let root: SpecBox
    /// Inner elements measured as well, e.g. an input's "label" and "field".
    public let parts: [String: SpecBox]
    /// Changes whenever the measured spec does: the verification stamp records it.
    public let specHash: String

    public init(id: String, component: String, root: SpecBox, parts: [String: SpecBox] = [:], specHash: String) {
        self.id = id
        self.component = component
        self.root = root
        self.parts = parts
        self.specHash = specHash
    }

    public subscript(part name: String) -> SpecBox? { parts[name] }
}

/// An element's measured box, type and colours, in points (CSS pixels).
public struct SpecBox: Sendable {
    public let width: Double
    public let height: Double
    public let fontFamily: String
    public let fontSize: Double?
    public let fontWeight: Double
    /// nil where the web's is `normal` (the font's own line height).
    public let lineHeight: Double?
    public let letterSpacing: Double?
    /// Top, leading, bottom, trailing.
    public let padding: EdgeInsets
    public let borderWidth: Double
    public let radius: Double
    public let minHeight: Double?
    public let gap: Double?
    public let opacity: Double
    public let background: SpecColor
    public let foreground: SpecColor
    /// nil when the element has no border.
    public let border: SpecColor?

    public init(width: Double, height: Double, fontFamily: String, fontSize: Double?, fontWeight: Double, lineHeight: Double?,
                letterSpacing: Double?, padding: EdgeInsets, borderWidth: Double, radius: Double, minHeight: Double?,
                gap: Double?, opacity: Double, background: SpecColor, foreground: SpecColor, border: SpecColor?) {
        self.width = width
        self.height = height
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.lineHeight = lineHeight
        self.letterSpacing = letterSpacing
        self.padding = padding
        self.borderWidth = borderWidth
        self.radius = radius
        self.minHeight = minHeight
        self.gap = gap
        self.opacity = opacity
        self.background = background
        self.foreground = foreground
        self.border = border
    }

    /// The web's type: DM Sans at its size and weight, growing with Dynamic Type.
    public var font: Font { Metric.font(size: fontSize ?? 16, weight: weight) }

    public var weight: Font.Weight {
        switch fontWeight {
        case ..<250: .thin
        case ..<350: .light
        case ..<450: .regular
        case ..<550: .medium
        case ..<650: .semibold
        case ..<750: .bold
        default: .heavy
        }
    }

    /// Extra space between lines, as SwiftUI's `lineSpacing` takes it: the web's line height less the
    /// typeface's own at this size.
    public var lineSpacing: CGFloat {
        guard let lineHeight, let fontSize else { return 0 }
        _ = Typeface.register
        let font = CTFontCreateWithName(Typeface.family as CFString, fontSize, nil)
        return max(0, lineHeight - (CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)))
    }
}

/// A measured colour in each theme, named by the token the web's CSS declares where it uses one.
public struct SpecColor: ShapeStyle, Sendable, Equatable {
    /// The design token (Tokens.json), "clear", or nil for a literal colour.
    public let token: String?
    /// 0xRRGGBBAA.
    public let light: UInt32
    public let dark: UInt32

    public init(token: String?, light: UInt32, dark: UInt32) {
        self.token = token
        self.light = light
        self.dark = dark
    }

    public static let clear = SpecColor(token: "clear", light: 0, dark: 0)

    public var isClear: Bool { light & 0xFF == 0 && dark & 0xFF == 0 }

    public func resolve(in environment: EnvironmentValues) -> Color {
        color(dark: environment.colorScheme == .dark)
    }

    public func color(dark: Bool) -> Color {
        let value = dark ? self.dark : light
        let channel = { (shift: UInt32) in Double((value >> shift) & 0xFF) / 255 }
        return Color(.sRGB, red: channel(24), green: channel(16), blue: channel(8), opacity: channel(0))
    }
}
