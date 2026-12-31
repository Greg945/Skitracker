import Foundation

/// Eine veröffentlichte Version auf GitHub (Repo der App, „Releases“). Das Etikett heißt `ios-<build>`,
/// z. B. `ios-31`; die Datei ist das unsignierte IPA.
nonisolated struct AppRelease: Codable, Hashable, Sendable, Identifiable {
    var build: Int
    /// „4.0“
    var number: String
    var notes: [String]
    var published: Date?
    var download: URL
    var page: URL
    /// Größe in Byte.
    var size: Int?
    var id: Int { build }

    static let tagPrefix = "ios-"
    /// 100, weil in der Liste auch die Android-Versionen stehen.
    static let feed = URL(string: "https://api.github.com/repos/Greg945/Skitracker/releases?per_page=100")!

    private struct Raw: Decodable {
        struct Asset: Decodable {
            var name: String
            var size: Int?
            var browser_download_url: URL
        }
        var tag_name: String
        var name: String?
        var body: String?
        var draft: Bool?
        var prerelease: Bool?
        var published_at: String?
        var html_url: URL
        var assets: [Asset]
    }

    /// Neueste iOS-Version aus der Antwort von GitHub; nil, wenn es noch keine gibt.
    static func latest(in data: Data) throws -> AppRelease? {
        try JSONDecoder().decode([Raw].self, from: data).compactMap(AppRelease.init(raw:)).max { $0.build < $1.build }
    }

    private init?(raw: Raw) {
        guard raw.draft != true, raw.prerelease != true, raw.tag_name.hasPrefix(Self.tagPrefix),
              let build = Int(raw.tag_name.dropFirst(Self.tagPrefix.count)),
              // Nur Dateien aus dem eigenen Repo
              let asset = raw.assets.first(where: { $0.name.hasSuffix(".ipa") && $0.browser_download_url.host() == "github.com" }) else { return nil }
        self.build = build
        number = raw.name?.firstMatch(of: /\d+(\.\d+)+/).map { String($0.0) } ?? "Build \(build)"
        notes = (raw.body ?? "").split(separator: "\n").compactMap { line in
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("- ") || t.hasPrefix("* ") else { return nil }
            return String(t.dropFirst(2))
        }
        published = raw.published_at.flatMap { ISO8601DateFormatter().date(from: $0) }
        download = asset.browser_download_url
        page = raw.html_url
        size = asset.size
    }

    /// Öffnet SideStore und installiert von dort, ohne Computer. Nur wenn SideStore auf dem iPhone ist.
    var sideStoreURL: URL? {
        var c = URLComponents()
        c.scheme = "sidestore"; c.host = "install"
        c.queryItems = [URLQueryItem(name: "url", value: download.absoluteString)]
        return c.url
    }
}
