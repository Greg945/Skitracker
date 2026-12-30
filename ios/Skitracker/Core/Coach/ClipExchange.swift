import Foundation
import Observation

/// Wo die Clips liegen (`CoachService`, im Test ein einfacher Ordner).
protocol ClipStore: AnyObject {
    var entries: [CoachEntry] { get }
    func video(_ id: String) -> URL
    func setDelivery(_ delivery: ClipDelivery?, for id: String)
    /// Von einem Freund angekommen: verschiebt das Video in den Speicher.
    func accept(_ header: ClipHeader, video: URL) throws -> CoachEntry
}

/// Schickt gefilmte Clips von selbst an die gewählten Freunde und holt ab, was andere geschickt haben.
@Observable
final class ClipExchange {
    /// Anteil je Clip, der gerade hochgeladen wird.
    private(set) var sending: [String: Double] = [:]
    /// Anteil des Clips, der gerade ankommt.
    private(set) var receiving: Double?
    /// Warum wartende Clips gerade nicht weggehen.
    private(set) var waitingFor: ClipPost.Failure?

    @ObservationIgnored weak var store: (any ClipStore)?
    /// Verbindungen zu allen Freunden.
    @ObservationIgnored var memberships: () -> [CrewMembership] = { [] }
    /// Verkleinert ein Video fürs Verschicken (Quelle, Ziel).
    @ObservationIgnored var shrink: (URL, URL) async throws -> Void = { _, _ in throw CancellationError() }
    /// Neuer Clip und das Mitglied, das ihn geschickt hat.
    @ObservationIgnored var onReceived: (CoachEntry, String) async -> Void = { _, _ in }

    @ObservationIgnored private let post: ClipPost
    /// Halb Angekommenes.
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let now: () -> Double
    @ObservationIgnored private var running = false
    var isRunning: Bool { running }
    @ObservationIgnored private var again = false
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var retryAt = -Double.infinity
    @ObservationIgnored private var lastInbox = -Double.infinity
    /// Ein Clip ist nur zum Teil angekommen.
    @ObservationIgnored private var interrupted = false

    init(post: ClipPost, folder: URL, now: @escaping () -> Double = { Date.now.timeIntervalSince1970 }) {
        self.post = post
        self.folder = folder
        self.now = now
    }

    private struct Withdrawn: Error {}

    var hasOutgoing: Bool { store?.entries.contains { $0.delivery?.isWaiting == true } ?? false }
    /// So lange warten, bis ein neuer Versuch lohnt, s; nil = nichts offen oder schon dabei.
    var retryIn: Double? { !running && (hasOutgoing || interrupted) ? max(1, retryAt - now()) : nil }

    private func delivery(_ id: String) -> ClipDelivery? { store?.entries.first { $0.id == id }?.delivery }

    /// Ein Durchgang, nie zwei gleichzeitig. `force`: jemand schaut gerade hin, also nicht auf die Wartezeit nach einem Fehler achten.
    func run(force: Bool = false) async {
        guard !running else { again = true; return }
        running = true
        defer {
            running = false
            sending = [:]
            receiving = nil
        }
        var forced = force
        repeat {
            again = false
            let all = memberships()
            guard !all.isEmpty else { return giveUpWithoutFriends() }
            guard forced || now() >= retryAt else { return }
            do {
                try await sendAll(all)
                if forced || now() - lastInbox >= 20 { try await receiveAll(all) }
                failures = 0
                retryAt = -.infinity
                waitingFor = nil
            } catch {
                // Eine beendete Freundschaft merkt der normale Abgleich
                retryAt = now() + min(600, 30 * Double(1 << min(failures, 5)))
                failures += 1
                waitingFor = error as? ClipPost.Failure ?? .server
                return
            }
            forced = false
        } while again
    }

    private func giveUpWithoutFriends() {
        for e in store?.entries ?? [] { if let d = e.delivery, d.isWaiting { fail(e.id, Self.notFriends(d)) } }
        failures = 0
        interrupted = false
    }

    private static func notFriends(_ d: ClipDelivery) -> String { String(localized: "Du bist mit \(d.name) nicht mehr befreundet.") }

    private func fail(_ id: String, _ text: String) {
        guard var d = delivery(id) else { return }
        try? FileManager.default.removeItem(at: outgoing(id))
        d.problem = text
        store?.setDelivery(d, for: id)
    }

    /// Verkleinerte Fassung, solange der Clip unterwegs ist. Liegt beim Clip und verschwindet mit ihm.
    private func outgoing(_ id: String) -> URL {
        (store?.video(id) ?? folder).deletingLastPathComponent().appending(path: "outgoing.mp4")
    }

    private func sendAll(_ all: [CrewMembership]) async throws {
        let waiting = (store?.entries ?? []).filter { $0.delivery?.isWaiting == true }.sorted { $0.header.start < $1.header.start }
        for entry in waiting {
            let id = entry.id
            guard var d = delivery(id), d.isWaiting else { continue }
            guard let m = all.first(where: { $0.crewID == d.crewID }) else { fail(id, Self.notFriends(d)); continue }
            let wanted = d
            sending = [id: 0]
            defer { sending = [:] }
            do {
                try await prepare(id)
                try await post.send(m, header: entry.header, to: d.to, video: outgoing(id)) { part in
                    guard self.delivery(id) == wanted else { throw Withdrawn() }   // gelöscht oder jemand anderen gewählt
                    self.sending = [id: part]
                }
                try? FileManager.default.removeItem(at: outgoing(id))
                if delivery(id) == wanted {
                    d.sent = true
                    store?.setDelivery(d, for: id)
                }
            } catch is Withdrawn {
                if let clip = ClipPost.clipID(id) { try await post.discard(m, clip) }
            } catch ClipPost.Failure.noRecipient, ClipPost.Failure.notMember {
                fail(id, Self.notFriends(d))
            } catch ClipPost.Failure.tooBig {
                fail(id, String(localized: "Der Clip ist zu groß."))
            } catch ClipPost.Failure.broken {
                fail(id, String(localized: "Der Clip lässt sich nicht lesen."))
            }
        }
    }

    /// Verkleinert einmal. Die Fassung bleibt bis zum Ende liegen: Nach einer Unterbrechung müssen die Stücke zusammenpassen.
    private func prepare(_ id: String) async throws {
        guard let video = store?.video(id) else { throw ClipPost.Failure.broken }
        let target = outgoing(id), files = FileManager.default
        if files.fileExists(atPath: target.path) { return }
        let temporary = folder.appending(path: "shrink-\(id).mp4")
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? files.removeItem(at: temporary)
        defer { try? files.removeItem(at: temporary) }
        do {
            try await shrink(video, temporary)
        } catch is CancellationError {
            throw ClipPost.Failure.interrupted
        } catch {
            try? files.removeItem(at: temporary)
            do { try files.copyItem(at: video, to: temporary) } catch { throw ClipPost.Failure.broken }   // dann eben in voller Größe
        }
        guard delivery(id) != nil else { throw Withdrawn() }
        do { try files.moveItem(at: temporary, to: target) } catch { throw ClipPost.Failure.broken }
    }

    private func receiveAll(_ all: [CrewMembership]) async throws {
        var clips: [(m: CrewMembership, clip: ClipPost.Incoming)] = []
        for m in all {
            // Ist ein Freund weg, kommen die Clips der anderen trotzdem
            do { clips += try await post.inbox(m).map { (m, $0) } } catch ClipPost.Failure.notMember {}
        }
        lastInbox = now()
        interrupted = false
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        let wanted = Set(clips.map { "inbox-\($0.clip.id)" })
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("inbox-") && !wanted.contains(name) {
            try? files.removeItem(at: folder.appending(path: name))
        }
        for (m, clip) in clips {
            if let store, !store.entries.contains(where: { $0.id == clip.header.id }) {
                let file = folder.appending(path: "inbox-\(clip.id)")
                receiving = 0
                defer { receiving = nil }
                do {
                    try await post.fetch(m, clip, to: file) { self.receiving = $0 }
                    await onReceived(try store.accept(clip.header, video: file), clip.from)
                } catch ClipPost.Failure.gone {
                    try? files.removeItem(at: file)
                    continue
                } catch ClipPost.Failure.broken {
                    try? files.removeItem(at: file)   // wegräumen, sonst käme er immer wieder
                } catch {
                    interrupted = true
                    throw error
                }
            }
            try await post.discard(m, clip.id)
        }
    }
}
