import FractalDesign
import FractalFeatures
import SwiftUI

/// pages/Selection.jsx at phone width: the header logo in the top fractal's level, the welcome and
/// profile actions, and one card per fractal.
/// @web pages/Selection
struct SelectionView: View {
    @State var model: SelectionModel
    @Binding var path: [Route]
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var deleting: SelectionModel.Fractal?
    @State private var creatingFractal = false
    @State private var settingsOpen = false
    /// Off for snapshots, which can't draw inside a scroll view.
    var scrolls = true

    private var content: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 20)
                .padding(.bottom, 30)
            VStack(spacing: Metric.spacing("md")) {
                ForEach(model.fractals) { fractal in card(fractal) }
                newFractalCard
            }
            .padding(.horizontal, Metric.spacing("md"))
        }
        .padding(.bottom, Metric.spacing("lg"))
    }

    var body: some View {
        Group {
            if scrolls { ScrollView { content } } else { content.frame(maxHeight: .infinity, alignment: .top) }
        }
        .gridPaper()
        .overlay(alignment: .topTrailing) {
            if model.isAdmin {
                Button("ADMIN") { path.append(.page("/admin")) }
                    .font(Metric.font("xs", weight: .bold))
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Palette.elevated, in: Capsule())
                    .foregroundStyle(Palette.textPrimary)
                    .padding(14)
            }
        }
        .task { await model.observe() }
        .fgModal(item: $deleting) { fractal in
            DeleteConfirmView(title: "Delete Fractal Tree?", message: "Are you sure you want to delete \"\(fractal.name)\"?",
                              requiredText: "delete") {
                await model.delete(fractal)
            }
        }
        .fgModal(isPresented: $creatingFractal) {
            NewFractalSheet(model: model) { createdId in
                creatingFractal = false
                if let createdId { path.append(.goals(rootId: createdId)) }
            }
        }
        .fgModal(isPresented: $settingsOpen, size: SettingsView.modalSize) {
            SettingsView(model: SettingsModel(app: app, rootId: nil), open: "general", path: $path) {
                settingsOpen = false
            }
        }
        .alert(model.deleteError ?? "", isPresented: Binding(get: { model.deleteError != nil },
                                                             set: { if !$0 { model.deleteError = nil } })) {
            Button("OK") { model.deleteError = nil }
        }
    }

    private var dark: Bool { scheme == .dark }

    private var header: some View {
        let top = model.headerFractal
        let levels = app.goalLevels(rootId: top?.id)
        let goal = top?.goal ?? ["type": "UltimateGoal"]
        let primary = levels.color(for: goal, dark: dark)
        let smart = top?.isSmart ?? false
        let text = smart ? "#FFFFFF" : levels.textColor(for: goal, dark: dark)
        return VStack(spacing: Metric.spacing("lg")) {
            ZStack {
                GoalIcon(shape: levels.icon(for: goal), color: Color(hex: primary),
                         secondaryColor: Color(hex: levels.secondaryColor(for: goal, dark: dark)),
                         isSmart: smart, size: 200, animated: app.animatedIcons)
                Text("FRACTAL GOALS")
                    .font(Metric.font("2xl", weight: .heavy))
                    .tracking(1)
                    .foregroundStyle(Color(hex: text))
                    .shadow(color: text == "#1a1a1a" ? .clear : .black.opacity(0.8), radius: 5, y: 2)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: Metric.spacing("sm")) {
                (Text("Welcome, ") + Text(model.welcomeName).bold())
                    .font(Metric.font("md")).foregroundStyle(Palette.textSecondary)
                HStack(spacing: Metric.spacing("sm")) {
                    profileButton("SETTINGS") { settingsOpen = true }
                    profileButton("LOGOUT") { Task { await app.signOut() } }
                }
            }
        }
    }

    private func profileButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(Metric.font("xs", weight: .bold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(Palette.textPrimary)
            .overlay(Capsule().stroke(Palette.border))
    }

    private func card(_ fractal: SelectionModel.Fractal) -> some View {
        let levels = app.goalLevels(rootId: fractal.id)
        return Button {
            model.open(fractal)
            path.append(.goals(rootId: fractal.id))
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(spacing: Metric.spacing("sm")) {
                    Text(fractal.name)
                        .font(Metric.font("xl", weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(typeDisplayName(fractal.type))
                        .font(Metric.font("xs", weight: .bold))
                        .foregroundStyle(Palette.textSecondary)
                    GoalIcon(shape: levels.icon(for: fractal.goal),
                             color: Color(hex: levels.color(for: fractal.goal, dark: dark)),
                             secondaryColor: Color(hex: levels.secondaryColor(for: fractal.goal, dark: dark)),
                             isSmart: fractal.isSmart, size: 36)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: Metric.spacing("md"))
                Text(SelectionModel.createdLabel(fractal.createdAt))
                    .font(Metric.font("2xs"))
                    .foregroundStyle(Palette.textSecondary)
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 144)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).stroke(Palette.border))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button { deleting = fractal } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.textMuted)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Delete fractal")
        }
        .accessibilityElement(children: .contain)
    }

    private var newFractalCard: some View {
        Button { creatingFractal = true } label: {
            VStack(spacing: Metric.spacing("sm")) {
                Text("+").font(Metric.font(size: 48, weight: .light)).foregroundStyle(Palette.textMuted)
                Text("New Fractal").font(Metric.font("xl", weight: .semibold)).foregroundStyle(Palette.textPrimary)
            }
            .frame(maxWidth: .infinity, minHeight: 144)
            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).stroke(Palette.border, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        }
        .buttonStyle(.plain)
    }
}

/// Native New Fractal modal (pages/Selection.jsx -> GoalModal in UltimateGoal create mode).
private struct NewFractalSheet: View {
    let model: SelectionModel
    let onCreated: (String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var description = ""
    @State private var startedAt = ""
    @State private var deadline = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        WebModal(title: "New Fractal", primary: saving ? "Creating..." : "Create Fractal",
                 primaryDisabled: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                 working: saving, error: error, primaryAction: {
                     let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                     guard !trimmed.isEmpty else { error = "Name is required"; return }
                     saving = true; error = nil
                     Task {
                         do {
                             let id = try await model.createFractal(name: trimmed, description: description, startedAt: startedAt, deadline: deadline)
                             onCreated(id)
                         } catch {
                             self.error = error.localizedDescription
                         }
                         saving = false
                     }
                 }) {
            VStack(alignment: .leading, spacing: 14) {
                FormField(label: "Name", text: $name, placeholder: "Ultimate Goal name")
                VStack(alignment: .leading, spacing: 6) {
                    Text("Description").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                    TextField("Describe your ultimate goal...", text: $description, axis: .vertical)
                        .inputFont(14).lineLimit(3, reservesSpace: true).padding(.vertical, Metric.spacing("sm")).inputBox()
                }
                HStack(alignment: .top, spacing: Metric.spacing("md")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Start date").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        DateField(day: $startedAt, latest: deadline)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Deadline").font(Metric.font("xs", weight: .bold)).foregroundStyle(Palette.textPrimary)
                        DateField(day: $deadline, earliest: startedAt)
                    }
                }
            }
        }
    }
}

/// components/modals/DeleteConfirmModal.jsx: confirm, typing a word first when asked.
struct DeleteConfirmView: View {
    /// DeleteConfirmModal.jsx's inline styles: 15px margins between its parts and after the warning, 20px
    /// above the confirmation field.
    private enum Web {
        static let gap: CGFloat = 15
        static let confirmTop: CGFloat = 20
    }

    let title: String
    let message: String
    var requiredText: String?
    var confirmText = "Delete"
    let confirm: () async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var working = false

    var body: some View {
        let mismatch = requiredText.map { typed.trimmingCharacters(in: .whitespaces).lowercased() != $0 } ?? false
        WebModal(title: title, primary: working ? "Deleting..." : confirmText, primaryDisabled: mismatch, working: working, danger: true,
                 primaryAction: {
                     working = true
                     Task {
                         if await confirm() { dismiss() }
                         working = false
                     }
                 }) {
            VStack(alignment: .leading, spacing: Web.gap) {
                FGText(message, tone: .secondary)
                if let requiredText {
                    VStack(alignment: .leading, spacing: Metric.spacing("sm")) {
                        Text("TYPE \"\(requiredText.uppercased())\" TO CONFIRM")
                            .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.danger)
                        FGTextField(text: $typed, placeholder: "Type \"\(requiredText)\"")
                    }
                    .padding(.top, Web.confirmTop - Web.gap)
                }
                // The web's warning strip: 12px text on the body's 1.55 line.
                HStack(spacing: 6) {
                    FGIcon(WebIcons.alertTriangle, size: 14)
                    Text("This action cannot be undone.").font(Metric.font("xs")).lineHeight(12, 12 * 1.55)
                }
                .foregroundStyle(Palette.danger)
                .frame(maxWidth: .infinity)
                .padding(Metric.spacing("sm"))
                .background(Color(.sRGB, red: 1, green: 82 / 255, blue: 82 / 255, opacity: 0.1), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm"))
                    .strokeBorder(Color(.sRGB, red: 1, green: 82 / 255, blue: 82 / 255, opacity: 0.2), lineWidth: 1))
            }
            .padding(.bottom, Web.gap)
        }
    }
}
