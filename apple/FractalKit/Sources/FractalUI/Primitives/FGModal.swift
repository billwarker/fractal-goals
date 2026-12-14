import FractalDesign
import SwiftUI

private struct InFGModalKey: EnvironmentKey {
    static let defaultValue = false
}

private struct FGModalDismissKey: EnvironmentKey {
    static let defaultValue: (@MainActor @Sendable () -> Void)? = nil
}

extension EnvironmentValues {
    var inFGModal: Bool {
        get { self[InFGModalKey.self] }
        set { self[InFGModalKey.self] = newValue }
    }

    /// Closes the enclosing `fgModal` without a slide-down transition.
    var fgModalDismiss: (@MainActor @Sendable () -> Void)? {
        get { self[FGModalDismissKey.self] }
        set { self[FGModalDismissKey.self] = newValue }
    }
}

/// How the web's Modal shows on a phone (Modal.jsx `mobilePresentation`): a card centred over the backdrop
/// (the default), a sheet along the bottom, or the whole screen.
enum FGModalPresentation: String, CaseIterable { case card, sheet, fullscreen }

/// The web's Modal panel: its card, border, radius and shadow for the presentation, measured from the web
/// (ComponentSpecs "modal.<presentation>"). A sheet has its handle above the content.
/// @web atoms/Modal
struct FGModalPanel<Content: View>: View {
    var presentation: FGModalPresentation = .card
    @ViewBuilder let content: Content

    var body: some View {
        let panel = ComponentSpecs.named("modal.\(presentation.rawValue)")[part: "panel"] ?? ComponentSpecs.modalCard.root
        let radius = presentation == .fullscreen ? 0 : panel.radius
        // A sheet's bottom corners meet the screen's edge.
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: presentation == .sheet ? 0 : radius,
                                           bottomTrailingRadius: presentation == .sheet ? 0 : radius, topTrailingRadius: radius)
        VStack(spacing: 0) {
            if presentation == .sheet { FGSheetHandle().padding(.top, 10) }
            content
        }
        // Border-box: the panel's border takes its width inside the card.
        .padding(panel.borderWidth)
        .background(panel.background, in: shape)
        .clipShape(shape)
        .overlay { if let border = panel.border { shape.strokeBorder(border, lineWidth: panel.borderWidth) } }
        .specShadow(panel.shadow)
    }
}

/// The web's ModalBackdrop: the dimmed page behind a modal; a tap on it closes the modal.
/// @web atoms/ModalBackdrop
struct FGModalBackdrop: View {
    let close: () -> Void

    var body: some View {
        Rectangle().fill(ComponentSpecs.modalBackdrop.root.background)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: close)
            .accessibilityHidden(true)
    }
}

/// A modal shown as the web shows it: over its backdrop, the panel placed for its presentation, fading in.
private struct FGModalHost<Panel: View>: View {
    let presentation: FGModalPresentation
    /// A modal whose CSS sets its own size, as shares of the screen (TemplateBuilderModal: 92vw by 86vh).
    var widthShare: CGFloat?
    var maxHeightShare: CGFloat?
    /// A modal whose CSS sets an exact panel size from the safe-area container (e.g. SettingsModal.module.css).
    var fixedSize: ((CGSize) -> CGSize)? = nil
    let panel: Panel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fgModalDismiss) private var fgModalDismiss
    @State private var shown = false

    private func closeModal() {
        if let fgModalDismiss { fgModalDismiss() } else { dismiss() }
    }

    var body: some View {
        // The backdrop's padding: how close a card comes to the screen's edges.
        let edge = ComponentSpecs.modalBackdrop.root.padding.top
        GeometryReader { screen in
        let resolvedSize = fixedSize?(screen.size)
        ZStack(alignment: presentation == .sheet ? .bottom : .center) {
            FGModalBackdrop { closeModal() }.opacity(shown ? 1 : 0)
            FGModalPanel(presentation: presentation) { panel.environment(\.inFGModal, true) }
                .frame(width: resolvedSize?.width ?? widthShare.map { screen.size.width * $0 },
                       height: resolvedSize?.height)
                .paritySurface("modal")
                .frame(maxHeight: resolvedSize == nil ? maxHeightShare.map { screen.size.height * $0 } : nil,
                       alignment: presentation == .sheet ? .bottom : .center)
                .padding(presentation == .card ? edge : 0)
                .padding(.top, presentation == .sheet ? edge : 0)
                .ignoresSafeArea(edges: presentation == .card ? [] : presentation == .sheet ? .bottom : .all)
                .opacity(shown ? 1 : 0)
                .offset(y: shown ? 0 : 4)
        }
        .frame(width: screen.size.width, height: screen.size.height)
        }
        .presentationBackground(.clear)
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { shown = true } }
    }
}

extension View {
    /// Presents `content` as the web's Modal does on a phone, in place of a system sheet.
    func fgModal(isPresented: Binding<Bool>, presentation: FGModalPresentation = .card, widthShare: CGFloat? = nil,
                 maxHeightShare: CGFloat? = nil, size: ((CGSize) -> CGSize)? = nil, onDismiss: (() -> Void)? = nil,
                 @ViewBuilder content: @escaping () -> some View) -> some View {
        modifier(ModalCover(isPresented: isPresented, presentation: presentation, onDismiss: onDismiss) {
            FGModalHost(presentation: presentation, widthShare: widthShare, maxHeightShare: maxHeightShare,
                        fixedSize: size, panel: content())
        })
    }

    /// Presents `content` for `item` as the web's Modal does on a phone, in place of a system sheet.
    func fgModal<Item: Identifiable>(item: Binding<Item?>, presentation: FGModalPresentation = .card, widthShare: CGFloat? = nil,
                                     maxHeightShare: CGFloat? = nil, size: ((CGSize) -> CGSize)? = nil,
                                     onDismiss: (() -> Void)? = nil,
                                     @ViewBuilder content: @escaping (Item) -> some View) -> some View {
        fgModal(isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
                presentation: presentation, widthShare: widthShare, maxHeightShare: maxHeightShare,
                size: size, onDismiss: onDismiss) {
            if let value = item.wrappedValue { content(value) }
        }
    }
}

/// The cover a modal shows in, appearing and disappearing in place rather than sliding up/down.
private struct ModalCover<Layer: View>: ViewModifier {
    @Binding var isPresented: Bool
    let presentation: FGModalPresentation
    let onDismiss: (() -> Void)?
    @ViewBuilder let layer: () -> Layer
    @State private var shown = false

    private func closeWithoutSlide() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            shown = false
            isPresented = false
        }
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, now in
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { shown = now }
            }
            #if os(iOS)
            // A cover is its own presentation: it follows the app's theme itself, so a change made while it's open
            // (Settings → Appearance) reaches it, not only the screen behind.
            .fullScreenCover(isPresented: $shown, onDismiss: { isPresented = false; onDismiss?() }) {
                layer()
                    .environment(\.fgModalDismiss, presentation == .sheet ? nil : closeWithoutSlide)
                    .background { if presentation != .sheet { ModalNoSlideTransition() } }
                    .modifier(AppearanceFollower())
                    .keyboardDoneBar()
            }
            #else
            .sheet(isPresented: $shown, onDismiss: { isPresented = false; onDismiss?() }) {
                layer().environment(\.fgModalDismiss, presentation == .sheet ? nil : closeWithoutSlide)
            }
            #endif
    }
}

#if os(iOS)
/// Prevents UIKit's default vertical slide-down transition when a modal inside `fullScreenCover` calls
/// `@Environment(\.dismiss)` directly, so modals disappear in place instead of sliding down.
private struct ModalNoSlideTransition: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ uiViewController: Controller, context: Context) { uiViewController.apply() }

    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            apply()
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        func apply() {
            var root: UIViewController? = self
            while let parent = root?.parent { root = parent }
            root?.modalTransitionStyle = .crossDissolve
        }
    }
}
#endif

extension View {
    /// Requests landscape orientation while an expanded analytics chart is open on iPhone,
    /// restoring portrait when it closes.
    func landscapeChart() -> some View {
        modifier(LandscapeChartModifier())
    }
}

private struct LandscapeChartModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .onAppear { Self.request(.landscapeRight) }
            .onDisappear { Self.request(.portrait) }
        #else
        content
        #endif
    }

    #if os(iOS)
    @MainActor
    private static func request(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
    }
    #endif
}

/// A scroll view as tall as its content, up to the space it's offered: a modal's body, which the web lets
/// size the card until it reaches the screen's height.
struct FittingScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: height > 0 ? height : nil)
    }
}

/// The web's ResponsiveSidePane on a phone: the bottom sheet's panel, its handle above the content.
/// @web layout/ResponsiveSidePane
struct FGSheetPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let box = ComponentSpecs.responsiveSidePane.root
        let shape = UnevenRoundedRectangle(topLeadingRadius: box.radius, topTrailingRadius: box.radius)
        VStack(spacing: 0) {
            FGSheetHandle()
                .padding(.top, 10)
                .frame(maxWidth: .infinity, minHeight: 15, alignment: .top)
            content.frame(maxHeight: .infinity, alignment: .top)
        }
        .background(box.background, in: shape)
        .clipShape(shape)
        .specShadow(box.shadow)
    }
}

/// The web's DropdownMenu: a small panel of actions; a danger action in red.
/// @web atoms/DropdownMenu
struct FGDropdownMenu<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let box = ComponentSpecs.dropdownMenu.root
        VStack(alignment: .leading, spacing: box.gap ?? 0) { content }
            .padding(box.padding.top + box.borderWidth)
            // At least the web's min-width; whoever places it sets the rest (fixedSize to hug its items).
            .frame(minWidth: box.width, alignment: .leading)
            .background(box.background, in: RoundedRectangle(cornerRadius: box.radius))
            .overlay { if let border = box.border { RoundedRectangle(cornerRadius: box.radius).strokeBorder(border, lineWidth: box.borderWidth) } }
            .specShadow(box.shadow)
            .accessibilityElement(children: .contain)
    }
}

/// One of a DropdownMenu's actions.
struct FGDropdownMenuItem: View {
    let title: String
    /// A line under the title, as ManageActivitiesCreateMenu's options have.
    var detail: String?
    var danger = false
    /// The first action has no rule above it.
    var first = false
    let action: () -> Void

    init(_ title: String, detail: String? = nil, danger: Bool = false, first: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.danger = danger
        self.first = first
        self.action = action
    }

    var body: some View {
        let spec = ComponentSpecs.dropdownMenu
        let box = (danger ? spec[part: "danger"] : spec[part: "item"]) ?? spec.root
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                if let detail {
                    // .optionCopy: a 13pt semibold title over an 11pt muted line (line height 1.35).
                    // The item's line height (1.25) is tighter than the font's own: half the difference off each side.
                    Text(title).font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                        .padding(.vertical, (13 * 1.25 - 13 * 1.302) / 2)
                    Text(detail).font(Metric.font("2xs")).lineHeight(11, 11 * 1.35).foregroundStyle(Palette.textMuted)
                } else {
                    Text(title).specText(box)
                }
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: box.padding.top, leading: box.padding.leading, bottom: box.padding.bottom, trailing: box.padding.trailing))
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        // A rule above each later action, as the web's items have; it takes its own height, as there.
        .padding(.top, first ? 0 : spec[part: "danger"]?.borderWidth ?? 0)
        .overlay(alignment: .top) {
            if !first, let rule = spec[part: "danger"], let border = rule.border {
                Rectangle().fill(border).frame(height: rule.borderWidth)
            }
        }
    }
}
