import FractalAPI
import FractalDesign
import FractalFeatures
import SwiftUI

/// The Notes page at phone width: the count, then the timeline grouped by day.
struct NotesView: View {
    @State var model: NotesModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @State private var editing: String?
    @State private var draft = ""
    @State private var deleting: JSONValue?
    var scrolls = true

    var body: some View {
        VStack(spacing: 0) {
            FractalHeader(rootId: model.rootId, current: .notes,
                          rootGoal: ((try? app.account?.mirror.entity("goal", id: model.rootId)) ?? nil)?.data,
                          levels: app.goalLevels(rootId: model.rootId), path: $path)
            Group {
                if scrolls { ScrollView { timeline } } else { timeline.frame(maxHeight: .infinity, alignment: .top) }
            }
        }
        .background(Palette.appBackground)
        .task { await model.observe() }
        .confirmationDialog("Delete this note?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let note = deleting { Task { try? await model.delete(note) } }
                deleting = nil
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var timeline: some View {
        LazyVStack(alignment: .leading, spacing: Metric.spacing("md")) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Notes").font(Metric.font("2xl", weight: .bold)).foregroundStyle(Palette.textPrimary)
                Text("\(model.total) note\(model.total == 1 ? "" : "s")").font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
            }
            if model.groups.isEmpty {
                Text("No notes yet. Write them on sessions, goals and program days.")
                    .font(Metric.font("md")).foregroundStyle(Palette.textMuted).padding(.top, Metric.spacing("lg"))
            }
            ForEach(model.groups) { group in
                Text(group.date).font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textMuted)
                    .textCase(.uppercase).padding(.top, Metric.spacing("sm"))
                    .accessibilityAddTraits(.isHeader)
                ForEach(group.notes, id: \.self) { note in card(note) }
            }
        }
        .padding(Metric.spacing("md"))
    }

    private func card(_ note: JSONValue) -> some View {
        let id = note["id"]?.string ?? ""
        return VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
            HStack(spacing: Metric.spacing("sm")) {
                Text(NotesModel.typeLabel(note)).font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.textSecondary)
                if let kind = NotesModel.kindLabel(note), kind != NotesModel.typeLabel(note) {
                    Text(kind).font(Metric.font("2xs", weight: .bold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Palette.brand.color(dark: true).opacity(0.2), in: Capsule()).foregroundStyle(Palette.brand)
                }
                Spacer()
                Text(model.time(note)).font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                Menu {
                    Button("Edit") {
                        draft = note["content"]?.string ?? ""
                        editing = id
                    }
                    Button("Delete", role: .destructive) { deleting = note }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 32, height: 32).foregroundStyle(Palette.textMuted)
                }
                .accessibilityLabel("Note options")
            }
            if let pin = NotesModel.carryForwardLabel(note) {
                Label(pin, systemImage: "pin.fill").font(Metric.font("2xs")).foregroundStyle(Palette.warning)
            }
            if editing == id {
                TextEditor(text: $draft).frame(minHeight: 100).scrollContentBackground(.hidden)
                    .padding(Metric.spacing("sm")).background(Palette.input, in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                HStack {
                    Button("Cancel") { editing = nil }.buttonStyle(AppButtonStyle(variant: .secondary))
                    Button("Save") {
                        let content = draft
                        editing = nil
                        Task { try? await model.save(note, content: content) }
                    }
                    .buttonStyle(AppButtonStyle())
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                Text(markdown(note["content"]?.string ?? "")).font(Metric.font("md")).foregroundStyle(Palette.textPrimary)
                    .tint(Palette.brand).textSelection(.enabled)
            }
        }
        .padding(Metric.spacing("md"))
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).stroke(Palette.border))
    }

    /// The note's markdown, keeping its line breaks.
    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
