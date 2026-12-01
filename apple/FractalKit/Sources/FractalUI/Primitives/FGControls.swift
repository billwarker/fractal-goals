import FractalDesign
import SwiftUI

/// The web's Badge atom: a pill (or squared) label in six tones and two sizes.
/// @web atoms/Badge
/// @web common/SessionTemplateTypePill
struct FGBadge: View {
    enum Variant: String, CaseIterable { case neutral, info, success, warning, danger, accent }
    enum Size: String, CaseIterable { case sm, md }

    let text: String
    var variant: Variant = .neutral
    var size: Size = .md
    var pill = true

    init(_ text: String, variant: Variant = .neutral, size: Size = .md, pill: Bool = true) {
        self.text = text
        self.variant = variant
        self.size = size
        self.pill = pill
    }

    var body: some View {
        let box = ComponentSpecs.named("badge.\(variant.rawValue).\(size.rawValue)").root
        let radius = pill ? box.radius : ComponentSpecs.badgeNeutralMdSquare.root.radius
        Text(text)
            .specLabel(box)
            .lineLimit(1)
            .padding(.horizontal, box.padding.leading + box.borderWidth)
            .frame(minHeight: box.height)
            .background(box.background, in: RoundedRectangle(cornerRadius: radius))
            .overlay {
                if let border = box.border { RoundedRectangle(cornerRadius: radius).strokeBorder(border, lineWidth: box.borderWidth) }
            }
    }
}

/// The web's Switch atom: an on/off control for settings that apply at once. Like the web's, it draws
/// only the control: the Toggle's label names it for VoiceOver, and the row shows its own text.
/// @web atoms/Switch
struct FGSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let spec = configuration.isOn ? ComponentSpecs.switchOn : ComponentSpecs.switchOff
        let track = spec.root
        let thumb = spec[part: "thumb"] ?? track
        let inset = (track.height - thumb.height) / 2
        Button {
                withAnimation(.easeOut(duration: 0.15)) { configuration.isOn.toggle() }
            } label: {
                Capsule()
                    .fill(track.background)
                    .overlay { if let border = track.border { Capsule().strokeBorder(border, lineWidth: track.borderWidth) } }
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(thumb.background).frame(width: thumb.width, height: thumb.height).padding(inset)
                    }
                    .frame(width: track.width, height: track.height)
            }
        .buttonStyle(BareButtonStyle())
        .compositingGroup()
        .opacity(enabled ? 1 : ComponentSpecs.switchDisabled.root.opacity)
        // VoiceOver hears a system switch with the Toggle's label.
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// The web's Checkbox atom: a box and its label.
/// @web atoms/Checkbox
struct FGCheckboxStyle: ToggleStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let spec = configuration.isOn ? ComponentSpecs.checkboxChecked : ComponentSpecs.checkboxUnchecked
        let box = spec[part: "box"] ?? spec.root
        let label = spec[part: "label"] ?? spec.root
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: spec.root.padding.leading - box.width) {
                RoundedRectangle(cornerRadius: box.radius)
                    .fill(box.background)
                    .overlay { if let border = box.border { RoundedRectangle(cornerRadius: box.radius).strokeBorder(border, lineWidth: box.borderWidth) } }
                    .overlay {
                        if configuration.isOn {
                            FGIcon(WebIcons.check, size: box.width * 0.7).foregroundStyle(ThemeColor("color-text-inverse"))
                        }
                    }
                    .frame(width: box.width, height: box.height)
                configuration.label.specText(label)
            }
            .frame(minHeight: spec.root.minHeight ?? 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
        .compositingGroup()
        .opacity(enabled ? 1 : ComponentSpecs.checkboxDisabled.root.opacity)
        .accessibilityValue(configuration.isOn ? "Checked" : "Unchecked")
    }
}

extension ToggleStyle where Self == FGSwitchStyle {
    static var fgSwitch: FGSwitchStyle { FGSwitchStyle() }
}

extension ToggleStyle where Self == FGCheckboxStyle {
    static var fgCheckbox: FGCheckboxStyle { FGCheckboxStyle() }
}

/// The web's Input atom: a label above a field, with an error below it.
/// @web atoms/Input
/// @web atoms/TextArea
struct FGTextField: View {
    /// The Input atom's sizes: md, sm (compact), and bare (no label or margin: a field inside a row).
    enum Size: String { case md, sm, bare }

    let label: String?
    @Binding var text: String
    var placeholder = ""
    var error: String?
    var axis: Axis = .horizontal
    /// A TextArea's visible rows (its `rows`), when `axis` is vertical.
    var rows = 3
    var size: Size = .md
    @Environment(\.isEnabled) private var enabled

    init(_ label: String? = nil, text: Binding<String>, placeholder: String = "", error: String? = nil, axis: Axis = .horizontal,
         rows: Int = 3, size: Size = .md) {
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.error = error
        self.axis = axis
        self.rows = rows
        self.size = size
    }

    var body: some View {
        // The web measures error and disabled at the default size; a smaller field takes its own geometry.
        let sized = size == .sm ? ComponentSpecs.inputSm : size == .bare ? ComponentSpecs.inputBare : ComponentSpecs.inputDefault
        let spec = error != nil ? ComponentSpecs.inputError : enabled ? sized : ComponentSpecs.inputDisabled
        let labelBox = spec[part: "label"] ?? spec.root
        // A TextArea's three rows set its field's height; its colours follow the Input's state.
        let state = spec[part: "field"] ?? spec.root
        let area = ComponentSpecs.textAreaDefault[part: "field"] ?? state
        let field = axis == .vertical ? area : state
        let errorBox = ComponentSpecs.inputError[part: "error"] ?? spec.root

        // The space the web leaves between label, field and error, from where it places them.
        let errorSpec = ComponentSpecs.inputError
        let errorGap = (errorSpec[part: "field"] ?? state).space(to: errorBox)
        VStack(alignment: .leading, spacing: 0) {
            // VoiceOver reads the label as the field's name (below), not twice. A bare field has none to show.
            if let label, size != .bare { Text(label).specText(labelBox).padding(.bottom, labelBox.space(to: state)).accessibilityHidden(true) }
            // The web's line box inside the field, whatever height the text field would take itself.
            let line = field.height - field.padding.top - field.padding.bottom - 2 * field.borderWidth
            TextField(text: $text, prompt: Text(placeholder).foregroundStyle(Palette.textMuted), axis: axis) { Text(label ?? placeholder) }
                .font(field.font)
                .foregroundStyle(field.foreground)
                .lineLimit(axis == .vertical ? rows : 1, reservesSpace: axis == .vertical)
                // Exactly the web's rows: a vertical text field reports one row as its ideal height, so a
                // minimum alone lets it overflow its frame.
                .frame(maxWidth: .infinity, minHeight: line, maxHeight: line, alignment: axis == .horizontal ? .leading : .topLeading)
                .specFrame(state.colors(on: field))
                // Named by its label, as the web's <label for> names its input; a placeholder is only an example.
                .accessibilityLabel(label ?? placeholder)
            if let error { Text(error).specText(errorBox).padding(.top, errorGap).accessibilityLabel("Error: \(error)") }
        }
    }
}

/// The web's ViewToggleTabs: a segmented row of tabs on a track.
/// @web common/ViewToggleTabs
struct FGToggleTabs<Value: Hashable>: View {
    enum Size: String, CaseIterable { case fill, header, compact }

    let items: [(value: Value, label: String)]
    @Binding var selection: Value
    var size: Size = .fill

    var body: some View {
        let spec = ComponentSpecs.named("toggleTabs.\(size.rawValue)")
        let track = spec.root
        let selected = spec[part: "selected"] ?? track
        let tab = spec[part: "tab"] ?? track
        // The header size is a fixed width with one-line labels; the others wrap a long label.
        ShareRow(mode: size == .compact ? .grow : .equal, spacing: track.gap ?? 0) {
            ForEach(items, id: \.value) { item in
                let box = item.value == selection ? selected : tab
                Button { selection = item.value } label: {
                    Text(item.label)
                        .specLabel(box)
                        .lineLimit(size == .header ? 1 : nil)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: size != .header)
                        .frame(maxWidth: .infinity)
                        .specFrame(box, .control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityAddTraits(item.value == selection ? .isSelected : [])
            }
        }
        .padding(track.padding.top + track.borderWidth)
        .frame(width: size == .header ? track.width : nil)
        .background(track.background, in: RoundedRectangle(cornerRadius: track.radius))
        .overlay { if let border = track.border { RoundedRectangle(cornerRadius: track.radius).strokeBorder(border, lineWidth: track.borderWidth) } }
    }
}

extension SpecBox {
    /// This state's colours and opacity on another box's geometry: a TextArea in the Input's error state.
    func colors(on geometry: SpecBox) -> SpecBox {
        SpecBox(width: geometry.width, height: geometry.height, fontFamily: geometry.fontFamily, fontSize: geometry.fontSize,
                fontWeight: geometry.fontWeight, lineHeight: geometry.lineHeight, letterSpacing: geometry.letterSpacing,
                padding: geometry.padding, borderWidth: geometry.borderWidth, radius: geometry.radius, minHeight: geometry.minHeight,
                gap: geometry.gap, opacity: opacity, background: background, foreground: foreground, border: border, shadow: shadow)
    }
}

/// The web's Select atom: a label above a field showing the chosen option, with a chevron; the options
/// open in a menu.
/// @web atoms/Select
struct FGSelect<Value: Hashable>: View {
    /// The Select atom's sizes: md and sm (compact).
    enum Size: String { case md, sm }

    let label: String?
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var size: Size = .md

    var body: some View {
        let spec = size == .sm ? ComponentSpecs.selectSm : ComponentSpecs.selectDefault
        let labelBox = spec[part: "label"] ?? spec.root
        let field = spec[part: "field"] ?? spec.root
        let line = field.height - field.padding.top - field.padding.bottom - 2 * field.borderWidth
        VStack(alignment: .leading, spacing: 0) {
            if let label { Text(label).specText(labelBox).padding(.bottom, labelBox.space(to: field)) }
            Menu {
                Picker(label ?? "", selection: $selection) {
                    ForEach(options, id: \.value) { option in Text(option.label).tag(option.value) }
                }
            } label: {
                Text(options.first { $0.value == selection }?.label ?? "")
                    .font(field.font)
                    .foregroundStyle(field.foreground)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: line, maxHeight: line, alignment: .leading)
                    .specFrame(field)
                    // The chevron sits in the field's wide right padding, as the web's background image does.
                    .overlay(alignment: .trailing) {
                        FGIcon(WebIcons.chevron).foregroundStyle(Palette.textSecondary)
                            .padding(.trailing, field.padding.leading + field.borderWidth)
                    }
            }
            .accessibilityLabel(label ?? "")
        }
    }
}
