import Foundation

extension AppModel {
    /// The header's model for `rootId`: one per fractal, made on first use and shared by every page, so moving between
    /// pages (or into Session Detail) never shows an empty header while it reads again.
    public func header(rootId: String) -> HeaderModel {
        if let model = headerModels[rootId] { return model }
        let model = HeaderModel(app: self, rootId: rootId)
        headerModels[rootId] = model
        return model
    }

    /// Another account (or none): its headers stop reading and go.
    func dropHeaders() {
        headerModels.values.forEach { $0.stop() }
        headerModels = [:]
    }
}
