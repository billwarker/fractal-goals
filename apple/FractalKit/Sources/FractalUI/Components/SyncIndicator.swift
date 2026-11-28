import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// SessionSyncIndicator: a pill saying where queued changes are, with Retry now, Finish it, and Review
/// for the ones the server refused (each to retry or discard).
struct SyncIndicator: View {
    @State var model: SyncStatusModel
    @State private var reviewing = false
    @State private var failure: String?

    var body: some View {
        Group {
            if let line = model.line {
                HStack(spacing: 6) {
                    Circle().fill(color(line.tone)).frame(width: 7, height: 7)
                    Text(line.label).font(Metric.font(size: 12, weight: .medium)).foregroundStyle(Palette.textPrimary)
                    if let detail = line.detail {
                        Text("· \(detail)").font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let session = line.finishSession {
                        action("Finish it") {
                            Task { do { try await model.finish(session) } catch { failure = OnlineAction.message(error) } }
                        }
                    }
                    if line.offerRetryNow { action("Retry now") { Task { await model.retryNow() } } }
                    if line.reviewable { action("Review") { reviewing = true } }
                }
                .padding(.horizontal, 10).frame(minHeight: 32)
                .background(color(line.tone).opacity(0.12), in: Capsule())
                .overlay(Capsule().strokeBorder(color(line.tone).opacity(0.4), lineWidth: 1))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .task { await model.run() }
        .sheet(isPresented: $reviewing) { review }
        .alert(failure ?? "", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) { Button("OK", role: .cancel) {} }
    }

    private func color(_ tone: SyncStatus.Tone) -> Color {
        switch tone {
        case .danger: Palette.danger.color(dark: false)
        case .warning: Palette.warning.color(dark: false)
        case .success: Palette.success.color(dark: false)
        case .muted: Palette.textMuted.color(dark: false)
        }
    }

    private func action(_ title: String, _ perform: @escaping () -> Void) -> some View {
        Button(title, action: perform).font(Metric.font(size: 12, weight: .semibold)).foregroundStyle(Palette.brand).frame(minHeight: 32)
    }

    private var review: some View {
        NavigationStack {
            List {
                Text("The server didn't accept these. Retry if something has changed, or discard to keep the server's version.")
                    .font(Metric.font(size: 13)).foregroundStyle(Palette.textSecondary)
                ForEach(model.refused) { change in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(change.title).font(Metric.font(size: 14, weight: .semibold))
                        Text(change.reason).font(Metric.font(size: 12)).foregroundStyle(Palette.textSecondary)
                        Text(change.expiry).font(Metric.font(size: 12)).foregroundStyle(Palette.textMuted)
                        HStack {
                            Button("Retry") { Task { await model.retry(change.id) } }
                            Button("Discard", role: .destructive) { Task { await model.discard(change.id) } }
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .navigationTitle("Changes that couldn't sync")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { reviewing = false } } }
        }
    }
}
