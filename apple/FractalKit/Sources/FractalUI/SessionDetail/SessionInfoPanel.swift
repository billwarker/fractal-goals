import FractalDesign
import FractalDomain
import FractalFeatures
import SwiftUI

/// SessionInfoPanel at phone width: the session's name (its template's badge when it has one) as a heading
/// with the details disclosure, the activity and session clocks, and once expanded the start and end (each
/// with "±" and edit), paused time, created and planned.
/// @web sessionDetail/SessionInfoPanel
struct SessionInfoPanel: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void
    @State private var expanded = false
    /// "start" or "end": the time being edited in place of its row's value.
    @State private var editing: String?
    @State private var editValue = Date()
    /// "start" or "stop": the time whose "±" panel is open.
    @State private var adjusting: String?

    private var start: String? { model.session?["session_start"]?.string }
    private var end: String? { model.session?["session_end"]?.string }

    var body: some View {
        VStack(alignment: .leading, spacing: .zero) {
            title.padding(.bottom, WebCSS.SessionInfoPanel.sessionInfoTitle.marginBottom)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: WebCSS.SessionInfoPanel.sessionInfoSummary.gap) {
                    HStack(spacing: WebCSS.SessionInfoPanel.durationSummaryRow.gap) {
                        clock("Activity", SessionTime.clock(model.activitySeconds(at: context.date), empty: "—"))
                        Spacer(minLength: 0)
                        clock("Session", SessionTime.clock(model.sessionSeconds(at: context.date)))
                    }
                    if let pausedAt = model.pausedAt {
                        row("Status:") {
                            Text("PAUSED \(SessionTime.clock(context.date.timeIntervalSince(pausedAt)))")
                                .font(.system(size: WebCSS.SessionInfoPanel.sessionInfoRow.fontSize, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Palette.warning)
                        }
                    }
                }
            }
            if expanded { details }
        }
        .padding(.vertical, WebCSS.SessionInfoPanel.sessionInfoPanel.paddingVertical)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: WebCSS.SessionInfoPanel.sessionInfoPanel.borderBottomWidth) }
    }

    /// .sessionInfoTitle: the name as an h2 (or the template's xl badge), and the DisclosureButton.
    private var title: some View {
        HStack(spacing: .zero) {
            Group {
                if let template = model.templateName {
                    TemplateNameBadge(name: template, color: model.templateColor, size: .xl)
                        .accessibilityElement(children: .ignore).accessibilityLabel(template)
                } else {
                    Text(model.name).font(Metric.font("xl", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                }
            }
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { expanded.toggle() } label: {
                FGIcon(WebIcons.chevron, rotation: .degrees(expanded ? 180 : 0)).foregroundStyle(Palette.textMuted)
            }
            .buttonStyle(.fgIcon(.ghost, size: .sm))
            .accessibilityLabel(expanded ? "Hide session details" : "Show session details")
        }
    }

    /// .sessionInfoDetails: under a rule, a row each.
    private var details: some View {
        let css = WebCSS.SessionInfoPanel.sessionInfoDetails.self
        return VStack(alignment: .leading, spacing: css.gap) {
            timeRow("Started:", field: "start", target: "start", value: start, counterpart: end)
            timeRow("Ended:", field: "end", target: "stop", value: end, counterpart: start)
            if (model.session?["total_paused_seconds"]?.number ?? 0) > 0 || model.paused {
                row("Paused Time:") { value(SessionTime.clock(model.session?["total_paused_seconds"]?.number)) }
            }
            row("Created:") { value(Self.date(model.session?["created_at"]?.string, in: model.timeZone)) }
            let planned = model.session?["attributes"]?["session_data"]?["total_duration_minutes"]?.number.map { String(Int($0)) }
            row("Planned:") { value("\(planned ?? "—") min") }
        }
        .padding(.top, css.paddingTop)
        .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: css.borderTopWidth) }
        .padding(.top, css.marginTop)
    }

    /// A start or end: its time, "±" when it has one, and edit; editing swaps in the date field with save and cancel.
    @ViewBuilder
    private func timeRow(_ label: String, field: String, target: String, value: String?, counterpart: String?) -> some View {
        let date = value.flatMap(SessionCardContent.parseDate)
        if editing == field {
            row(label) {
                VStack(alignment: .leading, spacing: WebCSS.SessionInfoPanel.editTimeContainer.gap) {
                    DatePicker("", selection: $editValue, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                        .environment(\.timeZone, model.timeZone)
                        .accessibilityLabel("Session \(field) time")
                    HStack(spacing: WebCSS.SessionInfoPanel.editActions.gap) {
                        Button { save(field) } label: { FGIcon(WebIcons.check, size: Self.editIconSize) }
                            .buttonStyle(.fg(.success, size: .sm))
                            .accessibilityLabel("Save time")
                        Button { editing = nil } label: { FGIcon(WebIcons.close, size: Self.editIconSize) }
                            .buttonStyle(.fg(.danger, size: .sm))
                            .accessibilityLabel("Cancel time edit")
                    }
                }
            }
        } else {
            row(label) {
                HStack(spacing: WebCSS.SessionInfoPanel.valueWithEdit.gap) {
                    Text(Self.date(value, in: model.timeZone)).font(Metric.font("xs")).foregroundStyle(Palette.textPrimary)
                    if date != nil {
                        // useRelativeTimeAdjustment({ align: 'end' }): the panel under the ± itself, at its right edge.
                        TimeAdjustmentToggle(target: target, open: Binding(get: { adjusting == target },
                                                                            set: { adjusting = $0 ? target : nil }))
                            .timeAdjustment(isPresented: Binding(get: { adjusting == target }, set: { adjusting = $0 ? target : nil }),
                                            target: target, current: date, align: .right,
                                            validate: { rangeError(target: target, $0, counterpart: counterpart) },
                                            apply: { date in try await model.updateSession([field == "start" ? "session_start" : "session_end": .string(SessionDetailsPane.iso(date))]) })
                    }
                    Button {
                        editValue = date ?? .now
                        adjusting = nil
                        editing = field
                    } label: {
                        FGIcon(WebIcons.edit, size: Self.rowIconSize).foregroundStyle(Palette.textMuted)
                            .padding(.vertical, WebCSS.SessionInfoPanel.iconButton.paddingVertical)
                            .padding(.horizontal, WebCSS.SessionInfoPanel.iconButton.paddingHorizontal)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit \(field) time")
                }
            }
        }
    }

    private func save(_ field: String) {
        let date = editValue
        editing = nil
        run { try await model.updateSession([field == "start" ? "session_start" : "session_end": .string(SessionDetailsPane.iso(date))]) }
    }

    /// validateTimerRange: a start can't pass its end.
    private func rangeError(target: String, _ date: Date, counterpart: String?) -> String? {
        guard let other = counterpart.flatMap(SessionCardContent.parseDate) else { return nil }
        if target == "start" && date > other { return "Start must be before stop" }
        if target == "stop" && date < other { return "Stop must be after start" }
        return nil
    }

    /// .sessionInfoRow: its label at the left, its value at the right.
    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .center, spacing: .zero) {
            Text(label).font(Metric.font(size: WebCSS.SessionInfoPanel.sessionInfoRow.fontSize)).foregroundStyle(Palette.textMuted)
            Spacer(minLength: Metric.spacing("sm"))
            content()
        }
        .accessibilityElement(children: .contain)
    }

    private func value(_ text: String) -> some View {
        Text(text).font(Metric.font(size: WebCSS.SessionInfoPanel.sessionInfoRow.fontSize)).foregroundStyle(Palette.textSecondary)
    }

    /// .durationSummaryItem: the label, then the clock in green.
    private func clock(_ label: String, _ value: String) -> some View {
        return HStack(alignment: .firstTextBaseline, spacing: WebCSS.SessionInfoPanel.durationSummaryItem.gap) {
            Text(label).font(Metric.font(size: WebCSS.SessionInfoPanel.durationSummaryRow.fontSize)).foregroundStyle(Palette.textMuted)
            Text(value).font(.system(size: WebCSS.SessionInfoPanel.durationSummaryRow.fontSize, weight: .semibold, design: .monospaced))
                .foregroundStyle(Palette.success)
        }
        // 12px text at the font's normal line height (1.55): the row the web lays out.
        .frame(minHeight: Self.xsLine)
    }

    static let xsLine: CGFloat = 18.6 // web: client/src/components/sessionDetail/SessionInfoPanel.module.css .durationSummaryRow

    /// formatDate: "Nov 30, 2026, 9:05 AM" in the user's time zone; "—" without one.
    static func date(_ text: String?, in timeZone: TimeZone) -> String {
        guard let date = text.flatMap(SessionCardContent.parseDate) else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.timeZone = timeZone
        formatter.dateFormat = "MMM d, yyyy, h:mm a"
        return formatter.string(from: date)
    }

    static let editIconSize: Double = 14 // web: client/src/components/sessionDetail/SessionInfoPanel.jsx CheckIcon size
    static let rowIconSize: Double = 12 // web: client/src/components/sessionDetail/SessionInfoPanel.jsx EditIcon size
}
