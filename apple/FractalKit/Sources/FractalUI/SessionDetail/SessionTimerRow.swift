import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

enum SessionTimerPhase { case idle, running, paused, done }
enum SessionTimerTime: String { case start, stop }

/// SessionTimerRow.jsx: start, stop, duration and their actions on one line, for activities and circuits.
/// Times open the relative adjustment panel only when `saveTime` is given (an activity's); a circuit's are read only here.
/// @web sessionDetail/SessionTimerRow
struct SessionTimerRow<IdleField: View>: View {
    let phase: SessionTimerPhase
    let start: Date?
    let stop: Date?
    /// The session's start: a time on another day names its day.
    let reference: Date?
    let timeZone: TimeZone
    /// The duration (or what's left of a countdown) at a moment, and whether it's nearly out.
    let duration: (Date) -> (text: String, alert: Bool)
    var saveTime: ((SessionTimerTime, Date?) -> Void)?
    var entity = "activity"
    var disabled = false
    let onStart: () -> Void
    let onReset: () -> Void
    let onComplete: () -> Void
    @ViewBuilder let idleField: IdleField
    @State private var openTime: SessionTimerTime?
    @Environment(\.viewport) private var viewport

    /// `@media (max-width: 389px)`: hours and minutes only, and Complete is its check alone.
    private var narrow: Bool { viewport.atMost(SessionTimerWeb.narrow) }

    var body: some View {
        HStack(spacing: Metric.spacing("sm")) {
            if phase == .idle {
                idleField.frame(maxWidth: .infinity)
                action("Start timer", fill: Palette.brand, handler: onStart) {
                    FGIcon(WebIcons.play, size: SessionTimerWeb.playIcon)
                    Text("Start")
                }
                .foregroundStyle(.white)
                action("Complete \(entity)", handler: onComplete) { FGIcon(WebIcons.completionCheck, size: WebCSS.SessionTimerRow.check.width) }
                    .foregroundStyle(Palette.success)
            } else {
                times
                action("Reset timer", handler: onReset) { FGIcon(WebIcons.reset, size: SessionTimerWeb.resetIcon) }
                    .foregroundStyle(Palette.textSecondary)
                if phase != .done {
                    action("Complete \(entity)", fill: Palette.success, handler: onComplete) {
                        FGIcon(WebIcons.completionCheck, size: WebCSS.SessionTimerRow.check.width)
                        if !narrow { Text("Complete") }
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }

    private var times: some View {
        HStack(spacing: Metric.spacing("sm")) {
            if phase == .done { CompletionCheckBadge(checked: true).accessibilityLabel("Completed") }
            if phase == .paused {
                Text("Paused").foregroundStyle(Palette.textMuted)
            } else {
                time(.start, start)
                Text("→").foregroundStyle(Palette.textMuted).accessibilityHidden(true)
                if phase == .done { time(.stop, stop) }
            }
            Spacer(minLength: SessionTimerWeb.none)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let shown = duration(context.date)
                Text(shown.text).fontWeight(.semibold)
                    .foregroundStyle(shown.alert ? Palette.danger : phase == .running ? Palette.success : Palette.textPrimary)
                    .accessibilityLabel("Duration \(shown.text)")
            }
        }
        .timeText(size: WebCSS.SessionTimerRow.field.fontSize)
        .foregroundStyle(Palette.textPrimary)
        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
        .timerField()
    }

    @ViewBuilder private func time(_ which: SessionTimerTime, _ date: Date?) -> some View {
        let parts = TimerRowTime(date, reference: reference ?? start, timeZone: timeZone)
        let label = VStack(alignment: .leading, spacing: SessionTimerWeb.none) {
            if let day = parts.day { FGText(day, size: .xxs, tone: .muted) }
            Text(parts.minutes + (narrow ? "" : parts.seconds)).underline(openTime == which)
        }
        if let saveTime {
            let counterpart = which == .start ? stop : start
            Button { openTime = openTime == which ? nil : which } label: {
                label.frame(minHeight: WebCSS.SessionTimerRow.time.minHeight).contentShape(Rectangle())
            }
            .buttonStyle(BareButtonStyle())
            .accessibilityLabel("Edit \(which.rawValue) time, \(date.map { TimeAdjustmentPanel.formatter(timeZone).string(from: $0) } ?? "not set")")
            .accessibilityAddTraits(openTime == which ? .isSelected : [])
            .timeAdjustment(isPresented: Binding(get: { openTime == which }, set: { openTime = $0 ? which : nil }),
                            target: which.rawValue, current: date, exactIn: timeZone,
                            validate: { Self.rangeError(which, $0, counterpart: counterpart) },
                            clear: { saveTime(which, nil) }, apply: { saveTime(which, $0) })
        } else {
            label
        }
    }

    /// validateTimerRange.
    private static func rangeError(_ which: SessionTimerTime, _ date: Date, counterpart: Date?) -> String? {
        guard let counterpart else { return nil }
        if which == .start && date > counterpart { return "Start must be before stop" }
        if which == .stop && date < counterpart { return "Stop must be after start" }
        return nil
    }

    private func action(_ name: String, fill: ThemeColor? = nil, handler: @escaping () -> Void,
                        @ViewBuilder label: () -> some View) -> some View {
        Button(action: handler) {
            HStack(spacing: WebCSS.SessionTimerRow.button.gap) { label() }.timerButton(fill: fill)
        }
        .buttonStyle(BareButtonStyle())
        .disabled(disabled)
        .opacity(disabled ? SessionTimerWeb.disabledOpacity : 1)
        .accessibilityLabel(name)
    }
}

enum SessionTimerWeb {
    static let none: CGFloat = 0 // web: client/src/components/sessionDetail/SessionTimerRow.module.css .button
    static let narrow: CGFloat = 389 // web: client/src/components/sessionDetail/SessionTimerRow.module.css @media
    static let playIcon: CGFloat = 13 // web: client/src/components/sessionDetail/SessionTimerRow.jsx PlayIcon size
    static let resetIcon: CGFloat = 18 // web: client/src/components/sessionDetail/SessionTimerRow.jsx ResetIcon size
    static let disabledOpacity: Double = 0.55 // web: client/src/components/sessionDetail/SessionTimerRow.module.css .button:disabled
}

extension View {
    /// .field and .input: a 44pt box on the input's background.
    func timerField(invalid: Bool = false) -> some View {
        let css = WebCSS.SessionTimerRow.field.self
        let shape = RoundedRectangle(cornerRadius: css.borderRadius)
        return padding(.horizontal, css.paddingHorizontal)
            .frame(maxWidth: .infinity, alignment: .leading).frame(height: css.height)
            .background(Palette.input, in: shape)
            .overlay(shape.strokeBorder(invalid ? Palette.danger : Palette.border, lineWidth: css.borderWidth))
    }

    /// .button: at least 44pt square; filled, it has no border of its own.
    func timerButton(fill: ThemeColor? = nil, padded: Bool = true) -> some View {
        let css = WebCSS.SessionTimerRow.button.self
        let shape = RoundedRectangle(cornerRadius: css.borderRadius)
        return font(ComponentSpecs.named("text.md.medium").root.font).lineLimit(1)
            .padding(.horizontal, padded ? css.paddingHorizontal : SessionTimerWeb.none)
            .frame(minWidth: css.minWidth).frame(height: css.height)
            .background(fill ?? Palette.input, in: shape)
            .overlay { if fill == nil { shape.strokeBorder(Palette.border, lineWidth: css.borderWidth) } }
            .contentShape(shape)
    }
}

/// PlannedValueChip under a started timer: "(plan 30m)". A reference only; nothing ends by itself.
/// @web sessionDetail/PlannedValueChip
struct PlannedDurationHint: View {
    let planned: String

    var body: some View {
        FGText("(plan \(planned))", size: .sm, tone: .muted, weight: .semibold)
            .accessibilityLabel("Planned \(planned)")
    }
}
