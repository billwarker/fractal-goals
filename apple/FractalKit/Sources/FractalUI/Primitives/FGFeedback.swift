import FractalDesign
import SwiftUI

extension EnvironmentValues {
    /// Holds animated primitives still (a spinner at rest), as the component gallery captures them.
    @Entry var fgStill = false
}

/// The web's Spinner atom: a ring open on its right, turning once every 0.8 s, in the current foreground.
/// @web atoms/Spinner
struct FGSpinner: View {
    enum Size: String, CaseIterable { case sm, md, lg }

    var size: Size = .md
    @Environment(\.fgStill) private var still
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        let box = ComponentSpecs.named("spinner.\(size.rawValue)").root
        // CSS draws it as a border with the right side clear: the gap spans 45° either side of 3 o'clock.
        Circle()
            .inset(by: box.borderWidth / 2)
            .trim(from: 0.125, to: 0.875)
            .stroke(style: StrokeStyle(lineWidth: box.borderWidth))
            .frame(width: box.width, height: box.height)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(turning ? .linear(duration: 0.8).repeatForever(autoreverses: false) : nil, value: turning)
            .onAppear { turning = !still && !reduceMotion }
            .accessibilityLabel("Loading")
    }
}

/// The web's LoadingState: hidden for the first 200 ms so quick loads don't flash, then a spinner and its
/// label, and after 4 s "Still loading…" (hooks/useLoadEscalation.js).
/// @web common/LoadingState
struct FGLoadingState: View {
    enum Variant: String, CaseIterable { case page, section, inline }

    var label = "Loading…"
    var variant: Variant = .section
    var delay: Duration = .milliseconds(200)
    @State private var shown = false
    @State private var slow = false

    var body: some View {
        let box = ComponentSpecs.named("loadingState.\(variant.rawValue)").root
        let content = Group {
            FGSpinner(size: variant == .inline ? .sm : .md)
            Text(label).specText(box)
            if slow { Text("Still loading…").specText(box).foregroundStyle(Palette.textMuted) }
        }
        Group {
            if variant == .inline {
                HStack(spacing: box.gap ?? 0) { content }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: box.gap ?? 0) { content }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(box.foreground)
        .opacity(shown ? 1 : 0)
        .frame(minHeight: (box.minHeight ?? 0) - box.padding.top - box.padding.bottom)
        .specFrame(box)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            shown = true
            try? await Task.sleep(for: .seconds(4) - delay)
            slow = !Task.isCancelled
        }
    }
}

/// The web's StatusState: a bordered panel with a title, a line of explanation and an action.
/// @web common/StatusState
struct FGStatusState: View {
    let title: String
    var description: String?
    var actionLabel: String?
    var action: (() -> Void)?

    var body: some View {
        let spec = ComponentSpecs.statusState
        let titleBox = spec[part: "title"] ?? spec.root
        let descriptionBox = spec[part: "description"] ?? spec.root
        let actionBox = spec[part: "action"] ?? spec.root
        // The web's spacing between the parts: its gap plus their margins.
        VStack(spacing: 0) {
            Text(title).specText(titleBox).accessibilityAddTraits(.isHeader)
            if let description {
                Text(description).specText(descriptionBox).padding(.top, titleBox.space(to: descriptionBox))
            }
            if let actionLabel, let action {
                Button(actionLabel, action: action).buttonStyle(.fg(.primary))
                    .padding(.top, (description == nil ? titleBox : descriptionBox).space(to: actionBox))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .specFrame(spec.root)
    }
}
