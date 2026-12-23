import Foundation
import Observation

/// Offene Lifte und Pisten sowie die Lawinenstufe. Lädt nur, wenn eine Ansicht danach fragt oder eine
/// Navigation geplant wird, höchstens alle 15 Minuten, und schickt nichts außer der Abfrage selbst.
/// Ohne Netz bleibt der letzte Stand mit seiner Uhrzeit stehen.
@Observable
final class ResortStatusService {
    private(set) var status: ResortStatus?
    private(set) var avalanche: AvalancheBulletin?
    private(set) var loading = false
    /// Letzter Versuch ohne Erfolg (kein Netz oder die Seite sieht anders aus).
    private(set) var failed = false

    /// Übliche Betriebszeiten aus dem Paket.
    let hours: LiftHours?

    static let refreshInterval: TimeInterval = 15 * 60
    /// Nach einem Fehler nicht dauernd neu versuchen.
    static let retryInterval: TimeInterval = 60
    static let timeZone = SunService.timeZone

    @ObservationIgnored private let cache: URL?
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private let isSample: Bool
    @ObservationIgnored private var lastAttempt = Date.distantPast
    @ObservationIgnored private var running: Task<Void, Never>?

    private struct Stored: Codable {
        var status: ResortStatus?
        var avalanche: AvalancheBulletin?
    }

    init(hours: LiftHours?, cache: URL? = ResortStatusService.defaultCache, session: URLSession = .shared,
         sample: Bool = ProcessInfo.processInfo.arguments.contains("-statusSample")) {
        self.hours = hours
        self.session = session
        isSample = sample
        self.cache = sample ? nil : cache
        if sample {
            (status, avalanche) = Self.sample(hours)
        } else if let cache, let data = try? Data(contentsOf: cache), let s = try? JSONDecoder().decode(Stored.self, from: data) {
            status = s.status
            avalanche = s.avalanche
        }
    }

    static var defaultCache: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appending(path: "resort-status.json")
    }

    /// Stand, der für die Navigation zählt; nil, wenn er zu alt ist.
    var fresh: ResortStatus? { status.flatMap { $0.isFresh(at: .now) ? $0 : nil } }
    /// Gültige Lawinenstufe.
    var currentAvalanche: AvalancheBulletin? { avalanche.flatMap { $0.isValid(at: .now) ? $0 : nil } }

    func refresh(force: Bool = false) async {
        if let running { await running.value; return }
        guard cache != nil, !isSample else { return }
        let age = Date.now.timeIntervalSince(status?.fetched ?? .distantPast)
        let wait = failed ? Self.retryInterval : Self.refreshInterval
        guard force || (age >= Self.refreshInterval && Date.now.timeIntervalSince(lastAttempt) >= wait) else { return }
        lastAttempt = .now
        loading = true
        let task = Task { await load() }
        running = task
        await task.value
        running = nil
        loading = false
    }

    private func load() async {
        async let page = fetch(ResortStatus.page)
        async let bulletin = fetch(AvalancheBulletin.feed)
        let (html, caaml) = await (page, bulletin)
        let zone = Self.timeZone
        if let html {
            let parsed = await Task.detached(priority: .utility) {
                ResortStatusParser.parse(String(decoding: html, as: UTF8.self), fetched: .now, timeZone: zone)
            }.value
            if let parsed { status = parsed }
            failed = parsed == nil
        } else {
            failed = true
        }
        if let caaml, let b = try? AvalancheBulletin.parse(caaml, fetched: .now) { avalanche = b }
        if let cache, let data = try? JSONEncoder().encode(Stored(status: status, avalanche: avalanche)) {
            try? data.write(to: cache, options: .atomic)
        }
    }

    private func fetch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 20
        guard let (data, response) = try? await session.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    /// UI-Test und Vorschau: fast alles offen, wie an einem normalen Tag.
    private static func sample(_ hours: LiftHours?) -> (ResortStatus, AvalancheBulletin) {
        var lifts: [String: ResortStatus.LiftState] = [:]
        for (key, h) in hours?.lifts ?? [:] where h.count == 2 {
            lifts[key] = .init(isOpen: !["lift:E5", "lift:N5"].contains(key), hours: .init(opens: h[0], closes: h[1]))
        }
        var pistes: [String: ResortStatus.State] = [:]
        for n in 1...40 { pistes["piste:\(n)"] = [9, 39].contains(n) ? .closed : .open }
        pistes["piste:40a"] = .partly
        return (ResortStatus(fetched: .now, updated: .now.addingTimeInterval(-600), lifts: lifts, pistes: pistes),
                AvalancheBulletin(region: "Silvretta Ost", ratings: [.init(level: .low, above: nil, below: "2000"), .init(level: .moderate, above: "2000", below: nil)],
                                  validFrom: .now.addingTimeInterval(-3600), validUntil: .now.addingTimeInterval(8 * 3600), fetched: .now))
    }
}
