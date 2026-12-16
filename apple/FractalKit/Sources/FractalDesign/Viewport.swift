import SwiftUI

/// The width the screen has, for the web's media queries. A CSS pixel at phone widths is a point, so a
/// native screen takes the same breakpoints as the CSS it is ported from: `viewport.atMost(768)` is
/// `@media (max-width: 768px)`, and `viewport.vw(42)` is `42vw`.
public struct Viewport: Equatable, Sendable {
    public var width: CGFloat

    public init(width: CGFloat) { self.width = width }

    /// `@media (max-width: <px>px)`.
    public func atMost(_ px: CGFloat) -> Bool { width <= px }

    /// useIsMobile.js: `(max-width: 768px)`.
    public var isMobile: Bool { atMost(768) }

    /// `<percent>vw`.
    public func vw(_ percent: CGFloat) -> CGFloat { width * percent / 100 }

    /// CSS `clamp(min, value, max)`.
    public static func clamp(_ minimum: CGFloat, _ value: CGFloat, _ maximum: CGFloat) -> CGFloat {
        Swift.max(minimum, Swift.min(value, maximum))
    }
}

extension EnvironmentValues {
    /// Set once at the root by `measuresViewport()`; 390 (the sweep's phone) until measured.
    @Entry public var viewport = Viewport(width: 390)
}

extension View {
    /// Measures the window's width and hands it to every screen below, updating on rotation, Split
    /// View and Stage Manager resizes.
    public func measuresViewport() -> some View { modifier(MeasuresViewport()) }
}

private struct MeasuresViewport: ViewModifier {
    @State private var width: CGFloat = 390

    func body(content: Content) -> some View {
        content
            .environment(\.viewport, Viewport(width: width))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
