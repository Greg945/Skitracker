import Foundation
import Observation

/// Sucht auf GitHub nach einer neueren Version. Eine App darf sich auf dem iPhone nicht selbst installieren:
/// Der Knopf öffnet SideStore (falls vorhanden) oder lädt das IPA für Sideloadly.
@Observable
final class UpdateService {
    enum State: Equatable {
        case unknown, checking, upToDate, failed
        case available(AppRelease)
    }

    private(set) var state: State = .unknown
    private(set) var lastCheck: Date?

    /// Beim Öffnen der App höchstens einmal pro Stunde nachsehen.
    static let automaticInterval: TimeInterval = 3600
    /// Beim Öffnen der Einstellungen fast immer: Der Knopf soll die neueste Version laden, nicht die von gestern.
    static let settingsInterval: TimeInterval = 60

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let currentBuild: Int
    @ObservationIgnored private let isEnabled: Bool
    @ObservationIgnored private var isChecking = false

    init(defaults: UserDefaults, session: URLSession = .shared, currentBuild: Int = AppVersion.build, isEnabled: Bool = true) {
        self.defaults = defaults
        self.session = session
        self.currentBuild = currentBuild
        self.isEnabled = isEnabled
        lastCheck = defaults.object(forKey: "updateLastCheck") as? Date
        if let data = defaults.data(forKey: "updateRelease"), let r = try? JSONDecoder().decode(AppRelease.self, from: data), r.build > currentBuild {
            state = .available(r)
        }
    }

    var available: AppRelease? { if case .available(let r) = state { r } else { nil } }

    func checkIfDue(after interval: TimeInterval = automaticInterval) async {
        guard isEnabled, abs(Date.now.timeIntervalSince(lastCheck ?? .distantPast)) >= interval else { return }
        await check()
    }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let old = available
        if old == nil { state = .checking }   // eine schon gefundene Version bleibt beim Nachsehen stehen
        var request = URLRequest(url: AppRelease.feed, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let latest = try AppRelease.latest(in: data)
            lastCheck = .now
            defaults.set(lastCheck, forKey: "updateLastCheck")
            if let latest, latest.build > currentBuild {
                state = .available(latest)
                defaults.set(try? JSONEncoder().encode(latest), forKey: "updateRelease")
            } else {
                state = .upToDate
                defaults.removeObject(forKey: "updateRelease")
            }
        } catch {
            state = old.map(State.available) ?? .failed
        }
    }
}
