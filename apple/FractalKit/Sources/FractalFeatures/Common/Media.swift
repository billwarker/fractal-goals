import FractalAPI
import FractalDomain
import Foundation

/// Note attachments (client/src/utils/cloudUpload.js, useAttachmentDraft, storageApi): files go to the
/// user's connected Google Drive or Dropbox through resumable uploads, then the note names them by
/// asset id. Uploads are direct requests on the web too, so they need a connection.
@MainActor
public enum Media {
    public struct Failure: Error, LocalizedError, Sendable {
        public let message: String
        public var errorDescription: String? { message }
    }

    /// GET /storage/connections: the providers, which one uploads go to, and the limits.
    public static func connections(_ app: AppModel) -> CachedRead { CachedRead(app: app, path: "storage/connections") }

    /// The provider uploads go to: the chosen destination, else the first connected one.
    nonisolated public static func destination(_ connections: JSONValue?) -> String? {
        connections?["upload_destination"]?.string
            ?? connections?["providers"]?.array?.first { $0["connected"]?.bool == true }?["provider"]?.string
    }

    public static let maxAttachments = 8

    /// runCloudUpload: start an upload, then send it chunk by chunk from the offset the server asks for,
    /// until it answers with the asset.
    public static func upload(_ app: AppModel, rootId: String, provider: String, name: String, mimeType: String, data: Data,
                              maxBytes: Double? = nil, progress: (@MainActor (Double) -> Void)? = nil) async throws -> JSONValue {
        guard let api = app.account?.api else { throw Failure(message: OnlineAction.offlineMessage) }
        if let maxBytes, Double(data.count) > maxBytes {
            throw Failure(message: "\(name) is larger than \(Int(maxBytes / 1_048_576)) MB.")
        }
        let start: JSONValue = ["provider": .string(provider), "name": .string(name), "mime_type": .string(mimeType),
                                "size_bytes": .number(Double(data.count))]
        do {
            let begun = try await api.request("POST", "\(rootId)/media/uploads", body: try JSONEncoder().encode(start),
                                              headers: ["Content-Type": "application/json"])
            var current = try JSONDecoder().decode(JSONValue.self, from: begun.data)
            while current["asset"].present == nil {
                guard let id = current["id"]?.string, let offset = current["offset"]?.number.map(Int.init),
                      let chunk = current["chunk_bytes"]?.number.map(Int.init), chunk > 0 else {
                    throw Failure(message: "The upload failed. Retry to resume.")
                }
                let end = min(data.count, offset + chunk)
                let response = try await api.request("PUT", "\(rootId)/media/uploads/\(id)", body: data.subdata(in: offset..<end),
                                                     headers: ["Content-Type": "application/octet-stream", "Upload-Offset": String(offset)])
                let next = try JSONDecoder().decode(JSONValue.self, from: response.data)
                if next["asset"].present == nil, (next["offset"]?.number ?? 0) <= Double(offset) {
                    throw Failure(message: "Upload made no progress. Retry to resume.")
                }
                current = next
                progress?(min(1, (current["offset"]?.number ?? Double(data.count)) / Double(max(1, data.count))))
            }
            return current["asset"] ?? .null
        } catch let error as APIError {
            throw Failure(message: error.status == nil ? OnlineAction.offlineMessage : error.message)
        }
    }

    private static var token: (value: String, expires: Date)?

    /// POST /auth/media-token: a short-lived read-only token, as images and players can't send a bearer token.
    public static func mediaToken(_ app: AppModel) async -> String? {
        if let token, token.expires > Date().addingTimeInterval(30) { return token.value }
        guard let answer = try? await OnlineAction.send(app, "POST", "auth/media-token", body: [:]),
              let value = answer["media_token"]?.string else { return nil }
        token = (value, Date().addingTimeInterval(answer["expires_in"]?.number ?? 300))
        return value
    }

    /// mediaContentUrl / mediaThumbnailUrl.
    public static func url(_ app: AppModel, rootId: String, assetId: String, kind: String = "content", token: String?) -> URL? {
        guard let base = app.account?.api.configuration.baseURL else { return nil }
        var components = URLComponents(url: base.appending(path: "api/\(rootId)/media/\(assetId)/\(kind)"), resolvingAgainstBaseURL: false)
        if let token { components?.queryItems = [URLQueryItem(name: "media_token", value: token)] }
        return components?.url
    }
}
