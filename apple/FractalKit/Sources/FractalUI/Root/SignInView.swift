import FractalDesign
import FractalFeatures
import SwiftUI

/// Log in and sign up, as the web's AuthModal: the same fields, checks and wording.
struct SignInView: View {
    @State var form: SignInModel
    @Environment(\.openURL) private var openURL
    let appURL: URL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metric.spacing("lg")) {
                Text(form.title)
                    .font(Metric.font("2xl", weight: .heavy))
                    .foregroundStyle(Palette.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Metric.spacing("2xl"))
                if form.mode == .logIn {
                    FormField(label: "Username or Email", text: $form.usernameOrEmail, placeholder: "Quantum Traveler",
                              error: form.error("usernameOrEmail"), content: .username) { form.leave("usernameOrEmail") }
                } else {
                    FormField(label: "Username", text: $form.username, placeholder: "Explorer",
                              error: form.error("username"), content: .username) { form.leave("username") }
                    FormField(label: "Email", text: $form.email, placeholder: "void@nebula.io",
                              error: form.error("email"), content: .email) { form.leave("email") }
                    FormField(label: "Invite Key", text: $form.inviteKey, placeholder: "fg_invite_...",
                              error: form.error("inviteKey")) { form.leave("inviteKey") }
                }
                VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                    FormField(label: "Password", text: $form.password, placeholder: "••••••••", secure: true,
                              error: form.error("password"), content: form.mode == .logIn ? .password : .newPassword) {
                        form.leave("password")
                    }
                    if form.mode == .signUp {
                        Text("Password must be at least 8 characters long, contain an uppercase letter, and a number.")
                            .font(Metric.font("xs")).foregroundStyle(Palette.textMuted)
                    }
                }
                if form.mode == .logIn {
                    Button(form.isSendingReset ? "Sending reset link..." : "Forgot password?") {
                        Task { await form.forgotPassword() }
                    }
                    .disabled(form.isSendingReset)
                    .font(Metric.font("sm"))
                    .foregroundStyle(Palette.textPrimary)
                } else {
                    VStack(alignment: .leading, spacing: Metric.spacing("xs")) {
                        Toggle(isOn: $form.acceptedTerms) {
                            Text("I am 16 or older and I agree to the [Terms of Service](\(appURL.appending(path: "terms"))) and [Privacy Policy](\(appURL.appending(path: "privacy"))).")
                                .font(Metric.font("sm"))
                        }
                        .toggleStyle(CheckboxStyle())
                        if let error = form.error("acceptedTerms") {
                            Text(error).font(Metric.font("xs")).foregroundStyle(Palette.danger)
                        }
                    }
                }
                if let message = form.offlineMessage ?? form.generalError {
                    Text(message)
                        .font(Metric.font("sm"))
                        .foregroundStyle(Palette.danger)
                        .padding(Metric.spacing("md"))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.danger.color(dark: true).opacity(0.12), in: RoundedRectangle(cornerRadius: Metric.radius("md")))
                        .accessibilityAddTraits(.updatesFrequently)
                }
                Button(form.submitLabel) { Task { await form.submit() } }
                    .buttonStyle(AppButtonStyle())
                    .disabled(!form.canSubmit)
                HStack(spacing: Metric.spacing("sm")) {
                    Text(form.mode == .logIn ? "DON'T HAVE AN ACCOUNT?" : "ALREADY HAVE AN ACCOUNT?")
                        .font(Metric.font("sm")).foregroundStyle(Palette.textSecondary)
                    Button(form.mode == .logIn ? "SIGN UP" : "LOGIN") { form.toggleMode() }
                        .font(Metric.font("sm", weight: .bold)).foregroundStyle(Palette.textPrimary)
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Metric.spacing("lg"))
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.appBackground)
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
