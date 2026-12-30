import Foundation
import Observation
import UIKit

/// Testfeature KI-Technikanalyse: Clips, Zeitabgleich, passende Abfahrt, Auswertung mit Gemini. Ins Netz geht nur, was der Nutzer hier antippt.
@Observable
final class CoachService: ClipStore {
    enum State: Equatable { case running(String), failed(String) }

    /// Neueste zuerst.
    private(set) var entries: [CoachEntry] = []
    /// Letzter Vergleich dieser Uhr mit dem Zeitserver.
    private(set) var clock: ClockOffset?
    private(set) var hasKey: Bool
    private(set) var states: [String: State] = [:]

    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let repository: DayRepository
    @ObservationIgnored private let fusion: FusionService
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// Offene Punkte des laufenden Skitags sichern, bevor gesucht wird.
    @ObservationIgnored var flush: () -> Void = {}
    @ObservationIgnored var resortFor: (String?) -> Resort? = { _ in nil }
    /// Clips an Freunde und von ihnen.
    let exchange: ClipExchange
    @ObservationIgnored private weak var live: CrewLiveService?
    @ObservationIgnored private var background = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored var myName: () -> String? = { nil }

    init(directory: URL?, defaults: UserDefaults, repository: DayRepository, fusion: FusionService) {
        let folder = directory ?? FileManager.default.temporaryDirectory.appending(path: "coach-\(UUID().uuidString)")
        self.directory = folder
        exchange = ClipExchange(post: ClipPost(transport: HTTPClipTransport()), folder: folder.appending(path: "post"))
        self.defaults = defaults
        self.repository = repository
        self.fusion = fusion
        clock = defaults.data(forKey: "coach.clock").flatMap { try? JSONDecoder().decode(ClockOffset.self, from: $0) }
        hasKey = directory != nil && CoachKeychain.read() != nil
        load()
    }

    /// Zuletzt gewählte Angaben, Vorschlag für den nächsten Clip.
    private(set) var lastContext: CoachContext {
        get { defaults.data(forKey: "coach.context").flatMap { try? JSONDecoder().decode(CoachContext.self, from: $0) } ?? CoachContext() }
        set {
            var kept = newValue
            kept.note = ""
            kept.piste = nil
            kept.snow = nil
            defaults.set(try? JSONEncoder().encode(kept), forKey: "coach.context")
        }
    }

    func setKey(_ key: String?) {
        CoachKeychain.write(key)
        hasKey = CoachKeychain.read() != nil
    }

    // MARK: Uhr

    /// Vergleicht die Uhr, falls das länger als `olderThan` Sekunden her ist. Ohne Netz bleibt der alte Wert.
    func syncClock(olderThan: Double = 300) async {
        if let clock, abs(Date.now.timeIntervalSince1970 - clock.measuredAt) < olderThan { return }
        guard let measured = await ClockProbe.measure() else { return }
        clock = measured
        defaults.set(try? JSONEncoder().encode(measured), forKey: "coach.clock")
    }

    /// Älter als ein Tag sagt der Vergleich nichts mehr über die Uhr.
    private func freshClock(at time: Double) -> ClockOffset? { clock.flatMap { abs(time - $0.measuredAt) < 86_400 ? $0 : nil } }

    // MARK: Clips

    func entry(_ id: String) -> CoachEntry? { entries.first { $0.id == id } }
    func video(_ id: String) -> URL { folder(id).appending(path: "video.mp4") }
    private func folder(_ id: String) -> URL { directory.appending(path: id) }

    private func load() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        entries = names.compactMap { name -> CoachEntry? in
            guard FileManager.default.fileExists(atPath: video(name).path), let data = try? Data(contentsOf: folder(name).appending(path: "clip.json")) else { return nil }
            return try? JSONDecoder().decode(CoachEntry.self, from: data)
        }
        .sorted { $0.header.start > $1.header.start }
    }

    private func save(_ entry: CoachEntry) throws {
        try FileManager.default.createDirectory(at: folder(entry.id), withIntermediateDirectories: true)
        try JSONEncoder().encode(entry).write(to: folder(entry.id).appending(path: "clip.json"), options: .atomic)
        entries = (entries.filter { $0.id != entry.id } + [entry]).sorted { $0.header.start > $1.header.start }
    }

    private func change(_ id: String, _ body: (inout CoachEntry) -> Void) {
        guard var entry = entry(id) else { return }
        body(&entry)
        try? save(entry)
    }

    func setShift(_ shift: Double, for id: String) { change(id) { $0.shift = shift } }

    func setUsesTracking(_ on: Bool, for id: String) { change(id) { $0.usesTracking = on } }

    /// „Stimmt das?“, noch einmal dasselbe nimmt es zurück.
    func vote(_ title: String, _ yes: Bool, for id: String) { change(id) { $0.feedback[title] = $0.feedback[title] == yes ? nil : yes } }

    /// Selbst gefilmt. `startHere` auf der Uhr dieses iPhones.
    func addRecording(_ file: URL, startHere: Double, duration: Double, place: GeoPoint?, friendID: String? = nil) throws -> CoachEntry {
        let offset = freshClock(at: startHere)
        let header = ClipHeader(id: UUID().uuidString.lowercased(), start: startHere + (offset?.offset ?? 0), duration: duration, uncertainty: offset?.uncertainty,
                                lat: place?.latitude, lon: place?.longitude, filmer: myName())
        let entry = try add(CoachEntry(header: header, delivery: friendID.flatMap(delivery)), moving: file)
        if entry.delivery != nil { exchangeClips(force: true) }
        return entry
    }

    // MARK: Clips an Freunde und von ihnen

    func connect(_ live: CrewLiveService) {
        self.live = live
        exchange.store = self
        exchange.memberships = { [weak live] in live?.connections.filter { !$0.others.isEmpty }.map(\.membership) ?? [] }
        exchange.shrink = { from, to in
            do { try await CoachVideo.shrink(from, to: to) } catch {
                // Im Hintergrund hält iOS den Export an: später noch einmal
                if UIApplication.shared.applicationState != .active { throw CancellationError() }
                throw error
            }
        }
        exchange.onReceived = { [weak self] entry, from in
            // Gleich die Uhr vergleichen: Das Netz ist gerade da, und beim Fahren hat das niemand getan.
            await self?.syncClock()
            ClipNotifier.notify(entry.id, name: self?.friendName(from) ?? entry.header.filmer)
        }
    }

    private func friendName(_ id: String) -> String? { live?.name(of: id) }

    private func delivery(to friendID: String) -> ClipDelivery? {
        guard let crewID = live?.membership(of: friendID)?.crewID, let name = friendName(friendID) else { return nil }
        return ClipDelivery(crewID: crewID, to: friendID, name: name)
    }

    /// Wartende Clips schicken und Angekommenes holen. `force`: jemand schaut gerade zu.
    func exchangeClips(force: Bool = false) {
        guard let live, live.hasFriends || exchange.hasOutgoing else { return }
        Task {
            // DEVICE-VERIFY: Nach dem Sperren bleibt etwa eine halbe Minute; der Rest geht beim nächsten Öffnen oder mit laufendem Skitag weiter.
            let first = !exchange.isRunning
            if first { background = UIApplication.shared.beginBackgroundTask(withName: "coach-clips") { self.endBackground() } }
            await exchange.run(force: force)
            if first { endBackground() }
            guard let wait = exchange.retryIn else { return }
            retry?.cancel()
            retry = Task {
                try? await Task.sleep(for: .seconds(wait))
                if !Task.isCancelled { exchangeClips() }
            }
        }
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    /// Nachträglich oder an jemand anderen schicken.
    func send(_ id: String, to friendID: String) {
        guard let d = delivery(to: friendID) else { return }
        setDelivery(d, for: id)
        exchangeClips(force: true)
    }

    func setDelivery(_ delivery: ClipDelivery?, for id: String) { change(id) { $0.delivery = delivery } }

    func accept(_ header: ClipHeader, video: URL) throws -> CoachEntry { try add(CoachEntry(header: header, received: true), moving: video) }


    /// Normales Video aus der Mediathek. Ohne verlässliche Startzeit gibt es dazu keine Messwerte.
    func addVideo(_ source: URL) async throws -> CoachEntry {
        let id = UUID().uuidString.lowercased()
        let file = FileManager.default.temporaryDirectory.appending(path: "import-\(id).mp4")
        defer { try? FileManager.default.removeItem(at: file) }
        let length = try await CoachVideo.importVideo(source, to: file, maxSeconds: CoachCamera.maxSeconds)
        var entry = CoachEntry(header: ClipHeader(id: id, start: Date.now.timeIntervalSince1970, duration: length))
        entry.plainVideo = true
        entry.recordedAt = VideoTime.start(of: source)
        return try add(entry, moving: file)
    }

    private func add(_ entry: CoachEntry, moving file: URL) throws -> CoachEntry {
        try FileManager.default.createDirectory(at: folder(entry.id), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: video(entry.id))
        try FileManager.default.moveItem(at: file, to: video(entry.id))
        try save(entry)
        return entry
    }

    /// Clip von jemand anderem. Ein zweites Mal geöffnet, bleibt die Auswertung erhalten.
    func open(_ url: URL) async throws -> CoachEntry {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let temporary = FileManager.default.temporaryDirectory.appending(path: "open-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let header = try await Task.detached { try ClipFile.read(url, video: temporary) }.value
        if let known = entry(header.id) { return known }
        return try add(CoachEntry(header: header, received: true), moving: temporary)
    }

    /// Datei zum Verschicken.
    func shareFile(_ entry: CoachEntry) async -> URL? {
        let dir = FileManager.default.temporaryDirectory.appending(path: "clips")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let target = dir.appending(path: "Clip_\(format.string(from: Date(timeIntervalSince1970: entry.header.start))).\(ClipFile.fileExtension)")
        let header = entry.header, source = video(entry.id)
        return await Task.detached { (try? ClipFile.write(header, video: source, to: target)) != nil ? target : nil }.value
    }

    func delete(_ id: String) {
        cancel(id)
        states[id] = nil
        guard entry(id) != nil else { return }
        try? FileManager.default.removeItem(at: folder(id))
        entries.removeAll { $0.id == id }
    }

    // MARK: Passende Abfahrt

    struct Ride {
        var title: String
        var piste: String?
        var fused: FusedRun?
        var report: TurnReport?
        var track: [TrackPoint]

        func data(clipStart: Double, header: ClipHeader) -> RideData {
            if let fused, let report { return RideData(run: fused, report: report, clipStart: clipStart, duration: header.duration, camera: header.place) }
            return RideData(track: track, clipStart: clipStart, duration: header.duration, camera: header.place)
        }
    }

    /// Beginn des Videos auf der Uhr dieses iPhones.
    func startHere(_ entry: CoachEntry) -> Double { entry.startHere(clock: freshClock(at: entry.header.start)) }

    /// Sucht die Abfahrt zum Clip; nil = keine aufgezeichnet.
    func ride(for entry: CoachEntry) async -> Ride? {
        guard entry.wantsRide else { return nil }
        flush()
        let start = startHere(entry), end = start + entry.header.duration
        let days = ((try? repository.allDays()) ?? []).filter { $0.startDate.timeIntervalSince1970 <= end && ($0.endDate ?? .now).timeIntervalSince1970 >= start }
        for day in days {
            let runs = repository.segments(of: day).filter { $0.kind == .run }
            let times = runs.map { (start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970) }
            guard let i = ClipMatching.best(runs: times, clipStart: start, duration: entry.header.duration) else { continue }
            return await load(day, run: runs[i], number: i + 1, start: start, end: end)
        }
        return nil
    }

    private func load(_ day: SkiDayRecord, run: Segment, number: Int, start: Double, end: Double) async -> Ride {
        if !day.isActive, !repository.hasFusedRun(start: run.start, end: run.end, in: day), fusion.hasRawData(for: day) { _ = await fusion.fuse(segment: run, in: day) }
        let fused = repository.fusedRun(for: run, in: day)
        let report = fused.map { TurnSegmentation.analyze($0, tuning: day.mode.trackingTuning.turns, terrain: fusion.terrainFor(day.resortID)) }
        let points = repository.points(of: day)
        let track = points.indices.contains(run.startIndex) ? Array(points[run.startIndex...min(run.endIndex, points.count - 1)]) : []
        let resort = resortFor(day.resortID)
        let middle = Date(timeIntervalSince1970: (start + end) / 2)
        let match = run.matches?.first { m in
            m.key != nil && points.indices.contains(m.startIndex) && points.indices.contains(m.endIndex) && points[m.startIndex].timestamp <= middle && points[m.endIndex].timestamp >= middle
        }
        let name = match?.key.flatMap { resort?.title(forGroup: $0) }
        var facts: [String] = []
        if let name { facts.append(name) }
        if let piste = match?.key.flatMap({ resort?.piste(forGroup: $0) }) { facts.append(piste.difficulty.title) }
        if let fused, let report {
            let zero = fused.startDate.timeIntervalSince1970
            let slopes = report.turns.filter { zero + $0.end > start && zero + $0.start < end }.compactMap(\.terrainSlope)
            if !slopes.isEmpty { facts.append("Hang etwa \(Int((slopes.reduce(0, +) / Double(slopes.count)).rounded()))°") }
        }
        return Ride(title: "Abfahrt \(number)" + (name.map { " · \($0)" } ?? ""), piste: facts.isEmpty ? nil : facts.joined(separator: ", "), fused: fused, report: report, track: track)
    }

    // MARK: Auswertung

    func analyze(_ id: String, context: CoachContext, ride: Ride?) {
        guard let key = CoachKeychain.read(), let entry = entry(id), tasks[id] == nil else { return }
        lastContext = context
        states[id] = .running(ride == nil ? String(localized: "Video wird vorbereitet …") : String(localized: "Messwerte werden ins Video gerechnet …"))
        tasks[id] = Task {
            let prepared = FileManager.default.temporaryDirectory.appending(path: "coach-\(id).mp4")
            defer {
                try? FileManager.default.removeItem(at: prepared)
                tasks[id] = nil
            }
            do {
                let duration = entry.header.duration
                var full = context
                full.piste = ride?.piste
                let data = ride?.data(clipStart: startHere(entry), header: entry.header) ?? RideData()
                try await CoachVideo.prepare(video(id), data: data, to: prepared)
                let chart = CoachVideo.chart(data, duration: duration)?.pngData()
                let report = try await HeliumClient(key: key).analyze(video: prepared, chart: chart, data: data, context: full, duration: duration) { step in
                    let text = switch step {
                    case .upload: String(localized: "Video wird zu Google geladen …")
                    case .processing: String(localized: "Google bereitet das Video vor …")
                    case .thinking: String(localized: "Gemini schaut sich deine Fahrt an. Das dauert ein, zwei Minuten …")
                    }
                    self.states[id] = .running(text)
                }
                let done = full
                change(id) {
                    $0.context = done
                    $0.data = data
                    $0.report = report
                    $0.analyzedAt = Date.now.timeIntervalSince1970
                    $0.feedback = [:]
                }
                states[id] = nil
            } catch is CancellationError {
                states[id] = nil
            } catch {
                states[id] = Task.isCancelled ? nil : .failed((error as? HeliumError)?.message ?? String(localized: "Die Auswertung ist fehlgeschlagen. Versuch es noch einmal."))
            }
        }
    }

    func cancel(_ id: String) { tasks[id]?.cancel() }
}
