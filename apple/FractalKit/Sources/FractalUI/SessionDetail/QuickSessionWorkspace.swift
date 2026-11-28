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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(model.name.isEmpty ? "Quick Session" : model.name).font(Metric.font(size: 20, weight: .bold))
                        .foregroundStyle(Palette.textPrimary).accessibilityAddTraits(.isHeader)
                    if model.completed {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success).accessibilityLabel("Completed")
                    }
                }
                HStack(alignment: .top, spacing: 24) {
                    meta("Session Start", session?["session_start"]?.string ?? session?["created_at"]?.string)
                    meta("Last Modified", session?["updated_at"]?.string)
                }
                // Only a quick session left unfinished needs completing.
                if !model.completed {
                    Button { run { try await model.setCompleted(true) } } label: {
                        Text("✓ Complete").font(Metric.font(size: 14, weight: .medium)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(Palette.success, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            if model.quickInstances.isEmpty {
                VStack(spacing: 6) {
                    Text("This quick session has no activities").font(Metric.font(size: 16, weight: .semibold)).foregroundStyle(Palette.textPrimary)
                    Text("Its template is empty. Add activities to the template in Manage Session Templates, then start a new quick session.")
                        .font(Metric.font(size: 13)).foregroundStyle(Palette.textSecondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(16)
            } else {
                VStack(spacing: 16) {
                    let instances = model.quickInstances
                    ForEach(Array(instances.enumerated()), id: \.offset) { index, instance in
                        SessionActivityCard(model: model, instance: instance, sectionIndex: 0, itemIndex: index, itemCount: instances.count,
                                            position: index + 1, run: run, startTimer: { _, _ in })
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ThemeColor("color-border-card"), lineWidth: 1))
    }

    private func meta(_ label: String, _ value: String?) -> some View {
        let date = value.flatMap(SessionCardContent.parseDate)
        let formatter = DateFormatter()
        formatter.timeZone = model.timeZone
        formatter.dateFormat = "MMM d, yyyy, h:mm a"
        return VStack(alignment: .leading, spacing: 2) {
            Text(label).font(Metric.font(size: 11)).foregroundStyle(Palette.textMuted)
            Text(date.map(formatter.string(from:)) ?? "-").font(Metric.font(size: 13)).foregroundStyle(date == nil ? Palette.textMuted : Palette.textPrimary)
        }
    }
}
