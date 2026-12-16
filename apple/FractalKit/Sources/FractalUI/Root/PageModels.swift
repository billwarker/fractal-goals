import FractalFeatures
import SwiftUI

/// The main pages' models, kept for as long as the fractal is open, as the web keeps its query cache: going
/// back to a page shows it as it was at once, its reads still running while it's away (they re-read only when
/// their kind of record changes). MainView drops them all when it goes (leaving the fractal, or a UI test's
/// open link).
@MainActor
final class PageModels {
    private var models: [String: AnyObject] = [:]
    private var reads: [Task<Void, Never>] = []

    /// The page's model for `key`, made (and its reads started) the first time.
    func model<Model: AnyObject>(_ key: String, make: () -> Model, reads read: @escaping @MainActor (Model) async -> Void) -> Model {
        if let kept = models[key] as? Model { return kept }
        let made = make()
        models[key] = made
        reads.append(Task { await read(made) })
        return made
    }

    func stopAll() {
        reads.forEach { $0.cancel() }
        reads.removeAll()
        models.removeAll()
    }
}
