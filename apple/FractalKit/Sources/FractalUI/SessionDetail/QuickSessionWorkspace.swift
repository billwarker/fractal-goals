import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// QuickSessionWorkspace: a quick session's name, when it started and changed, Complete while it's
/// unfinished, and its activities' values (no timers, sections or side pane).
struct QuickSessionWorkspace: View {
    let model: SessionDetailModel
    let run: (@escaping () async throws -> Void) -> Void

    var body: some View {
        let session = model.session
        VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
            VStack(alignment: .leading, spacing: Metric.spacing("md")) {
                HStack(spacing: Metric.spacing("sm")) {
                    Text(model.name.isEmpty ? "Quick Session" : model.name).font(Metric.font(size: 20, weight: .bold))
                        .foregroundStyle(Palette.textPrimary).accessibilityAddTraits(.isHeader)
                    if model.completed {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success).accessibilityLabel("Completed")
                    }
                }
                HStack(alignment: .top, spacing: Metric.spacing("xl")) {
                    meta("Session Start", session?["session_start"]?.string ?? session?["created_at"]?.string)
                    meta("Last Modified", session?["updated_at"]?.string)
                }
                // Only a quick session left unfinished needs completing.
                if !model.completed {
                    Button {
                        run {
                            try await model.setCompleted(true)
                            Haptics.add()
                        }
                    } label: {
                        Text("✓ Complete").font(Metric.font("md", weight: .medium)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Palette.success, in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Metric.spacing("lg"))
            if model.quickInstances.isEmpty {
                VStack(spacing: 6) {
                    Text("This quick session has no activities").font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text("Its template is empty. Add activities to the template in Manage Session Templates, then start a new quick session.")
                        .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(Metric.spacing("lg"))
            } else {
                VStack(spacing: Metric.spacing("lg")) {
                    let instances = model.quickInstances
                    ForEach(Array(instances.enumerated()), id: \.offset) { index, instance in
                        SessionActivityCard(model: model, instance: instance, sectionIndex: 0, itemIndex: index, itemCount: instances.count,
                                            position: index + 1, run: run, startTimer: { _, _ in })
                    }
                }
                .padding(.bottom, Metric.spacing("lg"))
            }
        }
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }

    private func meta(_ label: String, _ value: String?) -> some View {
        let date = value.flatMap(SessionCardContent.parseDate)
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d, yyyy, h:mm a"
        return VStack(alignment: .leading, spacing: Metric.spacing("2xs")) {
            Text(label).font(Metric.font("2xs")).foregroundStyle(Palette.textMuted)
            Text(date.map(formatter.string(from:)) ?? "-").font(Metric.font("sm")).foregroundStyle(date == nil ? Palette.textMuted : Palette.textPrimary)
        }
    }
}
