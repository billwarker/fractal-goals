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
                Button { path.append(.page("/admin")) } label: {
                    Text("ADMIN")
                        .font(Metric.font("2xs", weight: .heavy))
                        .tracking(SelectionWeb.buttonTracking)
                        .foregroundStyle(Palette.textPrimary)
                        .padding(.vertical, Metric.spacing("sm"))
                        .padding(.horizontal, SelectionWeb.adminPadH)
                        .frame(minHeight: SelectionWeb.adminHeight)
                        .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.brand, lineWidth: SelectionWeb.hairline))
                        .contentShape(Rectangle())
                }
                .buttonStyle(BareButtonStyle())
                .padding(.top, SelectionWeb.adminTop)
                .padding(.trailing, SelectionWeb.adminRight)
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
                if let createdId { swapPage { path.append(.goals(rootId: createdId)) } }
            }
        }
        .fgModal(isPresented: $settingsOpen, size: SettingsView.modalSize) {
            SettingsView(model: SettingsModel(app: app, rootId: nil), open: nil, path: $path) {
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
                // .headerLogoWrapper: the logo with a 50pt shadow (drop-shadow), the reduced (slower) animation.
                GoalIcon(shape: levels.icon(for: goal), color: Color(hex: primary),
                         secondaryColor: Color(hex: levels.secondaryColor(for: goal, dark: dark)),
                         isSmart: smart, size: SelectionWeb.logoSize, animated: app.animatedIcons, reduced: true)
                    .shadow(color: .black.opacity(SelectionWeb.logoShadowAlpha), radius: SelectionWeb.logoShadowRadius)
                // .titleOverlay at phone width: 1.5rem, 800, 1pt apart, on a 1.1 line, within 90%.
                Text("FRACTAL GOALS")
                    .font(Metric.font(size: SelectionWeb.titleSize, weight: .heavy))
                    .tracking(SelectionWeb.titleTracking)
                    .lineHeight(SelectionWeb.titleSize, SelectionWeb.titleLineHeight)
                    .multilineTextAlignment(.center)
                    .frame(width: SelectionWeb.logoSize * SelectionWeb.titleWidthShare)
                    .foregroundStyle(Color(hex: text))
                    .shadow(color: text == "#1a1a1a" ? .clear : .black.opacity(SelectionWeb.titleShadowAlpha),
                            radius: SelectionWeb.titleShadowRadius, y: SelectionWeb.titleShadowY)
                    .accessibilityAddTraits(.isHeader)
            }
            // .profileContainer: 30 under the logo, the welcome line over the two buttons.
            VStack(spacing: Metric.spacing("md")) {
                // .welcomeText: xs, 800, 2pt apart, upper case, muted; the name in the text colour.
                (Text("WELCOME, ").foregroundStyle(Palette.textMuted)
                 + Text(model.welcomeName.uppercased()).foregroundStyle(Palette.textPrimary))
                    .font(Metric.font("xs", weight: .heavy)).tracking(SelectionWeb.welcomeTracking)
                HStack(spacing: Metric.spacing("sm")) {
                    profileButton("SETTINGS") { settingsOpen = true }
                    profileButton("LOGOUT") { Task { await app.signOut() } }
                }
            }
            .padding(.top, SelectionWeb.profileTop - Metric.spacing("lg"))
        }
    }

    /// .profileButton: 40 tall, 6 / 20 padding, a hairline border on the small radius, 2xs at 800, 1.5pt apart.
    private func profileButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Metric.font("2xs", weight: .heavy)).tracking(SelectionWeb.buttonTracking)
                .foregroundStyle(Palette.textPrimary)
                .padding(.vertical, SelectionWeb.buttonPadV).padding(.horizontal, SelectionWeb.buttonPadH)
                .frame(minHeight: SelectionWeb.buttonHeight)
                .overlay(RoundedRectangle(cornerRadius: Metric.radius("sm")).strokeBorder(Palette.border, lineWidth: SelectionWeb.hairline))
                .contentShape(Rectangle())
        }
        .buttonStyle(BareButtonStyle())
    }

    /// .card at phone width: centred, at least 144 tall, padding 20; .cardContent centred in it, .cardFooter at its
    /// foot; the title is the card's one button (its hit area the whole card), the delete × over its corner.
    private func card(_ fractal: SelectionModel.Fractal) -> some View {
        let levels = app.goalLevels(rootId: fractal.id)
        let openFractal = { swapPage { path.append(.goals(rootId: fractal.id)) } }
        // The whole card opens the fractal (.cardOpen::after covers it) and lifts as it's pressed (.card:active).
        return Button(action: openFractal) { VStack(spacing: .zero) {
            VStack(spacing: .zero) {
                // .cardTitle is an <h3> holding the .cardOpen <button>: the title is drawn once, and read as both the
                // heading and the button, each at the title row's box.
                FGText(fractal.name, size: .xl, weight: .bold)
                    .multilineTextAlignment(.center)
                    .frame(minHeight: SelectionWeb.cardTitleHeight)
                    .accessibilityAddTraits(.isHeader)
                    .overlay {
                        Color.clear
                            .accessibilityElement()
                            .accessibilityLabel(fractal.name)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction(.default, openFractal)
                    }
                .padding(.vertical, Metric.spacing("xs"))
                .padding(.bottom, Metric.spacing("sm"))
                // .cardType: xs, bold, upper case, 0.5pt apart, secondary.
                Text(typeDisplayName(fractal.type).uppercased())
                    .font(Metric.font("xs", weight: .bold)).tracking(SelectionWeb.typeTracking)
                    .foregroundStyle(Palette.textSecondary)
                GoalIcon(shape: levels.icon(for: fractal.goal),
                         color: Color(hex: levels.color(for: fractal.goal, dark: dark)),
                         secondaryColor: Color(hex: levels.secondaryColor(for: fractal.goal, dark: dark)),
                         isSmart: fractal.isSmart, size: SelectionWeb.typeIcon)
                    .padding(.top, Metric.spacing("sm"))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            FGText(SelectionModel.createdLabel(fractal.createdAt), size: .xxs, tone: .secondary)
                .frame(maxWidth: .infinity)
        }
        .multilineTextAlignment(.center)
        .padding(SelectionWeb.cardPadding)
        .frame(maxWidth: .infinity, minHeight: SelectionWeb.cardMinHeight)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
        .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg")).strokeBorder(Palette.border, lineWidth: SelectionWeb.hairline))
        .contentShape(RoundedRectangle(cornerRadius: Metric.radius("lg")))
        }
        .buttonStyle(FractalCardStyle())
        .overlay(alignment: .topTrailing) {
            // .deleteBtn: a 30pt circle 8 from the corner, its × at 14, muted and 75% on touch screens.
            Button { deleting = fractal } label: {
                FGIcon(WebIcons.close, size: SelectionWeb.deleteIcon).foregroundStyle(Palette.textMuted)
                    .frame(width: SelectionWeb.deleteSide, height: SelectionWeb.deleteSide)
                    .contentShape(Circle())
            }
            .buttonStyle(BareButtonStyle())
            .opacity(SelectionWeb.deleteOpacity)
            .touchArea(SelectionWeb.deleteReach) { deleting = fractal }
            .padding(SelectionWeb.deleteInset)
            .accessibilityLabel("Delete fractal")
        }
        .accessibilityElement(children: .contain)
    }

    private var newFractalCard: some View {
        Button { creatingFractal = true } label: {
            VStack(spacing: Metric.spacing("sm")) {
                // .addIcon: 48, light, muted, 16 above the title.
                Text("+").font(Metric.font(size: SelectionWeb.addIconSize, weight: .light))
                    .lineHeight(SelectionWeb.addIconSize, SelectionWeb.addIconLineHeight)
                    .foregroundStyle(Palette.textMuted)
                    .padding(.bottom, Metric.spacing("lg") - Metric.spacing("sm"))
                FGText("New Fractal", size: .xl, weight: .bold)
            }
            .padding(SelectionWeb.cardPadding)
            .frame(maxWidth: .infinity, minHeight: SelectionWeb.cardMinHeight)
            .background(Palette.cardAlt, in: RoundedRectangle(cornerRadius: Metric.radius("lg")))
            .overlay(RoundedRectangle(cornerRadius: Metric.radius("lg"))
                .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: SelectionWeb.addBorder, dash: [6, 4])))
        }
        .buttonStyle(BareButtonStyle())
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
                         if await confirm() {
                             Haptics.destructive()
                             dismiss()
                         }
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

/// pages/Selection.module.css at phone width.
private enum SelectionWeb {
    static let hairline: CGFloat = 1 // web: client/src/pages/Selection.module.css .card
    static let cardPadding: CGFloat = 20 // web: client/src/pages/Selection.module.css .card
    static let cardMinHeight: CGFloat = 144 // web: client/src/pages/Selection.module.css .card
    static let cardTitleHeight: CGFloat = 28 // web: client/src/pages/Selection.module.css .cardTitle (20px * 1.4 line-height)
    static let typeTracking: CGFloat = 0.5 // web: client/src/pages/Selection.module.css .cardType
    static let typeIcon: CGFloat = 36 // web: client/src/pages/Selection.jsx GoalIcon size
    static let welcomeTracking: CGFloat = 2 // web: client/src/pages/Selection.module.css .welcomeText
    static let profileTop: CGFloat = 30 // web: client/src/pages/Selection.module.css .profileContainer
    static let buttonTracking: CGFloat = 1.5 // web: client/src/pages/Selection.module.css .profileButton
    static let buttonHeight: CGFloat = 40 // web: client/src/pages/Selection.module.css .profileButton
    static let buttonPadV: CGFloat = 6 // web: client/src/pages/Selection.module.css .profileButton
    static let buttonPadH: CGFloat = 20 // web: client/src/pages/Selection.module.css .profileButton
    static let deleteSide: CGFloat = 30 // web: client/src/pages/Selection.module.css .deleteBtn
    static let deleteInset: CGFloat = 8 // web: client/src/pages/Selection.module.css .deleteBtn
    static let deleteIcon: CGFloat = 14 // web: client/src/pages/Selection.jsx CloseIcon size
    static let deleteOpacity: Double = 0.75 // web: client/src/pages/Selection.module.css .deleteBtn
    static let deleteReach: CGFloat = 7 // web: client/src/pages/Selection.module.css .deleteBtn
    static let adminPadH: CGFloat = 14 // web: client/src/pages/Selection.module.css @media (max-width: 768px) .adminTopButton
    static let adminTop: CGFloat = 34 // web: client/src/pages/Selection.module.css .adminTopButton (top: 14px + 20px container offset)
    static let adminRight: CGFloat = 14 // web: client/src/pages/Selection.module.css @media (max-width: 768px) .adminTopButton
    static let adminHeight: CGFloat = 32 // web: client/src/pages/Selection.module.css .adminTopButton
    static let addIconSize: CGFloat = 48 // web: client/src/pages/Selection.module.css .addIcon
    static let addIconLineHeight: CGFloat = 72 // web: client/src/pages/Selection.module.css .addIcon (48px * 1.5 line-height)
    static let addBorder: CGFloat = 2 // web: client/src/pages/Selection.module.css .addCard
    static let logoSize: CGFloat = 200 // web: client/src/pages/Selection.jsx headerLogoSize
    static let logoShadowAlpha: Double = 0.5 // web: client/src/pages/Selection.module.css .headerLogoWrapper
    static let logoShadowRadius: CGFloat = 25 // web: client/src/pages/Selection.module.css .headerLogoWrapper
    static let titleSize: CGFloat = 24 // web: client/src/pages/Selection.jsx titleOverlay fontSize
    static let titleLineHeight: CGFloat = 26.4 // web: client/src/pages/Selection.jsx titleOverlay (24px * 1.1 line-height)
    static let titleTracking: CGFloat = 1 // web: client/src/pages/Selection.module.css .titleOverlay
    static let titleWidthShare: CGFloat = 0.9 // web: client/src/pages/Selection.jsx titleOverlay maxWidth
    static let titleShadowAlpha: Double = 0.8 // web: client/src/pages/Selection.jsx titleOverlay textShadow
    static let titleShadowRadius: CGFloat = 5 // web: client/src/pages/Selection.jsx titleOverlay textShadow
    static let titleShadowY: CGFloat = 2 // web: client/src/pages/Selection.jsx titleOverlay textShadow
}

/// `.card:active`: the card rises 2pt and shrinks to 99% while pressed.
private struct FractalCardStyle: ButtonStyle {
    static let pressedLift: CGFloat = -2 // web: client/src/pages/Selection.module.css .card:active
    static let pressedScale: CGFloat = 0.99 // web: client/src/pages/Selection.module.css .card:active

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Self.pressedScale : 1)
            .offset(y: configuration.isPressed ? Self.pressedLift : 0)
    }
}
