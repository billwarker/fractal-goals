import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// Session row inside the day pane: template badge, completion state mark, credit menu, and Start/End/Duration.
/// @web programs/ProgramDaySessionRow
struct ProgramDaySessionRow: View {
    let model: ProgramCalendarModel
    let programId: String
    let date: String
    let session: JSONValue
    let canEdit: Bool
    @Binding var path: [Route]
    let run: (@escaping () async throws -> Void) -> Void
    let reload: () async -> Void

    @State private var showingMenu = false

    var body: some View {
        let actions = ProgramCalendarModel.creditActions(session, canEdit: canEdit)
        let name = session["template"]?["name"]?.string ?? session["template_name"]?.string ?? session["name"]?.string ?? "Session"
        let completed = session["completed"]?.bool == true
        let paused = session["is_paused"]?.bool == true
        let start = formatClockTime(session["session_start"]?.string)
        let end = formatClockTime(session["session_end"]?.string ?? session["completed_at"]?.string)
        let duration = formatDurationHuman(session["total_duration_seconds"]?.number)

        VStack(alignment: .leading, spacing: ProgramsWeb.toolbarGap) {
            HStack(spacing: Metric.spacing("sm")) {
                Button {
                    if let id = session["id"]?.string { swapPage { path.append(.session(rootId: model.rootId, sessionId: id)) } }
                } label: {
                    HStack(spacing: ProgramsWeb.toolbarGap) {
                        FeedTemplateBadge(name: name, color: SessionCardContent.templateColor(session))
                        if completed {
                            Image(systemName: "checkmark.circle.fill")
                                .resizable().scaledToFit()
                                .frame(width: ProgramsWeb.iconXl, height: ProgramsWeb.iconXl)
                                .foregroundStyle(Palette.success)
                        } else if paused {
                            Image(systemName: "pause.circle.fill")
                                .resizable().scaledToFit()
                                .frame(width: ProgramsWeb.iconXl, height: ProgramsWeb.iconXl)
                                .foregroundStyle(Palette.warning)
                        } else {
                            Image(systemName: "clock.fill")
                                .resizable().scaledToFit()
                                .frame(width: ProgramsWeb.iconLg, height: ProgramsWeb.iconLg)
                                .foregroundStyle(Palette.brand)
                        }
                    }
                }
                .buttonStyle(BareButtonStyle())
                Spacer(minLength: Metric.spacing("xs"))
                if !actions.isEmpty, let sessionId = session["id"]?.string {
                    Button { showingMenu.toggle() } label: {
                        Image(systemName: "ellipsis")
                            .resizable().scaledToFit()
                            .frame(width: ProgramsWeb.iconMd, height: ProgramsWeb.iconMd)
                            .foregroundStyle(Palette.textMuted)
                            .frame(width: ProgramsWeb.iconTargetW, height: ProgramsWeb.iconTargetSm)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(BareButtonStyle())
                    .accessibilityLabel("Session credit")
                    .fgDropdown(isPresented: $showingMenu, width: ProgramsWeb.dropdownWidth) {
                        FGDropdownMenu {
                            ForEach(Array(actions.enumerated()), id: \.offset) { idx, action in
                                FGDropdownMenuItem(action.label, first: idx == 0) {
                                    showingMenu = false
                                    run {
                                        try await model.setCredit(
                                            programId: programId,
                                            date: date,
                                            sessionId: sessionId,
                                            disposition: action.disposition,
                                            templateId: action.templateId
                                        )
                                        await reload()
                                    }
                                }
                            }
                        }
                    }
                }
            }
            HStack(spacing: ProgramsWeb.sectionGap) {
                HStack(spacing: ProgramsWeb.cellGap) {
                    FGText("Start", size: .xxs, tone: .muted)
                    FGText(start, size: .xxs, weight: .medium)
                }
                HStack(spacing: ProgramsWeb.cellGap) {
                    FGText("End", size: .xxs, tone: .muted)
                    FGText(end, size: .xxs, weight: .medium)
                }
                if let duration {
                    FGText(duration, size: .xxs, tone: .secondary)
                }
            }
        }
    }

    private func formatClockTime(_ text: String?) -> String {
        guard let parsed = text.flatMap(SessionCardContent.parseDate) else { return "—" }
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "h:mm a"
        return formatter.string(from: parsed)
    }

    private func formatDurationHuman(_ seconds: Double?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let totalMinutes = Int((seconds / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours) \(hours == 1 ? "hour" : "hours") \(minutes) \(minutes == 1 ? "minute" : "minutes")"
        } else if hours > 0 {
            return "\(hours) \(hours == 1 ? "hour" : "hours")"
        } else if minutes > 0 {
            return "\(minutes) \(minutes == 1 ? "minute" : "minutes")"
        }
        return "< 1 minute"
    }
}
