import FractalDesign
import SwiftUI

/// The web's Card atom: a bordered surface in three paddings.
/// @web atoms/Card
struct FGCard<Content: View>: View {
    enum Padding: String, CaseIterable { case sm, md, lg }

    var padding: FGCard<EmptyView>.Padding = .md
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .specFrame(ComponentSpecs.named("card.\(padding.rawValue)").root)
    }
}

/// The web's SelectableCard: a choice drawn as a card, outlined when selected.
/// @web common/SelectableCard
struct FGSelectableCard<Content: View>: View {
    let selected: Bool
    var centered = false
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        let box = (selected ? ComponentSpecs.selectableCardSelected : ComponentSpecs.selectableCardUnselected).root
        Button(action: action) {
            content
                .specText(box)
                .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
                .specFrame(box)
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The web's EmptyState: a title, a line of help and an optional action, centred.
/// @web common/EmptyState
struct FGEmptyState: View {
    let title: String
    var description: String?
    var actionLabel: String?
    var action: (() -> Void)?
    var compact = false

    var body: some View {
        let spec = compact ? ComponentSpecs.emptyStateCompact : ComponentSpecs.emptyState
        let titleBox = spec[part: "title"] ?? spec.root
        let descriptionBox = ComponentSpecs.emptyState[part: "description"] ?? spec.root
        VStack(spacing: spec.root.gap ?? 0) {
            Text(title).specText(titleBox).multilineTextAlignment(.center)
            if let description { Text(description).specText(descriptionBox).multilineTextAlignment(.center) }
            if let actionLabel, let action {
                Button(actionLabel, action: action).buttonStyle(.fg(.primary))
            }
        }
        .frame(maxWidth: .infinity)
        .specFrame(spec.root)
    }
}

/// The web's Typography atoms: Text and Heading.
/// @web atoms/Typography
struct FGText: View {
    enum Size: String, CaseIterable { case xxs = "2xs", xs, sm, md, base, lg, xl }
    enum Tone: String, CaseIterable { case primary, secondary, muted, brand, success, danger }
    enum Weight: String, CaseIterable { case normal, medium, semibold, bold }

    let text: String
    var size: Size = .md
    var tone: Tone = .primary
    var weight: Weight = .normal
    /// A colour no tone names, such as text over a goal's own colour.
    var ink: AnyShapeStyle?

    init(_ text: String, size: Size = .md, tone: Tone = .primary, weight: Weight = .normal, ink: AnyShapeStyle? = nil) {
        self.text = text
        self.size = size
        self.tone = tone
        self.weight = weight
        self.ink = ink
    }

    var body: some View {
        let box = ComponentSpecs.named("text.\(size.rawValue)").root
        let color = tone == .primary ? box.foreground : ComponentSpecs.named("text.md.\(tone.rawValue)").root.foreground
        let fontWeight = weight == .normal ? box.weight : ComponentSpecs.named("text.md.\(weight.rawValue)").root.weight
        // The colour set first is the one a text keeps.
        (ink.map { Text(text).foregroundStyle($0) } ?? Text(text)).specText(box, foreground: color).fontWeight(fontWeight)
    }
}

/// @web atoms/Typography
struct FGHeading: View {
    let text: String
    var level = 1

    init(_ text: String, level: Int = 1) {
        self.text = text
        self.level = level
    }

    var body: some View {
        Text(text)
            .specText(ComponentSpecs.named("heading.h\(min(max(level, 1), 6))").root)
            .accessibilityAddTraits(.isHeader)
    }
}
