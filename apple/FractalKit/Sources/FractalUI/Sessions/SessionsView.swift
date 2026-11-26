import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The Sessions page at phone width: one card per session (components/sessions/SessionCard.jsx).
struct SessionsView: View {
    @State var model: SessionsModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var scrolls = true

    var body: some View {
        VStack(spacing: 0) {
            let levels = app.goalLevels(rootId: model.rootId)
            FractalHeader(rootId: model.rootId, current: .sessions,
                          rootGoal: ((try? app.account?.mirror.entity("goal", id: model.rootId)) ?? nil)?.data,
                          levels: levels, path: $path)
            Group {
                if scrolls { ScrollView { list(levels) } } else { list(levels).frame(maxHeight: .infinity, alignment: .top) }
            }
        }
        .background(Palette.appBackground)
        .task { await model.observe() }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func list(_ levels: GoalLevels) -> some View {
        VStack(spacing: Metric.spacing("md")) {
            if model.cards.isEmpty {
                Text("No sessions in the last 90 days.").font(Metric.font("md")).foregroundStyle(Palette.textMuted)
                    .padding(.top, Metric.spacing("2xl"))
            }
            ForEach(model.cards) { card(for: $0, levels: levels) }
        }
        .padding(Metric.spacing("md"))
    }

    private func card(for card: SessionsModel.Card, levels: GoalLevels) -> some View {
        let dark = scheme == .dark
        let selected = model.selectedId == card.id
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack {
                Text(model.startLabel(card)).font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                Spacer()
                Text(card.duration).font(Metric.font("sm").monospacedDigit()).foregroundStyle(Palette.textSecondary)
                StatusBadge(completed: card.completed, paused: card.paused).accessibilityLabel(card.status)
                Label("\(card.notesCount)", systemImage: "note.text").labelStyle(.titleAndIcon)
                    .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    .accessibilityLabel("\(card.notesCount) notes")
            }
            Text(card.name).font(Metric.font("lg", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            if let template = card.templateName {
                Text(template).font(Metric.font("xs", weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(Color(hex: ThemeColors.textColor(on: card.templateColor)))
                    .background(Color(hex: card.templateColor), in: Capsule())
            }
            if !card.goals.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(card.goals.prefix(3).enumerated()), id: \.offset) { _, goal in
                        let type: JSONValue = .string(goal["type"]?.string ?? goal["attributes"]?["type"]?.string ?? "ImmediateGoal")
                        Text(goal["name"]?.string ?? "").font(Metric.font("xs", weight: .semibold)).lineLimit(1)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .foregroundStyle(Color(hex: levels.textColor(for: ["type": type], dark: dark)))
                            .background(Color(hex: levels.color(for: ["type": type], dark: dark)), in: Capsule())
                    }
                    if card.goals.count > 3 {
                        Text("+\(card.goals.count - 3)").font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Open →") { path.append(.web("/\(model.rootId)/session/\(card.id)")) }
                    .font(Metric.font("sm", weight: .semibold)).foregroundStyle(Palette.brand)
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg"))
            .stroke(selected ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.border), lineWidth: selected ? 2 : 1))
        .contentShape(Rectangle())
        .onTapGesture { model.selectedId = card.id }
    }
}

/// CompletionCheckBadge: a tick when done, a pause sign when paused, a pulse while in progress.
struct StatusBadge: View {
    let completed: Bool
    let paused: Bool

    var body: some View {
        Image(systemName: completed ? "checkmark.circle.fill" : paused ? "pause.circle.fill" : "circle.dotted")
            .foregroundStyle(completed ? AnyShapeStyle(Palette.success) : paused ? AnyShapeStyle(Palette.warning) : AnyShapeStyle(Palette.brand))
            .font(.system(size: 14))
    }
}
