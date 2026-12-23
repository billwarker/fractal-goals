import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// useRelativeTimeAdjustment's "±": a small square beside a start or stop time.
/// @web sessionDetail/useRelativeTimeAdjustment
struct TimeAdjustmentToggle: View {
    /// "start" or "stop".
    let target: String
    @Binding var open: Bool

    var body: some View {
        let css = WebCSS.SessionActivityItem.timeAdjustmentToggle.self
        let shape = RoundedRectangle(cornerRadius: css.borderRadius)
        Button { open.toggle() } label: {
            Text("±").font(.system(size: css.fontSize, design: .monospaced))
                .foregroundStyle(open ? Palette.brand : Palette.textMuted)
                .frame(width: css.width, height: css.height)
                .background(Palette.cardAlt, in: shape)
                .overlay(shape.strokeBorder(open ? Palette.brand : Palette.border, lineWidth: css.borderWidth))
        }
        .buttonStyle(.plain)
        // A finger's reach around the 18×14 square, as the web's coarse-pointer hit area.
        .touchArea(14) { open.toggle() }
        .accessibilityLabel("Adjust \(target) time")
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}

/// useRelativeTimeAdjustment's panel (.timeAdjustmentPanel): "+10m", "-1h30m", "now" or "now - 30m" and
/// Apply, in a dropdown under the time it changes. Saving closes it; a refusal shows under the field.
struct TimeAdjustmentPanel: View {
    let target: String
    /// The time it adjusts from (now when there's none).
    let current: Date?
    /// The time zone of the full date and time, typed above the relative field; nil leaves that field out.
    var exactIn: TimeZone?
    /// validateTimerRange: why the result can't be saved, if it can't.
    let validate: (Date) -> String?
    var clear: () -> Void = {}
    let apply: (Date) async throws -> Void
    let close: () -> Void
    @State private var draft = ""
    @State private var exact = ""
    @State private var error: String?
    @State private var applying = false
    @FocusState private var focused: Bool
    @FocusState private var typingExact: Bool

    /// The full local date and time, as it's typed here and spoken by the timer row.
    static func formatter(_ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }

    private var shownExact: String { exactIn.flatMap { zone in current.map { Self.formatter(zone).string(from: $0) } } ?? "" }

    var body: some View {
        let panelCSS = WebCSS.SessionActivityItem.timeAdjustmentPanel.self
        let inputCSS = WebCSS.SessionActivityItem.timeAdjustmentInput.self
        let applyCSS = WebCSS.SessionActivityItem.timeAdjustmentApplyButton.self
        let inputShape = RoundedRectangle(cornerRadius: inputCSS.borderRadius)
        VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            if exactIn != nil {
                TextField("YYYY-MM-DD HH:MM:SS", text: $exact)
                    .timeText(size: inputCSS.fontSize).foregroundStyle(Palette.textPrimary)
                    .focused($typingExact)
                    .padding(.horizontal, inputCSS.paddingHorizontal)
                    .frame(height: ComponentSpecs.named("button.secondary.sm").root.height)
                    .background(Palette.input, in: inputShape)
                    .overlay(inputShape.strokeBorder(Palette.border, lineWidth: inputCSS.borderWidth))
                    .onSubmit { typingExact = false }
                    .accessibilityLabel("Activity \(target) time")
                    .padding(.bottom, WebCSS.SessionTimerRow.exact.marginBottom)
            }
            HStack(spacing: WebCSS.SessionActivityItem.timeAdjustmentControls.gap) {
                TextField("+10m or now", text: $draft)
                    .font(.system(size: inputCSS.fontSize, design: .monospaced)).foregroundStyle(Palette.textPrimary)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .focused($focused)
                    .padding(.horizontal, inputCSS.paddingHorizontal)
                    .frame(maxHeight: .infinity)
                    .background(Palette.input, in: inputShape)
                    .overlay(inputShape.strokeBorder(error == nil ? Palette.border : Palette.danger, lineWidth: inputCSS.borderWidth))
                    .onSubmit(submit)
                    .onChange(of: draft) { error = nil }
                    .accessibilityLabel("Relative \(target) adjustment")
                Button(action: submit) {
                    Text(applying ? "Applying…" : "Apply")
                        .font(.system(size: applyCSS.fontSize)).foregroundStyle(Palette.textSecondary)
                        .padding(.horizontal, applyCSS.paddingHorizontal)
                        .frame(maxHeight: .infinity)
                        .background(Palette.input, in: RoundedRectangle(cornerRadius: applyCSS.borderRadius))
                        .overlay(RoundedRectangle(cornerRadius: applyCSS.borderRadius).strokeBorder(Palette.border, lineWidth: applyCSS.borderWidth))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(applying)
            }
            // The Apply button is Button size sm: on a phone, 44pt tall.
            .frame(height: ComponentSpecs.named("button.secondary.sm").root.height)
            if let error {
                FGText(error, size: .xs, tone: .danger).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, panelCSS.paddingTop).padding(.horizontal, panelCSS.paddingHorizontal).padding(.bottom, panelCSS.paddingBottom)
        .padding(panelCSS.borderWidth)
        .frame(width: panelCSS.width, alignment: .leading)
        .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: panelCSS.borderRadius))
        .overlay(RoundedRectangle(cornerRadius: panelCSS.borderRadius).strokeBorder(Palette.border, lineWidth: panelCSS.borderWidth))
        // One layer, so the shadow falls from the panel and not from its fields too.
        .compositingGroup()
        .shadow(color: .black.opacity(Self.shadowOpacity), radius: Self.shadowBlur / 2, y: Self.shadowY)
        .onAppear {
            exact = shownExact
            focused = exactIn == nil
        }
        .onChange(of: shownExact) { _, next in if !typingExact { exact = next } }
        .onChange(of: typingExact) { _, now in if !now { commitExact() } }
        // Closing the panel saves a time still being typed.
        .onDisappear { if typingExact { commitExact() } }
    }

    static let shadowOpacity = 0.28 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .timeAdjustmentPanel
    static let shadowBlur: CGFloat = 24 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .timeAdjustmentPanel
    static let shadowY: CGFloat = 10 // web: client/src/components/sessionDetail/SessionActivityItem.module.css .timeAdjustmentPanel

    private func commitExact() {
        guard let exactIn, exact != shownExact else { return }
        let typed = exact.trimmingCharacters(in: .whitespaces)
        if typed.isEmpty { error = nil; clear(); return }
        guard let date = Self.formatter(exactIn).date(from: typed) else { error = "Use YYYY-MM-DD HH:MM:SS"; return }
        if let refusal = validate(date) { error = refusal; return }
        error = nil
        Task {
            do { try await apply(date) } catch { self.error = error.localizedDescription }
        }
    }

    /// applyRelativeTimeAdjustment from the time (or now), then the range check, then save.
    private func submit() {
        let date: Date
        do {
            date = try TimeExpression.resolve(draft, base: current)
        } catch {
            self.error = error.localizedDescription
            return
        }
        if let refusal = validate(date) { error = refusal; return }
        applying = true
        Task {
            defer { applying = false }
            do {
                try await apply(date)
                close()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

extension View {
    /// Opens a TimeAdjustmentPanel under this view (the ±), the web's way (useAnchoredPortalPosition): 6pt below it,
    /// at its left edge (`align: 'start'`) or its right (`'end'`, for a time at a row's right edge), kept on screen.
    func timeAdjustment(isPresented: Binding<Bool>, target: String, current: Date?, align: FGDropdownAlign = .left,
                        exactIn: TimeZone? = nil, validate: @escaping (Date) -> String?, clear: @escaping () -> Void = {},
                        apply: @escaping (Date) async throws -> Void) -> some View {
        fgDropdown(isPresented: isPresented, hug: true, align: align, margin: TimeAdjustmentPanel.margin,
                   offset: TimeAdjustmentPanel.offset) {
            TimeAdjustmentPanel(target: target, current: current, exactIn: exactIn, validate: validate, clear: clear, apply: apply,
                                close: { isPresented.wrappedValue = false })
        }
    }
}

extension TimeAdjustmentPanel {
    static let offset: CGFloat = 9 // web: client/src/hooks/useAnchoredPortalPosition.js gap
    static let margin: CGFloat = 8 // web: client/src/hooks/useAnchoredPortalPosition.js margin
}
