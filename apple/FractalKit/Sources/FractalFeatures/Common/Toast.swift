import Foundation

/// A passing message over whatever page is open (the web's notify and ActionToast), with one action at most.
public struct Toast: Identifiable, Sendable {
    public let id = UUID()
    public let message: String
    public let details: String?
    public let actionLabel: String?
    public let duration: Duration
    public let action: (@MainActor @Sendable () -> Void)?

    public init(message: String, details: String? = nil, actionLabel: String? = nil, duration: Duration = .seconds(4),
                action: (@MainActor @Sendable () -> Void)? = nil) {
        self.message = message
        self.details = details
        self.actionLabel = actionLabel
        self.duration = duration
        self.action = action
    }
}

extension AppModel {
    /// Shows a toast in place of any already up.
    public func show(_ toast: Toast) {
        self.toast = toast
        Task { [weak self] in
            try? await Task.sleep(for: toast.duration)
            self?.dismiss(toast.id)
        }
    }

    public func dismiss(_ id: UUID) {
        if toast?.id == id { toast = nil }
    }
}
