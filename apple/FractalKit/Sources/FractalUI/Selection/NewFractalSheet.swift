import FractalAPI
import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// GoalModal creating a fractal (no parent), at phone width: the name, description and deadline, then the card
/// that chooses the root's level (Ultimate, Long Term or Medium Term), each level's icon and colours, with
/// shuffles and a SMART preview, and "Create this Fractal Goal".
/// @web modals/GoalModal
struct NewFractalSheet: View {
    let model: SelectionModel
    let onCreated: (String?) -> Void
    var onClose: (() -> Void)? = nil
    @State private var name = ""
    @State private var description = ""
    @State private var deadline = ""
    @State private var goalType = "UltimateGoal"
    @State private var styles = LevelStyle.random()
    @State private var openTray: String?
    @State private var previewSmart = false
    @State private var saving = false
    @State private var error: String?

    /// ROOT_GOAL_OPTIONS.
    static let options: [(type: String, label: String, description: String)] = [
        ("UltimateGoal", "Ultimate", "Self-actualization—who you want to become. Often takes years or a lifetime."),
        ("LongTermGoal", "Long Term", "An ambitious goal well outside your current reach. Expect a long road spanning months to years."),
        ("MidTermGoal", "Medium Term", "The next major challenge on the horizon—an important, satisfying milestone requiring weeks to months of effort."),
    ]

    var body: some View {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = trimmed.count > Web.titleLength ? "\(trimmed.prefix(Web.titleLength).trimmingCharacters(in: .whitespaces))…" : trimmed
        WebModal(title: shown.isEmpty ? "Create New Fractal" : "Create: \(shown)", usesModalBody: false, fillHeight: true,
                 customScroll: true, onClose: onClose) {
            // The create button stays put under the scrolling form, as the web's sticky one does.
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: Web.fieldsGap) {
                        fields
                        levelCard
                    }
                    .padding(Metric.spacing("lg"))
                }
                createButton
            }
        }
    }

    // MARK: The fields

    private var fields: some View {
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            group("Name (Required)") {
                FGTextField(text: $name, placeholder: "Enter goal name...").accessibilityLabel("Name (Required)")
                    .padding(.bottom, Web.inputMargin)
            }
            group("Description", optional: true) {
                TextField("What is this goal about?", text: $description, axis: .vertical)
                    .lineLimit(2, reservesSpace: true)
                    // Phones draw form text at 16pt so iOS doesn't zoom, the textarea's too.
                    .font(Metric.font(size: WebCSS.SettingsControls.input.fontSize)).foregroundStyle(Palette.textPrimary)
                    .padding(Web.textareaPadding)
                    // `rows={2}`: the textarea's box as Chrome draws it, whatever is typed.
                    .frame(maxWidth: .infinity, minHeight: Web.textareaBox, alignment: .topLeading)
                    .background(Palette.input, in: RoundedRectangle(cornerRadius: Web.textareaRadius))
                    .overlay(RoundedRectangle(cornerRadius: Web.textareaRadius).strokeBorder(Palette.border, lineWidth: 1))
                    // One layer, so the field reads as its whole box (as FormField's does), named as the web's textarea.
                    .compositingGroup()
                    .accessibilityLabel("Description Optional")
            }
            group("Deadline", optional: true) {
                FGDateField(day: $deadline, spokenLabel: "Deadline Optional")
                    .padding(.bottom, Web.inputMargin)
            }
        }
    }

    /// `.formGroup`: its label (with "Optional" in small muted type), then the control.
    private func group<Content: View>(_ label: String, optional: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            fieldLabel(label, optional: optional)
            content()
        }
    }

    /// `.label`, with "Optional" after it in small muted type when it is.
    private func fieldLabel(_ label: String, optional: Bool = false) -> some View {
        (Text(label).font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
            + Text(optional ? "  Optional" : "").font(Metric.font(size: Web.optionalSize, weight: .medium)).foregroundStyle(Palette.textMuted))
            .webLines("sm")
            .accessibilityHidden(true)
    }

    // MARK: The level card

    /// `.typeAndColorRow`: the shuffles and the SMART preview, the levels, then what the chosen one means.
    private var levelCard: some View {
        let selectedIndex = Self.options.firstIndex { $0.type == goalType } ?? 0
        return VStack(alignment: .leading, spacing: Web.cardGap) {
            HStack(spacing: Web.utilityGap) {
                shuffle("Shuffle Colors", spoken: "Randomize all goal level colors") { styles = LevelStyle.shuffled(colors: styles) }
                shuffle("Shuffle Icons", spoken: "Randomize all goal level icons") { styles = LevelStyle.shuffled(icons: styles) }
                Button { previewSmart.toggle() } label: {
                    FGSmartBadge(met: Array(repeating: true, count: 5), color: styles[goalType]?.color ?? "#000000")
                        .padding(Metric.spacing("2xs"))
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("Preview SMART goal styling")
                .accessibilityAddTraits(previewSmart ? .isSelected : [])
            }
            // `.formGroup`: "Goal Type", then the levels as a radio group, then what the chosen one means.
            VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                fieldLabel("Goal Type")
                VStack(alignment: .leading, spacing: Web.optionGap) {
                    ForEach(Array(Self.options.enumerated()), id: \.element.type) { index, option in
                        levelOption(option, index: index, aboveRoot: index < selectedIndex)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Goal Type")
                guidance(selectedIndex: selectedIndex)
            }
        }
        .padding(Web.cardPadding)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Web.cardRadius))
        .overlay(RoundedRectangle(cornerRadius: Web.cardRadius).strokeBorder(Palette.border, lineWidth: 1))
    }

    /// `.randomizeButton`: a small secondary button sharing the row.
    private func shuffle(_ title: String, spoken: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
            .buttonStyle(.fg(.secondary, size: .xs, minHeight: Web.shuffleHeight))
            .accessibilityLabel(spoken)
    }

    /// `.goalTypeOption`: the level's icon (tapped again, its shape tray), its name as the radio, its colours.
    private func levelOption(_ option: (type: String, label: String, description: String), index: Int, aboveRoot: Bool) -> some View {
        let style = styles[option.type] ?? LevelStyle(color: "#4f9cf9", secondary: "#1e293b", icon: "circle")
        let selected = goalType == option.type
        let trayOpen = openTray == option.type
        return VStack(alignment: .leading, spacing: Web.trayGap) {
            HStack(spacing: Web.optionColumnGap) {
                Button {
                    if selected { openTray = trayOpen ? nil : option.type } else { select(option.type) }
                } label: {
                    GoalIcon(shape: style.icon, color: Color(hex: style.color), secondaryColor: Color(hex: style.secondary),
                             isSmart: previewSmart, size: Web.icon, animated: previewSmart)
                        .frame(width: Web.trigger, height: Web.trigger)
                        .background(connector(first: index == 0, last: index == Self.options.count - 1, trayOpen: trayOpen))
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel("Choose \(option.label) icon")
                .accessibilityValue(trayOpen ? "Expanded" : "Collapsed")
                Button { select(option.type) } label: {
                    Text("\(option.label) Goal").font(Metric.font("sm", weight: .semibold)).lineLimit(1)
                        .foregroundStyle(Color(hex: Self.contrastingText(style.color)))
                        .padding(.vertical, Metric.spacing("xs")).padding(.horizontal, Web.namePadX)
                        .background(Color(hex: style.color), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                        .overlay {
                            if selected {
                                RoundedRectangle(cornerRadius: Metric.radius("md")).inset(by: -Web.selectedRing / 2)
                                    .stroke(ColorMix(.hex(style.color), Web.selectedRingTint, "transparent"), lineWidth: Web.selectedRing)
                            }
                        }
                }
                .buttonStyle(BareButtonStyle())
                .layoutPriority(1)
                .accessibilityAddTraits(.isToggle)
                .accessibilityAddTraits(selected ? .isSelected : [])
                Spacer(minLength: 0)
                HStack(spacing: Metric.spacing("sm")) {
                    swatch("\(option.label) color", style.color, size: Web.swatch) { styles[option.type]?.color = $0 }
                    swatch("\(option.label) secondary color", style.secondary, size: Web.swatchSecondary) { styles[option.type]?.secondary = $0 }
                }
            }
            if trayOpen { tray(option, style: style) }
        }
        .padding(.vertical, Metric.spacing("sm")).padding(.leading, Metric.spacing("sm")).padding(.trailing, Metric.spacing("md"))
        .opacity(aboveRoot ? Web.aboveRootOpacity : 1)
        .saturation(aboveRoot ? 1 - Web.aboveRootGrayscale : 1)
        .contentShape(Rectangle())
        .onTapGesture { select(option.type) }
    }

    /// The connector through the icon column (as the tree draws one): a stub up from the icon's centre, and one
    /// down, past the gap to the next; not past an open tray.
    private func connector(first: Bool, last: Bool, trayOpen: Bool) -> some View {
        GeometryReader { box in
            let reach = Metric.spacing("sm") * 2 + Web.optionGap
            Path { path in
                let x = box.size.width / 2
                if !first { path.move(to: CGPoint(x: x, y: -reach)); path.addLine(to: CGPoint(x: x, y: box.size.height / 2)) }
                if !last && !trayOpen { path.move(to: CGPoint(x: x, y: box.size.height / 2)); path.addLine(to: CGPoint(x: x, y: box.size.height + reach)) }
            }
            .stroke(ThemeColor("color-connection-line"), lineWidth: 1)
        }
    }

    /// `.shapeTray`: every shape, seven to a row, the level's one outlined.
    private func tray(_ option: (type: String, label: String, description: String), style: LevelStyle) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Metric.spacing("xs")), count: Web.trayColumns),
                  spacing: Metric.spacing("xs")) {
            ForEach(GoalCharacteristicsPage.shapes, id: \.value) { shape in
                let chosen = style.icon == shape.value
                Button {
                    styles[option.type]?.icon = shape.value
                    openTray = nil
                } label: {
                    GoalIcon(shape: shape.value, color: Color(hex: style.color), secondaryColor: Color(hex: style.color), isSmart: false,
                             size: Web.trayIcon)
                        .frame(maxWidth: .infinity, minHeight: Web.trayOption)
                        .background(ThemeColor("color-bg-surface"), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("md"))
                            .strokeBorder(chosen ? AnyShapeStyle(Color(hex: style.color)) : AnyShapeStyle(Palette.border), lineWidth: chosen ? 2 : 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityLabel(shape.label)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(option.label) icon choices")
    }

    /// `.swatchInput`: the system's colour well in a circle, named as the web's input.
    private func swatch(_ label: String, _ hex: String, size: CGFloat, _ choose: @escaping (String) -> Void) -> some View {
        ColorPicker(label, selection: Binding(get: { Color(hex: hex) }, set: { $0.hexString.map(choose) }), supportsOpacity: false)
            .labelsHidden()
            .frame(width: size, height: size)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
    }

    /// `.goalTypeGuidance`: what the chosen level means, edged in its colour; read out as it changes.
    private func guidance(selectedIndex: Int) -> some View {
        let option = Self.options[selectedIndex]
        return Text(option.description)
            .font(Metric.font("2xs")).foregroundStyle(Palette.textSecondary)
            .lineHeight(Metric.fontSize("2xs"), Metric.fontSize("2xs") * Web.guidanceLine)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, Web.guidancePadY).padding(.horizontal, Metric.spacing("sm"))
            .frame(maxWidth: .infinity, minHeight: Web.guidanceMin, alignment: .leading)
            .background(Palette.cardAlt, in: UnevenRoundedRectangle(bottomTrailingRadius: Web.guidanceRadius, topTrailingRadius: Web.guidanceRadius))
            .overlay(alignment: .leading) { Rectangle().fill(Color(hex: styles[option.type]?.color ?? "#000000")).frame(width: Web.guidanceEdge) }
            .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: Creating

    /// `.rootActions`: kept at the bottom as the card scrolls, in the chosen level's colour.
    private var createButton: some View {
        let color = styles[goalType]?.color ?? "#4f9cf9"
        // The primary button's measured box, in the level's colour (the web's inline style).
        let box = ComponentSpecs.named("button.primary.md").root
        return Button { create() } label: {
            Text(saving ? "Creating…" : "Create this Fractal Goal").font(box.font)
                .foregroundStyle(Color(hex: Self.contrastingText(color)))
                .frame(maxWidth: .infinity, minHeight: box.height)
                .background(Color(hex: color), in: RoundedRectangle(cornerRadius: box.radius))
        }
        .buttonStyle(BareButtonStyle())
        .disabled(saving)
        // Inside the card's padding and border, as the web keeps it, over the card's own colour.
        // Under the scrolling form, with room above and below it (more than the web's sticky button has: asked
        // for on the phone).
        .padding(.top, Metric.spacing("md"))
        .padding(.bottom, Metric.spacing("lg"))
        .padding(.horizontal, Metric.spacing("lg") + Web.cardPadding + 1)
        .background(Palette.cardAlt)
        .overlay {
            if let error { Text(error).font(Metric.font("xs")).foregroundStyle(Palette.danger).offset(y: -Web.errorLift) }
        }
    }

    private func select(_ type: String) {
        goalType = type
        if openTray != type { openTray = nil }
    }

    private func create() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { error = "Name is required"; return }
        saving = true
        error = nil
        let levelStyles = styles.mapValues { style -> JSONValue in
            ["color": .string(style.color), "secondary_color": .string(style.secondary), "icon": .string(style.icon)]
        }
        Task {
            do {
                let id = try await model.createFractal(name: name, description: description, deadline: deadline, type: goalType,
                                                       levelStyles: levelStyles)
                Haptics.add()
                onCreated(id)
            } catch {
                self.error = "Failed to create fractal: \(OnlineAction.message(error))"
            }
            saving = false
        }
    }

    /// getContrastingTextColor: dark text on a light colour, white on a dark one.
    static func contrastingText(_ hex: String) -> String {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard digits.count >= 6, let value = Int(digits.prefix(6), radix: 16) else { return "#FFFFFF" }
        let (red, green, blue) = (Double((value >> 16) & 0xFF), Double((value >> 8) & 0xFF), Double(value & 0xFF))
        return (red * 299 + green * 587 + blue * 114) / 1000 >= 128 ? "#1a1a1a" : "#FFFFFF"
    }

    /// GoalModal.module.css's sizes, and its JSX's.
    private enum Web {
        static let titleLength = 32 // web: client/src/components/modals/GoalModal.jsx displayName
        static let fieldsGap: CGFloat = 14 // web: client/src/components/modals/GoalModal.module.css .fields
        /// The Input atom's own bottom margin, under the name and the deadline.
        static let inputMargin: CGFloat = 8 // web: client/src/components/atoms/Input.module.css .container
        static let optionalSize: CGFloat = 10 // web: client/src/components/modals/GoalModal.module.css .optionalLabel
        static let textareaPadding: CGFloat = 10 // web: client/src/components/modals/GoalModal.module.css .textarea
        static let textareaRadius: CGFloat = 6 // web: client/src/components/modals/GoalModal.module.css .textarea
        static let textareaBox: CGFloat = 64 // web: client/src/components/modals/GoalModal.module.css .textarea (rows 2, measured)
        static let cardGap: CGFloat = 10 // web: client/src/components/modals/GoalModal.module.css .typeAndColorRow
        static let cardPadding: CGFloat = 14 // web: client/src/components/modals/GoalModal.module.css .typeAndColorRow
        static let cardRadius: CGFloat = 14 // web: client/src/components/modals/GoalModal.module.css .typeAndColorRow
        static let utilityGap: CGFloat = 6 // web: client/src/components/modals/GoalModal.module.css .utilityRow
        static let shuffleHeight: CGFloat = 32 // web: client/src/components/modals/GoalModal.module.css .randomizeButton (measured)
        static let optionGap: CGFloat = 14 // web: client/src/components/modals/GoalModal.module.css .goalTypePicker
        static let optionColumnGap: CGFloat = 10 // web: client/src/components/modals/GoalModal.module.css .goalTypeOption
        static let trigger: CGFloat = 64 // web: client/src/components/modals/GoalModal.module.css .iconPickerTrigger
        static let icon: CGFloat = 54 // web: client/src/components/modals/GoalModal.jsx PreviewIcon size
        static let namePadX: CGFloat = 10 // web: client/src/components/modals/GoalModal.module.css .goalTypeName
        static let selectedRing: CGFloat = 2 // web: client/src/components/modals/GoalModal.module.css .goalTypeOptionSelected
        static let selectedRingTint: Double = 40 // web: client/src/components/modals/GoalModal.module.css .goalTypeOptionSelected
        static let swatch: CGFloat = 26 // web: client/src/components/modals/GoalModal.module.css .swatchInput
        static let swatchSecondary: CGFloat = 20 // web: client/src/components/modals/GoalModal.module.css .swatchInputSecondary
        static let aboveRootOpacity: Double = 0.4 // web: client/src/components/modals/GoalModal.module.css .goalTypeOptionAboveRoot
        static let aboveRootGrayscale: Double = 0.6 // web: client/src/components/modals/GoalModal.module.css .goalTypeOptionAboveRoot
        static let trayGap: CGFloat = 6 // web: client/src/components/modals/GoalModal.module.css .shapeTray
        static let trayColumns = 7 // web: client/src/components/modals/GoalModal.module.css .shapeTray
        static let trayOption: CGFloat = 38 // web: client/src/components/modals/GoalModal.module.css .shapeTrayOption
        static let trayIcon: CGFloat = 24 // web: client/src/components/modals/GoalModal.jsx shapeTray GoalIcon size
        static let guidanceMin: CGFloat = 28 // web: client/src/components/modals/GoalModal.module.css .goalTypeGuidance
        static let guidancePadY: CGFloat = 6 // web: client/src/components/modals/GoalModal.module.css .goalTypeGuidance
        static let guidanceEdge: CGFloat = 3 // web: client/src/components/modals/GoalModal.module.css .goalTypeGuidance
        static let guidanceRadius: CGFloat = 6 // web: client/src/components/modals/GoalModal.module.css .goalTypeGuidance
        static let guidanceLine: CGFloat = 1.45 // web: client/src/components/modals/GoalModal.module.css .goalTypeGuidance
        static let errorLift: CGFloat = 24 // web: client/src/components/modals/GoalModal.module.css .rootActions
    }
}

/// A level's icon and colours as GoalModal keeps them (`levelStyles`), randomised as goalLevelRandomization.js does.
struct LevelStyle: Equatable {
    var color: String
    var secondary: String
    var icon: String

    /// STYLED_LEVELS: the three a root can be, and Short Term, which every fractal has though no root starts there.
    static let levels = ["UltimateGoal", "LongTermGoal", "MidTermGoal", "ShortTermGoal"]

    /// createInitialLevelStyles for a new fractal: random colours, shuffled icons.
    static func random() -> [String: LevelStyle] {
        let colors = randomColors()
        let icons = randomIcons()
        return Dictionary(uniqueKeysWithValues: levels.map { ($0, LevelStyle(color: colors[$0]!.0, secondary: colors[$0]!.1, icon: icons[$0]!)) })
    }

    static func shuffled(colors styles: [String: LevelStyle]) -> [String: LevelStyle] {
        let colors = randomColors()
        return styles.reduce(into: [:]) { result, entry in
            var style = entry.value
            if let pair = colors[entry.key] { style.color = pair.0; style.secondary = pair.1 }
            result[entry.key] = style
        }
    }

    static func shuffled(icons styles: [String: LevelStyle]) -> [String: LevelStyle] {
        let icons = randomIcons()
        return styles.reduce(into: [:]) { result, entry in
            var style = entry.value
            style.icon = icons[entry.key] ?? style.icon
            result[entry.key] = style
        }
    }

    /// createRandomLevelColors: hues 83° apart from a random start; the ring the opposite hue, darker or lighter.
    static func randomColors() -> [String: (String, String)] {
        let start = Double(Int.random(in: 0..<360))
        return Dictionary(uniqueKeysWithValues: levels.enumerated().map { index, type in
            let hue = (start + Double(index) * 83).truncatingRemainder(dividingBy: 360)
            let saturation = 62 + Double(index % 2) * 8
            let lightness = 42 + Double(index % 3) * 5
            return (type, (hslToHex(hue, saturation, lightness),
                           hslToHex((hue + 180).truncatingRemainder(dividingBy: 360), min(saturation + 8, 90), lightness >= 47 ? 26 : 80)))
        })
    }

    /// createRandomLevelIcons: the shapes shuffled, one per level.
    static func randomIcons() -> [String: String] {
        let shapes = GoalCharacteristicsPage.shapes.map(\.value).shuffled()
        return Dictionary(uniqueKeysWithValues: levels.enumerated().map { ($1, shapes[$0]) })
    }

    static func hslToHex(_ hue: Double, _ saturation: Double, _ lightness: Double) -> String {
        let s = saturation / 100
        let l = lightness / 100
        let chroma = (1 - abs(2 * l - 1)) * s
        let segment = hue / 60
        let second = chroma * (1 - abs(segment.truncatingRemainder(dividingBy: 2) - 1))
        let (red, green, blue): (Double, Double, Double) = segment < 1 ? (chroma, second, 0) : segment < 2 ? (second, chroma, 0)
            : segment < 3 ? (0, chroma, second) : segment < 4 ? (0, second, chroma) : segment < 5 ? (second, 0, chroma) : (chroma, 0, second)
        let match = l - chroma / 2
        return "#" + [red, green, blue].map { String(format: "%02x", Int(((($0 + match) * 255)).rounded())) }.joined()
    }
}
