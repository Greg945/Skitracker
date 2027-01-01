import Foundation

/// Webcam im Skigebiet (`<id>.webcams.json`, Format siehe `docs/formats.md`): nur ein Link, die App lädt selbst kein Bild.
nonisolated struct ResortWebcam: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case panorama, live, webcam }

    var name: String
    var elevation: Double?
    var kind: Kind
    var url: URL
    var id: URL { url }

    nonisolated struct File: Codable, Sendable {
        var asOf: String
        var source: String
        var webcams: [ResortWebcam]
    }
}
