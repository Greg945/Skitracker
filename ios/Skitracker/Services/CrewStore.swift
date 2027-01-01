import Foundation
import Observation

/// Du für deine Freunde: Name, Farbe, eigene Werte für dein Profil und der Beispielfreund „Alex“, der live in Ischgl
/// mitfährt. Freunde kommen aus dem `CrewLiveService`. Gespeichert als JSON in Application Support.
@Observable
final class CrewStore {
    /// So heißt du bei deinen Freunden.
    var myName: String { didSet { save(); onProfileChanged?() } }
    /// Noch der Standardname: Auf der Karte der Freunde hießen sonst alle „Ich“.
    var needsName: Bool { [String(localized: "Ich"), ""].contains(myName.trimmingCharacters(in: .whitespaces)) }
    /// Farbe deines Avatars.
    var myColor: String { didSet { save(); onProfileChanged?() } }
    /// Von Hand gewählt, ob der Beispielfreund mitfährt; nil = nur, solange es noch keine echten Freunde gibt.
    private var demoChoice: Bool? { didSet { save() } }
    /// Ob es echte Freunde gibt.
    @ObservationIgnored var hasFriends: () -> Bool = { false }
    /// Beispielfreund anzeigen.
    var showDemoFriend: Bool {
        get { demoChoice ?? !hasFriends() }
        set { demoChoice = newValue }
    }
    /// Deine Werte aus gespeicherten Skitagen (`refreshCrewStats`), gemerkt für Abgleiche gleich nach dem Start.
    var stats: CrewStats? { didSet { save(); onProfileChanged?() } }
    /// Ob deine Freunde deine Werte sehen.
    var sharesStats: Bool { didSet { save(); onProfileChanged?(); if sharesStats != oldValue { onStatsSharingChanged?() } } }
    /// Ob deine Freunde dein Profilbild sehen.
    var sharesPhoto: Bool { didSet { save(); onProfileChanged?() } }
    /// Live-Position des Beispielfreunds (alle paar Sekunden neu).
    private(set) var demoPosition: DemoFriend.Position?

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var demo: DemoFriend?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var users = 0 { didSet { if (users > 0) != (oldValue > 0) { onShownChanged?() } } }
    /// Ob gerade eine Ansicht Freunde zeigt (Karte, Pistenplan, Profil).
    var isShown: Bool { users > 0 }
    @ObservationIgnored var onShownChanged: (() -> Void)?
    /// Name, Farbe, eigene Werte oder Teilen des Bilds geändert.
    @ObservationIgnored var onProfileChanged: (() -> Void)?
    /// „Meine Werte“ ein- oder ausgeschaltet: Die Bestzeiten gehen mit den Bewertungen an die Freunde.
    @ObservationIgnored var onStatsSharingChanged: (() -> Void)?

    static let palette = ["#3F6F9E", "#1C5247", "#D42A34", "#14284F", "#A51A28", "#4B3A6B"]

    private struct Stored: Codable {
        var myName: String
        var myColor: String
        /// Bis Version 3.5 immer mitgespeichert, sagt also nichts über den Wunsch; nur noch für ältere Versionen geschrieben.
        var showDemoFriend: Bool
        var demoChoice: Bool?
        var stats: CrewStats?
        var sharesStats: Bool?
        var sharesPhoto: Bool?
    }

    init(directory: URL?) {
        file = directory?.appendingPathComponent("crew.json")
        var stored: Stored?
        if let file, let data = try? Data(contentsOf: file) {
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            stored = try? d.decode(Stored.self, from: data)
        }
        myName = stored?.myName ?? String(localized: "Ich")
        myColor = stored?.myColor ?? Self.palette[0]
        demoChoice = stored?.demoChoice
        stats = stored?.stats
        sharesStats = stored?.sharesStats ?? true
        sharesPhoto = stored?.sharesPhoto ?? true
    }

    private func save() {
        guard let file else { return }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let stored = Stored(myName: myName, myColor: myColor, showDemoFriend: demoChoice ?? true, demoChoice: demoChoice,
                            stats: stats, sharesStats: sharesStats, sharesPhoto: sharesPhoto)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? e.encode(stored).write(to: file, options: .atomic)
    }

    // MARK: Beispielfreund

    /// Beispielfreund für ein Skigebiet aufbauen (Routenplanung im Hintergrund).
    func prepareDemo(network: SkiNetwork, resort: Resort) async {
        guard demo == nil else { return }
        let built = await Task.detached(priority: .utility) { DemoFriend(network: network, resort: resort) }.value
        demo = built
        demoPosition = built.position(at: .now)
    }

    /// Position des Beispielfreunds regelmäßig neu berechnen, solange eine Karte ihn zeigt.
    func startLive() {
        users += 1
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                if let self, let demo = self.demo { self.demoPosition = demo.position(at: .now) }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func stopLive() {
        users = max(0, users - 1)
        if users == 0 { ticker?.cancel(); ticker = nil }
    }
}
