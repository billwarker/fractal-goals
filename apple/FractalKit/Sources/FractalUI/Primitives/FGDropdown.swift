import FractalDesign
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Which edge of the trigger the panel lines up with (useAnchoredPortalPosition's `align`).
enum FGDropdownAlign { case left, right, center }

/// A panel anchored to its trigger as the web's portal dropdowns are (ProgramDayStatusMenu, the fractal
/// switcher): no arrow, at the trigger's left edge just below it (above when there isn't room), kept inside
/// the screen; a tap anywhere else closes it. SwiftUI's own popover draws an arrow, which the web doesn't.
private struct FGDropdown<Panel: View>: ViewModifier {
    @Binding var isPresented: Bool
    /// The panel's width; nil fills the screen less the margins, unless `hug`.
    let width: CGFloat?
    /// Sized by its content (a DropdownMenu), within the screen.
    let hug: Bool
    let align: FGDropdownAlign
    /// The closest the panel comes to the screen's edges.
    let margin: CGFloat
    /// The space between trigger and panel.
    let offset: CGFloat
    var onClosed: (() -> Void)?
    let panel: () -> Panel
    @State private var anchor: CGRect = .zero
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { anchor = $0 }
            // In place at once, as the web's are, not sliding up as a cover would.
            .onChange(of: isPresented, initial: true) { _, now in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { shown = now }
            }
            .modifier(Cover(isPresented: $shown, onDismiss: { isPresented = false; onClosed?() }) {
                DropdownLayer(anchor: anchor, width: width, hug: hug, align: align, margin: margin, offset: offset, close: { isPresented = false }, panel: panel)
                    .presentationBackground(.clear)
            })
    }
}

/// A clear cover over the whole screen on iPhone (a sheet on the Mac, where the package's tests build).
private struct Cover<Layer: View>: ViewModifier {
    @Binding var isPresented: Bool
    let onDismiss: () -> Void
    @ViewBuilder let layer: () -> Layer

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(isPresented: $isPresented, onDismiss: onDismiss) { layer().modifier(AppearanceFollower()) }
        #else
        content.sheet(isPresented: $isPresented, onDismiss: onDismiss, content: layer)
        #endif
    }
}

/// Where a panel's top goes: under its trigger, else above it. With the keyboard up the screen ends at the keyboard's
/// top (the web's visualViewport), and the panel moves up just enough for the field being typed in to clear it.
/// `safeTop` and `safeBottom` bound the screen, clear of the status bar and the home indicator; a panel with room on
/// neither side slides over its trigger rather than off the screen.
func dropdownTop(anchor: CGRect, height: CGFloat, safeTop: CGFloat = 0, safeBottom: CGFloat, keyboardTop: CGFloat?, margin: CGFloat,
                 offset: CGFloat) -> CGFloat {
    let first = safeTop + margin
    let below = anchor.maxY + offset
    if let keyboardTop, keyboardTop < safeBottom { return max(first, min(below, keyboardTop - height - margin)) }
    if safeBottom - below - margin >= height { return below }
    let above = anchor.minY - height - offset
    return above >= first ? above : max(first, safeBottom - height - margin)
}

/// The window's insets: a layer that covers the whole screen reads none of its own.
@MainActor private func windowInsets() -> (top: CGFloat, bottom: CGFloat) {
    #if canImport(UIKit)
    let insets = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        .flatMap(\.windows).first(where: \.isKeyWindow)?.safeAreaInsets
    return (insets?.top ?? 0, insets?.bottom ?? 0)
    #else
    return (0, 0)
    #endif
}

private struct DropdownLayer<Panel: View>: View {
    let anchor: CGRect
    let width: CGFloat?
    let hug: Bool
    let align: FGDropdownAlign
    let margin: CGFloat
    let offset: CGFloat
    let close: () -> Void
    let panel: () -> Panel
    @State private var size: CGSize = .zero

    var body: some View {
        GeometryReader { screen in
            let full = screen.size
            let keyboard = KeyboardAssist.shared.keyboardTop
            let panelWidth = min(width ?? (hug ? size.width : .infinity), full.width - 2 * margin)
            let preferred = switch align {
            case .left: anchor.minX
            case .right: anchor.maxX - panelWidth
            case .center: anchor.midX - panelWidth / 2
            }
            let x = min(max(preferred, margin), full.width - panelWidth - margin)
            let insets = windowInsets()
            let y = dropdownTop(anchor: anchor, height: size.height, safeTop: insets.top, safeBottom: full.height - insets.bottom, keyboardTop: keyboard, margin: margin, offset: offset)
            ZStack(alignment: .topLeading) {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: close).accessibilityHidden(true)
                panel()
                    .frame(width: hug ? nil : panelWidth, alignment: .leading)
                    .fixedSize(horizontal: hug, vertical: false)
                    .paritySurface("dropdown")
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
                    // Placed by padding, not offset, so its frame is where it's drawn.
                    .padding(.leading, x)
                    .padding(.top, y)
                    .animation(.easeOut(duration: 0.25), value: keyboard)
            }
        }
        .ignoresSafeArea()
        .accessibilityAction(.escape, close)
    }
}

extension View {
    /// Shows `panel` anchored under this view, the web's way (see FGDropdown).
    /// `onClosed` runs once the panel has gone: navigation from a choice waits for it, as a change made while the
    /// cover is still closing is dropped.
    func fgDropdown(isPresented: Binding<Bool>, width: CGFloat? = nil, hug: Bool = false, align: FGDropdownAlign = .left,
                    margin: CGFloat = 12, offset: CGFloat = 6, onClosed: (() -> Void)? = nil,
                    @ViewBuilder panel: @escaping () -> some View) -> some View {
        modifier(FGDropdown(isPresented: isPresented, width: width, hug: hug, align: align, margin: margin, offset: offset,
                            onClosed: onClosed, panel: panel))
    }
}
