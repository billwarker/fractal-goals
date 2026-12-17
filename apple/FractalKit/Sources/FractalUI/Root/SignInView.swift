import FractalDesign
import FractalFeatures
import SwiftUI

/// Log in and sign up, as the web's AuthModal: the same fields, checks and wording.
/// @web modals/AuthModal
struct SignInView: View {
    @State var form: SignInModel
    @Environment(\.openURL) private var openURL
    let appURL: URL

    private enum Layout {
        static let headerPadX: CGFloat = 12 // web: client/src/components/atoms/Modal.module.css @media (max-width: 768px) .header
        static let headerPadY: CGFloat = 12 // web: client/src/components/atoms/Modal.module.css @media (max-width: 768px) .header
        static let headerMinHeight: CGFloat = 68 // web: client/src/components/atoms/Modal.module.css .header
        static let formPadX: CGFloat = 48 // web: client/src/components/modals/AuthModal.module.css .form + ModalBody horizontal padding
        static let formPadTop: CGFloat = 52 // web: client/src/components/modals/AuthModal.module.css .form + ModalBody top padding
        static let formPadBottom: CGFloat = 44 // web: client/src/components/modals/AuthModal.module.css .form + ModalFooter bottom padding
        static let fieldSpacing: CGFloat = 8 // web: client/src/components/modals/AuthModal.module.css .formGroup (compensates 4pt taller FormField)
        static let footerTopPad: CGFloat = 50 // web: client/src/components/modals/AuthModal.module.css .actions
        static let borderWidth: CGFloat = 1 // web: client/src/components/modals/AuthModal.module.css .actions
        static let linkButtonHeight: CGFloat = 33 // web: client/src/components/modals/AuthModal.module.css .toggleButton
        static let linkButtonPadY: CGFloat = 8 // web: client/src/components/modals/AuthModal.module.css .toggleButton
        static let errorPad: CGFloat = 10 // web: client/src/components/modals/AuthModal.module.css .errorMessage
        static let errorBgOpacity: Double = 0.1 // web: client/src/components/modals/AuthModal.module.css .errorMessage
        static let actionsGap: CGFloat = 10 // web: client/src/components/modals/AuthModal.module.css .actions
        static let maxWidth: CGFloat = 450 // web: client/src/components/modals/AuthModal.module.css .modalContent
    }

    var body: some View {
        let edge = ComponentSpecs.modalBackdrop.root.padding.top
        ZStack {
            Rectangle().fill(Palette.appBackground).ignoresSafeArea()
            FGModalPanel(presentation: .card) {
                VStack(spacing: 0) {
                    HStack {
                        FGText(form.title, size: .xl, weight: .bold)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Layout.headerPadX)
                    .padding(.vertical, Layout.headerPadY)
                    .frame(minHeight: Layout.headerMinHeight)
                    .overlay(alignment: .bottom) { Rectangle().fill(Palette.border).frame(height: Layout.borderWidth) }

                    FittingScroll {
                        VStack(alignment: .leading, spacing: Layout.fieldSpacing) {
                            if form.mode == .logIn {
                                FormField(label: "Username or Email", text: $form.usernameOrEmail, placeholder: "Quantum Traveler",
                                          error: form.error("usernameOrEmail"), content: .username) { form.leave("usernameOrEmail") }
                            } else {
                                FormField(label: "Username", text: $form.username, placeholder: "Explorer",
                                          error: form.error("username"), content: .username) { form.leave("username") }
                                FormField(label: "Email", text: $form.email, placeholder: "void@nebula.io",
                                          error: form.error("email"), content: .email) { form.leave("email") }
                                FormField(label: "Invite Key", text: $form.inviteKey, placeholder: "fg_invite_...",
                                          error: form.error("inviteKey"), content: .code) { form.leave("inviteKey") }
                            }
                            VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                FormField(label: "Password", text: $form.password, placeholder: "••••••••", secure: true,
                                          error: form.error("password"), content: form.mode == .logIn ? .password : .newPassword) {
                                    form.leave("password")
                                }
                                if form.mode == .signUp {
                                    FGText("Password must be at least 8 characters long, contain an uppercase letter, and a number.", size: .xs, tone: .muted)
                                }
                            }
                            if form.mode == .logIn {
                                Button(action: { Task { await form.forgotPassword() } }) {
                                    FGText(form.isSendingReset ? "Sending reset link..." : "Forgot password?", size: .sm)
                                        .padding(.vertical, Layout.linkButtonPadY)
                                        .frame(minHeight: Layout.linkButtonHeight)
                                        .contentShape(Rectangle())
                                }
                                .disabled(form.isSendingReset)
                            } else {
                                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                                    Toggle(isOn: $form.acceptedTerms) {
                                        FGText("I am 16 or older and I agree to the Terms of Service and Privacy Policy.", size: .sm)
                                    }
                                    .toggleStyle(CheckboxStyle())
                                    HStack(spacing: Metric.spacing("sm")) {
                                        Link("Terms of Service", destination: appURL.appending(path: "terms"))
                                            .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand)
                                        Link("Privacy Policy", destination: appURL.appending(path: "privacy"))
                                            .font(Metric.font("xs", weight: .semibold)).foregroundStyle(Palette.brand)
                                    }
                                    .padding(.leading, Metric.spacing("xl"))
                                    if let error = form.error("acceptedTerms") {
                                        FGText(error, size: .xs, tone: .danger)
                                    }
                                }
                            }
                            if let message = form.offlineMessage ?? form.generalError {
                                FGText(message, size: .xs, tone: .danger)
                                    .multilineTextAlignment(.center)
                                    .padding(Layout.errorPad)
                                    .frame(maxWidth: .infinity)
                                    .background(Palette.danger.color(dark: true).opacity(Layout.errorBgOpacity), in: RoundedRectangle(cornerRadius: Metric.radius("sm")))
                                    .accessibilityAddTraits(.updatesFrequently)
                            }
                            VStack(spacing: Layout.actionsGap) {
                                Button(form.submitLabel) { Task { await form.submit() } }
                                    .buttonStyle(AppButtonStyle())
                                    .disabled(!form.canSubmit)
                                HStack(spacing: Metric.spacing("sm")) {
                                    FGText(form.mode == .logIn ? "DON'T HAVE AN ACCOUNT?" : "ALREADY HAVE AN ACCOUNT?", size: .sm, tone: .secondary)
                                    Button(action: { form.toggleMode() }) {
                                        FGText(form.mode == .logIn ? "SIGN UP" : "LOGIN", size: .sm, weight: .bold)
                                            .frame(minHeight: Layout.linkButtonHeight)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, Layout.actionsGap)
                            }
                            .padding(.top, Layout.footerTopPad)
                            .overlay(alignment: .top) { Rectangle().fill(Palette.border).frame(height: Layout.borderWidth) }
                        }
                        .padding(.horizontal, Layout.formPadX)
                        .padding(.top, Layout.formPadTop)
                        .padding(.bottom, Layout.formPadBottom)
                    }
                }
            }
            .frame(maxWidth: Layout.maxWidth)
            .paritySurface("modal")
            .padding(edge)
        }
        .alert(form.notice ?? "", isPresented: Binding(get: { form.notice != nil }, set: { if !$0 { form.clearNotice() } })) {
            Button("OK") { form.clearNotice() }
        }
    }
}

/// The web's checkbox: a box, then its label.
struct CheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(alignment: .top, spacing: Metric.spacing("sm")) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? AnyShapeStyle(Palette.brand) : AnyShapeStyle(Palette.textMuted))
                configuration.label.foregroundStyle(Palette.textPrimary).multilineTextAlignment(.leading)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(configuration.isOn ? [.isSelected] : [])
    }
}

/// pages/ResetPassword.jsx: choose a new password from an emailed `/reset-password?token=…` link.
struct ResetPasswordView: View {
    @State var model: ResetPasswordModel
    let onSuccess: (String) -> Void
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                Text("Reset Password")
                    .font(Metric.font("2xl", weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Metric.spacing("2xl"))
                Text("Choose a new password for your Fractal Goals account.")
                    .font(Metric.font("sm"))
                    .foregroundStyle(Palette.textMuted)
                FormField(label: "New password", text: $model.password, placeholder: "••••••••", secure: true,
                          content: .newPassword)
                FormField(label: "Confirm password", text: $model.confirmPassword, placeholder: "••••••••", secure: true,
                          content: .newPassword)
                if let error = model.error {
                    Text(error)
                        .font(Metric.font("sm"))
                        .foregroundStyle(Palette.danger)
                        .padding(Metric.spacing("md"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.danger.color(dark: true).opacity(0.12), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                }
                Button(model.isSubmitting ? "Resetting..." : "Reset Password") {
                    Task {
                        if await model.submit() {
                            onSuccess("Password reset. Please log in with your new password.")
                        }
                    }
                }
                .buttonStyle(AppButtonStyle())
                .disabled(model.isSubmitting)
                Button("Back to login", action: onBack)
                    .font(Metric.font("sm", weight: .semibold))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Metric.spacing("lg"))
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.appBackground)
    }
}
