import AppIntents

/// Stern-Knopf am Sperrbildschirm. iOS führt ihn in der App aus, nicht in der Erweiterung; `onRate` setzt die App.
struct RatePisteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Piste bewerten"
    static let isDiscoverable = false
    @MainActor static var onRate: ((String, Int) -> Void)?

    @Parameter(title: "Piste") var piste: String
    @Parameter(title: "Sterne") var stars: Int

    init() {}
    init(piste: String, stars: Int) {
        self.piste = piste
        self.stars = stars
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        Self.onRate?(piste, stars)
        return .result()
    }
}
