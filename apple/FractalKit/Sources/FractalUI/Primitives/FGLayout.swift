import FractalDesign
import SwiftUI

/// The web's ModalBody: the padded content area of a modal.
/// @web atoms/ModalBody
struct FGModalBody<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let box = ComponentSpecs.modalBody.root
        content.specText(box).frame(maxWidth: .infinity, alignment: .leading).specFrame(box)
    }
}

/// The web's ModalFooter: the actions row along a modal's foot, under a rule.
/// @web atoms/ModalFooter
struct FGModalFooter<Content: View>: View {
    enum Alignment: String, CaseIterable { case right, left, between }

    var alignment: FGModalFooter<EmptyView>.Alignment = .right
    @ViewBuilder let content: Content

    var body: some View {
        let box = ComponentSpecs.named("modalFooter.\(alignment.rawValue)").root
        let gap = box.gap ?? 0
        let row = alignment == .between ? AnyLayout(SpaceBetween(spacing: gap)) : AnyLayout(HStackLayout(spacing: gap))
        row { content }
            .frame(maxWidth: .infinity, alignment: alignment == .left ? .leading : .trailing)
            .padding(.leading, box.padding.leading)
            .padding(.trailing, box.padding.trailing)
            // A rule along the top only: border-box, so it sits inside the padding.
            .padding(.top, box.padding.top + box.borderWidth)
            .padding(.bottom, box.padding.bottom)
            .overlay(alignment: .top) {
                if let border = box.border { Rectangle().fill(border).frame(height: box.borderWidth) }
            }
    }
}

/// The part along a panel's or picker's foot, under a rule across the whole panel.
/// @web atoms/PanelFooter
struct FGPanelFooter<Content: View>: View {
    /// The web's `variant`: elevated or subtle.
    var variant = "elevated"
    /// Inside a panel that has its own padding, how much: the rule runs out over it, and the panel pads the rest.
    var inset: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        let box = ComponentSpecs.named("panelFooter.\(variant)").root
        let nested = inset > 0
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, nested ? 0 : box.padding.leading)
            .padding(.trailing, nested ? 0 : box.padding.trailing)
            .padding(.top, box.padding.top + box.borderWidth)
            .padding(.bottom, nested ? 0 : box.padding.bottom)
            .background(nested ? AnyShapeStyle(.clear) : AnyShapeStyle(box.background))
            .overlay(alignment: .top) {
                if let border = box.border { Rectangle().fill(border).frame(height: box.borderWidth).padding(.horizontal, -inset) }
            }
    }
}

/// justify-content: space-between: the first child at the start, the last at the end, the rest spread
/// evenly between.
struct SpaceBetween: Layout {
    var spacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1))
        return CGSize(width: max(proposal.width ?? natural, natural), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let free = max(0, bounds.width - sizes.map(\.width).reduce(0, +))
        let gap = subviews.count > 1 ? free / CGFloat(subviews.count - 1) : 0
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(sizes[index]))
            x += sizes[index].width + gap
        }
    }
}

/// The web's StepContainer: a bordered card holding one step of a flow.
/// @web common/StepContainer
struct FGStepContainer<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let box = ComponentSpecs.stepContainer.root
        content.specText(box).frame(maxWidth: .infinity, alignment: .leading).specFrame(box)
    }
}

/// The web's MetaField: a small muted label over its value.
/// @web common/MetaField
struct FGMetaField: View {
    let label: String
    let value: String

    var body: some View {
        let spec = ComponentSpecs.metaField
        let labelBox = spec[part: "label"] ?? spec.root
        let valueBox = spec[part: "value"] ?? spec.root
        VStack(alignment: .leading, spacing: labelBox.space(to: valueBox)) {
            Text(label).specText(labelBox)
            Text(value).specText(valueBox)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The web's SectionHeader: a title with optional meta beneath it, and actions on the right.
/// @web common/SectionHeader
struct FGSectionHeader<Actions: View>: View {
    let title: String
    var meta: String?
    @ViewBuilder var actions: Actions

    var body: some View {
        let spec = ComponentSpecs.sectionHeader
        let titleBox = spec[part: "title"] ?? spec.root
        let metaBox = spec[part: "meta"] ?? spec.root
        HStack(alignment: .top, spacing: spec.root.gap ?? 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).specText(titleBox).accessibilityAddTraits(.isHeader)
                if let meta { Text(meta).specText(metaBox) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
    }
}

extension FGSectionHeader where Actions == EmptyView {
    init(title: String, meta: String? = nil) {
        self.init(title: title, meta: meta) { EmptyView() }
    }
}
