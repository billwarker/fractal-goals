/// Media the server accepts, by canonical type, with the other names systems use for it. Mirrors
/// MEDIA_TYPES in services/storage_common.py and client/src/utils/cloudUpload.js, all checked against
/// tests/fixtures/media_types.json.
public enum MediaTypes {
    public struct Spec: Sendable, Equatable {
        public let kind: String
        public let extensions: [String]
        public let aliases: [String]
    }

    public static let all: [(type: String, spec: Spec)] = [
        ("image/jpeg", Spec(kind: "image", extensions: [".jpg", ".jpeg"], aliases: [])),
        ("image/png", Spec(kind: "image", extensions: [".png"], aliases: [])),
        ("image/webp", Spec(kind: "image", extensions: [".webp"], aliases: [])),
        ("image/gif", Spec(kind: "image", extensions: [".gif"], aliases: [])),
        ("video/mp4", Spec(kind: "video", extensions: [".mp4"], aliases: [])),
        ("video/webm", Spec(kind: "video", extensions: [".webm"], aliases: [])),
        ("audio/mpeg", Spec(kind: "audio", extensions: [".mp3"], aliases: ["audio/mp3"])),
        ("audio/mp4", Spec(kind: "audio", extensions: [".m4a"],
                           aliases: ["audio/x-m4a", "audio/m4a", "audio/mp4a-latm", "audio/aac"])),
        ("audio/wav", Spec(kind: "audio", extensions: [".wav"], aliases: ["audio/x-wav", "audio/wave", "audio/vnd.wave"])),
        ("audio/flac", Spec(kind: "audio", extensions: [".flac"], aliases: ["audio/x-flac"])),
        ("audio/ogg", Spec(kind: "audio", extensions: [".ogg", ".opus"],
                           aliases: ["audio/opus", "audio/x-opus+ogg", "application/ogg"])),
    ]

    public static let supportedText =
        "a picture (JPEG, PNG, WebP, GIF), video (MP4, WebM) or audio (MP3, M4A, WAV, FLAC, OGG) file"

    /// The canonical type for a file whose extension matches it, or nil. Aliases resolve to their
    /// canonical type; a blank or generic type falls back to the extension.
    public static func canonical(type: String?, name: String) -> String? {
        let mime = (type ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        let lowered = name.lowercased()
        return all.first { canonical, spec in
            spec.extensions.contains { lowered.hasSuffix($0) }
                && (mime.isEmpty || mime == "application/octet-stream" || mime == canonical || spec.aliases.contains(mime))
        }?.type
    }

    /// "image", "video" or "audio" for a canonical type.
    public static func kind(_ type: String) -> String? { all.first { $0.type == type }?.spec.kind }
}
