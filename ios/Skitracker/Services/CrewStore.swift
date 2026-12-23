import Foundation
import Observation

/// Der Teil der Crew ohne Server (live: `CrewLiveService`): dein Profil (Name, Farbe), importierte Crew-Karten deiner Freunde und der
/// Beispielfreund „Alex“, der live in Ischgl mitfährt. Gespeichert als JSON in Application Support.
@Observable
final class CrewStore {
    /// Dein Name auf der Crew-Karte.
    var myName: String { didSet { save(); onProfileChanged?() } }
    /// Noch der Standardname: Auf der Karte der Freunde hießen sonst alle „Ich“.
    var needsName: Bool { [String(localized: "Ich"), ""].contains(myName.trimmingCharacters(in: .whitespaces)) }
    /// Farbe deines Avatars.
    var myColor: String { didSet { save(); onProfileChanged?() } }
    /// Von Hand gewählt, ob der Beispielfreund mitfährt; nil = nur, solange es noch keine echte Crew gibt.
    private var demoChoice: Bool? { didSet { save() } }
    /// Ob es echte Freunde gibt (Live-Crew).
    @ObservationIgnored var hasLiveCrew: () -> Bool = { false }
    /// Beispielfreund anzeigen.
    var showDemoFriend: Bool {
        get { demoChoice ?? (friends.isEmpty && !hasLiveCrew()) }
        set { demoChoice = newValue }
    }
    private(set) var friends: [CrewCard] = []
    /// Live-Position des Beispielfreunds (alle paar Sekunden neu).
    private(set) var demoPosition: DemoFriend.Position?

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var demo: DemoFriend?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var users = 0 { didSet { if (users > 0) != (oldValue > 0) { onShownChanged?() } } }
    /// Ob gerade eine Ansicht Freunde zeigt (Karte, Pistenplan, Crew).
    var isShown: Bool { users > 0 }
    @ObservationIgnored var onShownChanged: (() -> Void)?
    /// Name oder Farbe geändert.
    @ObservationIgnored var onProfileChanged: (() -> Void)?

    static let palette = ["#3A5BF0", "#0E9F73", "#D9363E", "#14182E", "#E0459B", "#7A5CFF"]

    private struct Stored: Codable {
        var myName: String
        var myColor: String
        /// Bis Version 3.5 immer mitgespeichert, sagt also nichts über den Wunsch; nur noch für ältere Versionen geschrieben.
        var showDemoFriend: Bool
        var demoChoice: Bool?
        var friends: [CrewCard]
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
        friends = stored?.friends ?? []
    }

    private func save() {
        guard let file else { return }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let stored = Stored(myName: myName, myColor: myColor, showDemoFriend: demoChoice ?? true, demoChoice: demoChoice, friends: friends)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? e.encode(stored).write(to: file, options: .atomic)
    }

    // MARK: Freunde

    /// Karte importieren. Gibt den alten Stand zurück, falls der Freund schon da war (für „hat dich überholt“).
    @discardableResult
    func importCard(_ data: Data) throws -> CrewCard {
        var card = try CrewCard.decode(data)
        card.isDemo = false
        if let i = friends.firstIndex(where: { $0.id == card.id }) {
            friends[i] = card
        } else {
            friends.append(card)
        }
        save()
        return card
    }

    func remove(_ card: CrewCard) {
        friends.removeAll { $0.id == card.id }
        save()
    }

    /// Beispielfreund für ein Skigebiet aufbauen (Routenplanung im Hintergrund).
    func prepareDemo(network: SkiNetwork, resort: Resort) async {
        guard demo == nil else { return }
        let built = await Task.detached(priority: .utility) { DemoFriend(network: network, resort: resort) }.value
        demo = built
        demoPosition = built.position(at: .now)
    }

    var demoLoopPistes: [String] { demo?.pisteKeys ?? [] }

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
