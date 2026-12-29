import FractalDesign
import SwiftUI
#if os(iOS)
import UIKit
#endif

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
    /// The atom's container is a block-level flex row: across its parent, label and all, tappable end to end.
    var fillsRow = false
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
            .frame(maxWidth: fillsRow ? .infinity : nil, minHeight: spec.root.minHeight ?? 0, alignment: .leading)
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
    /// A checkbox that spans its row, as the web's Checkbox does in a column of options.
    static var fgCheckboxRow: FGCheckboxStyle { FGCheckboxStyle(fillsRow: true) }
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
    var minHeight: CGFloat? = nil
    /// Names the field for VoiceOver only: the form draws its own label (with a required mark, say).
    var labelHidden = false
    @Environment(\.isEnabled) private var enabled

    init(_ label: String? = nil, text: Binding<String>, placeholder: String = "", error: String? = nil, axis: Axis = .horizontal,
         rows: Int = 3, size: Size = .md, minHeight: CGFloat? = nil, labelHidden: Bool = false) {
        self.labelHidden = labelHidden
        self.label = label
        _text = text
        self.placeholder = placeholder
        self.error = error
        self.axis = axis
        self.rows = rows
        self.size = size
        self.minHeight = minHeight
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
            if let label, size != .bare, !labelHidden { Text(label).specText(labelBox).padding(.bottom, labelBox.space(to: state)).accessibilityHidden(true) }
            // The web's line box inside the field, whatever height the text field would take itself.
            let baseLine = field.height - field.padding.top - field.padding.bottom - 2 * field.borderWidth
            let extraRows = axis == .vertical && rows != 3 ? CGFloat(rows - 3) * (field.lineHeight ?? 21) : 0
            let line = max(1, baseLine + extraRows)
            if axis == .vertical {
                #if os(iOS)
                let box = state.colors(on: field)
                let totalHeight = max(field.height + extraRows, minHeight ?? 0)
                let insets = UIEdgeInsets(top: box.padding.top + box.borderWidth,
                                          left: box.padding.leading + box.borderWidth,
                                          bottom: box.padding.bottom + box.borderWidth,
                                          right: box.padding.trailing + box.borderWidth)
                ZStack(alignment: .topLeading) {
                    FGTextAreaView(text: $text, fontSize: box.fontSize ?? 14, insets: insets, label: label ?? placeholder)
                    if text.isEmpty && !placeholder.isEmpty {
                        Text(placeholder)
                            .font(box.font)
                            .foregroundStyle(Palette.textMuted)
                            .padding(.top, insets.top)
                            .padding(.leading, insets.left)
                            .padding(.trailing, insets.right)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: totalHeight, maxHeight: totalHeight, alignment: .topLeading)
                .background(box.background, in: RoundedRectangle(cornerRadius: box.radius))
                .overlay {
                    if let border = box.border, box.borderWidth > 0 {
                        RoundedRectangle(cornerRadius: box.radius).strokeBorder(border, lineWidth: box.borderWidth)
                    }
                }
                .opacity(box.opacity)
                #else
                TextField(text: $text, prompt: Text(placeholder).foregroundStyle(Palette.textMuted), axis: axis) { Text(label ?? placeholder) }
                    .font(field.font)
                    .foregroundStyle(field.foreground)
                    .lineLimit(rows, reservesSpace: true)
                    .frame(maxWidth: .infinity, minHeight: line, maxHeight: line, alignment: .topLeading)
                    .specFrame(state.colors(on: field))
                    .accessibilityLabel(label ?? placeholder)
                #endif
            } else {
                TextField(text: $text, prompt: Text(placeholder).foregroundStyle(Palette.textMuted), axis: axis) { Text(label ?? placeholder) }
                    .font(field.font)
                    .foregroundStyle(field.foreground)
                    .lineLimit(1, reservesSpace: false)
                    .frame(maxWidth: .infinity, minHeight: line, maxHeight: line, alignment: .leading)
                    .specFrame(state.colors(on: field))
                    // Named by its label, as the web's <label for> names its input; a placeholder is only an example.
                    .accessibilityLabel(label ?? placeholder)
            }
            if let error { Text(error).specText(errorBox).padding(.top, errorGap).accessibilityLabel("Error: \(error)") }
        }
    }
}

/// The web's Input with `type="date"`, as a phone's browser shows it: the Input's box with the day written out
/// ("Nov 30, 2026") or an empty field, and the calendar under it in the web's dropdown, with Clear. Not the
/// system's compact date chip. `day` is "yyyy-MM-dd" or empty; `earliest`/`latest` are the input's min/max.
/// @web atoms/Input
struct FGDateField: View {
    let label: String?
    @Binding var day: String
    var earliest = ""
    var latest = ""
    var placeholder = "mm/dd/yyyy"
    var size: FGTextField.Size = .md
    /// VoiceOver's name for the field when it has no visible label (the form draws its own).
    var spokenLabel: String?
    @State private var open = false

    init(_ label: String? = nil, day: Binding<String>, earliest: String = "", latest: String = "",
         placeholder: String = "mm/dd/yyyy", size: FGTextField.Size = .md, spokenLabel: String? = nil) {
        self.spokenLabel = spokenLabel
        self.label = label
        _day = day
        self.earliest = earliest
        self.latest = latest
        self.placeholder = placeholder
        self.size = size
    }

    private static let iso: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let shown: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "MMM d, yyyy"
        return formatter
    }()

    var body: some View {
        let spec = size == .sm ? ComponentSpecs.inputSm : size == .bare ? ComponentSpecs.inputBare : ComponentSpecs.inputDefault
        let labelBox = spec[part: "label"] ?? spec.root
        let field = spec[part: "field"] ?? spec.root
        let line = field.height - field.padding.top - field.padding.bottom - 2 * field.borderWidth
        let date = Self.iso.date(from: day)
        VStack(alignment: .leading, spacing: 0) {
            if let label, size != .bare { Text(label).specText(labelBox).padding(.bottom, labelBox.space(to: field)).accessibilityHidden(true) }
            Button { open.toggle() } label: {
                HStack(spacing: 0) {
                    Text(date.map(Self.shown.string(from:)) ?? placeholder)
                        .font(field.font)
                        .foregroundStyle(field.foreground)
                    Spacer(minLength: 0)
                    FGIcon(WebIcons.calendar).foregroundStyle(Palette.textMuted)
                }
                .frame(maxWidth: .infinity, minHeight: line, maxHeight: line)
                .specFrame(field)
                .contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel(spokenLabel ?? label ?? placeholder)
            .accessibilityValue(date.map(Self.shown.string(from:)) ?? "Empty")
            .fgDropdown(isPresented: $open, hug: true, align: .left, margin: FGDateField.margin) {
                VStack(alignment: .trailing, spacing: Metric.spacing("sm")) {
                    DatePicker("", selection: Binding(get: { date ?? Date() }, set: { day = Self.iso.string(from: $0); open = false }),
                               in: (Self.iso.date(from: earliest) ?? .distantPast)...(Self.iso.date(from: latest) ?? .distantFuture),
                               displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                        // The system calendar has no width of its own, so a panel sized by its content squeezes it.
                        .frame(width: FGDateField.calendarWidth)
                    if date != nil {
                        Button("Clear") { day = ""; open = false }.buttonStyle(.fg(.link, size: .sm))
                    }
                }
                .padding(Metric.spacing("sm"))
                .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("md")).strokeBorder(Palette.border))
            }
        }
    }

    static let margin: CGFloat = 8 // web: client/src/hooks/useAnchoredPortalPosition.js margin
    /// The narrowest the system lays its month out without clipping; fits a 360pt screen.
    static let calendarWidth: CGFloat = 320
}

/// The older name for a bare FGDateField, kept so every date field takes the web's look at once; new code uses
/// FGDateField.
struct DateField: View {
    @Binding var day: String
    var earliest = ""
    var latest = ""

    var body: some View { FGDateField(day: $day, earliest: earliest, latest: latest, size: .bare) }
}

#if os(iOS)
/// A UITextView whose padding lives inside `textContainerInset` (matching HTML `<textarea>`), so its
/// accessibility frame covers the full bordered box rather than just the inner text rect.
private struct FGTextAreaView: UIViewRepresentable {
    @Binding var text: String
    let fontSize: CGFloat
    let insets: UIEdgeInsets
    let label: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainer.lineFragmentPadding = 0
        view.textContainerInset = insets
        view.font = .systemFont(ofSize: fontSize)
        view.textColor = .label
        view.accessibilityLabel = label
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.text != text { view.text = text }
        view.textContainerInset = insets
        view.accessibilityLabel = label
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        @Binding var text: String
        init(text: Binding<String>) { _text = text }
        func textViewDidChange(_ textView: UITextView) { text = textView.text ?? "" }
    }
}
#endif

/// The web's ViewToggleTabs: a segmented row of tabs on a track.
/// @web common/ViewToggleTabs
struct FGToggleTabs<Value: Hashable>: View {
    enum Size: String, CaseIterable { case fill, header, compact }

    let items: [(value: Value, label: String)]
    @Binding var selection: Value
    var size: Size = .fill
    var minTabHeight: CGFloat? = nil
    /// ViewToggleTabs `semantics="radio"`: a choice of value, not tabs; each tab reads as a toggle.
    var radio = false
    /// Optional leading icon rendered beside each tab's label.
    var icon: ((Value) -> AnyView)? = nil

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
                    HStack(spacing: Metric.spacing("xs")) {
                        if let icon {
                            icon(item.value)
                                .foregroundStyle(box.foreground)
                        }
                        Text(item.label)
                            .specLabel(box)
                            .lineLimit(size == .header ? 1 : nil)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: size != .header)
                    }
                    .frame(maxWidth: .infinity)
                    .specFrame(box, .control)
                    .frame(minHeight: minTabHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityAddTraits(item.value == selection ? .isSelected : [])
                .accessibilityAddTraits(radio ? .isToggle : [])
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
    var extraVerticalPadding: CGFloat = 0

    var body: some View {
        let spec = size == .sm ? ComponentSpecs.selectSm : ComponentSpecs.selectDefault
        let labelBox = spec[part: "label"] ?? spec.root
        let field = spec[part: "field"] ?? spec.root
        let line = field.height - field.padding.top - field.padding.bottom - 2 * field.borderWidth + extraVerticalPadding * 2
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
