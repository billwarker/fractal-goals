import FractalDesign
import SwiftUI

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
            let panelWidth = min(width ?? (hug ? size.width : .infinity), full.width - 2 * margin)
            let preferred = switch align {
            case .left: anchor.minX
            case .right: anchor.maxX - panelWidth
            case .center: anchor.midX - panelWidth / 2
            }
            let x = min(max(preferred, margin), full.width - panelWidth - margin)
            let fitsBelow = full.height - anchor.maxY - margin >= size.height
            let y = fitsBelow ? anchor.maxY + offset : max(margin, anchor.minY - size.height - offset)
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
