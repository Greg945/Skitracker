import Foundation
import SwiftData

/// Ein geladener Skitag: Punkte mit geprüfter Höhe, Zeiträume mit Höhe aus dem GPS und die Abschnitte dazu.
nonisolated struct DayTrack: Sendable {
    var points: [TrackPoint]
    var spans: [VerticalReanalysis.Span]
    var segments: [Segment]
}

/// Einziger Zugang zu gespeicherten Skitagen. Views schreiben nie direkt in SwiftData.
final class DayRepository {
    /// Der Container muss stark gehalten werden: Ein Kontext hält ihn nicht am Leben, und ohne
    /// Container stürzt SwiftData beim nächsten Speichern ab (EXC_BAD_INSTRUCTION).
    let container: ModelContainer
    let context: ModelContext
    /// Auswertung (Abschnitte + Pisten/Lifte). Die App setzt sie mit Skigebietsdaten.
    var analyzer = DayAnalyzer() { didSet { lastTrack = nil } }
    /// Schon gelesene Abschnitte. Sie liegen als JSON im Speicher, und viele Ansichten brauchen sie von allen Tagen.
    private var segmentCache: [UUID: (version: Int, segments: [Segment])] = [:]
    /// Der zuletzt geladene Tag: Vom Skitag in eine Abfahrt und zurück geht es ohne neues Laden.
    private var lastTrack: (id: UUID, track: DayTrack)?
    private var loading: [UUID: Task<DayTrack, Never>] = [:]
    /// Zählt bei jedem Speichern von Abschnitten hoch, damit nichts Veraltetes in den Zwischenspeicher kommt.
    private var revision = 0

    /// Ein Tag ist gelöscht: Was außerhalb der Datenbank zu ihm gehört (Fotos), muss auch weg.
    var onDeleted: ((UUID) -> Void)?

    /// Nutzt den Haupt-Kontext, damit `@Query` in den Ansichten Änderungen sofort sieht.
    init(container: ModelContainer) {
        self.container = container
        context = container.mainContext
    }

    // MARK: Lesen

    func allDays() throws -> [SkiDayRecord] {
        try context.fetch(FetchDescriptor<SkiDayRecord>(sortBy: [SortDescriptor(\.startDate, order: .reverse)]))
    }

    func activeDay() throws -> SkiDayRecord? {
        var descriptor = FetchDescriptor<SkiDayRecord>(predicate: #Predicate { $0.isActive })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func day(id: UUID) throws -> SkiDayRecord? {
        var descriptor = FetchDescriptor<SkiDayRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// Alle Punkte eines Tages in zeitlicher Reihenfolge, Höhe nachträglich geprüft (`VerticalReanalysis`).
    /// Ohne das, was von Hand abgeschnitten wurde (`DayEdits`).
    func points(of day: SkiDayRecord) -> [TrackPoint] { vertical(of: day).points }

    /// Wie `points(of:)`, dazu die Zeiträume mit Höhe aus dem GPS.
    func vertical(of day: SkiDayRecord) -> VerticalReanalysis.Result {
        analyzer.vertical(adjustedPoints(of: day))
    }

    /// Gespeicherte Punkte mit den Korrekturen von Hand, Höhe noch nicht geprüft (Eingabe für `DayAnalyzer.analyze`).
    private func adjustedPoints(of day: SkiDayRecord) -> [TrackPoint] { day.edits.adjust(storedPoints(of: day)) }

    /// Punkte so, wie sie gespeichert sind (Backup).
    func storedPoints(of day: SkiDayRecord) -> [TrackPoint] {
        payloads(of: day).flatMap { TrackPointCodec.decode($0) }
    }

    /// Die gespeicherten Blöcke in zeitlicher Reihenfolge, noch nicht gelesen.
    func payloads(of day: SkiDayRecord) -> [Data] { day.chunks.sorted { $0.index < $1.index }.map(\.payload) }

    /// Gespeicherte Abschnitte, falls sie zur aktuellen Erkennung passen.
    func storedSegments(of day: SkiDayRecord) -> [Segment]? {
        guard day.segmentsVersion == DayAnalyzer.version else { return nil }
        if let known = segmentCache[day.id], known.version == day.segmentsVersion { return known.segments }
        guard let data = day.segmentsData, let segments = try? JSONDecoder().decode([Segment].self, from: data) else { return nil }
        segmentCache[day.id] = (day.segmentsVersion, segments)
        return segments
    }

    /// Liest die Abschnitte vieler Tage neben dem Hauptthread ein. Danach antwortet `segments(of:)` für sie sofort.
    func prepareSegments(of days: [SkiDayRecord]) async {
        let version = DayAnalyzer.version, start = revision
        let open = days.compactMap { day -> (UUID, Data)? in
            guard day.segmentsVersion == version, segmentCache[day.id] == nil, let data = day.segmentsData else { return nil }
            return (day.id, data)
        }
        guard !open.isEmpty else { return }
        let read = await Task.detached(priority: .userInitiated) {
            open.compactMap { id, data in (try? JSONDecoder().decode([Segment].self, from: data)).map { (id, $0) } }
        }.value
        guard revision == start else { return }
        for (id, segments) in read { segmentCache[id] = (version, segments) }
    }

    /// Punkte und Abschnitte eines Tages, neben dem Hauptthread gelesen und geprüft: Ein voller Skitag hat über 20 000 Punkte.
    /// Ansichten nehmen immer diesen Weg.
    func track(of day: SkiDayRecord) async -> DayTrack {
        let id = day.id
        if let lastTrack, lastTrack.id == id, !day.isActive { return lastTrack.track }
        if let running = loading[id] { return await running.value }
        let task = Task { await loadTrack(of: day) }
        loading[id] = task
        let track = await task.value
        loading[id] = nil
        return track
    }

    private func loadTrack(of day: SkiDayRecord) async -> DayTrack {
        let id = day.id, start = revision, isActive = day.isActive
        let stored = storedSegments(of: day), blocks = payloads(of: day), edits = day.edits, analyzer = analyzer(for: day)
        let (vertical, result) = await Task.detached(priority: .userInitiated) {
            let points = edits.adjust(blocks.flatMap { TrackPointCodec.decode($0) })
            return (analyzer.vertical(points), stored == nil ? analyzer.analyze(points) : nil)
        }.value
        var segments = stored ?? []
        if let result {
            segments = edits.apply(to: result.segments)
            if revision == start, day.modelContext != nil {
                try? store(result, in: day)
                segments = storedSegments(of: day) ?? segments
            }
        }
        let track = DayTrack(points: vertical.points, spans: vertical.spans, segments: segments)
        if !isActive, revision == start || result != nil { lastTrack = (id, track) }
        return track
    }

    /// Abschnitte eines Tages; berechnet und speichert sie neu, wenn sie fehlen oder veraltet sind.
    func segments(of day: SkiDayRecord) -> [Segment] {
        if let stored = storedSegments(of: day) { return stored }
        let result = analyzer(for: day).analyze(adjustedPoints(of: day))
        try? store(result, in: day)
        return storedSegments(of: day) ?? day.edits.apply(to: result.segments)
    }

    /// Nach einem Update mit neuer Erkennung: veraltete Tage nacheinander neben dem Hauptthread neu auswerten, die neuesten zuerst.
    /// Sonst rechnet die erste Ansicht alle Tage auf einmal und die App steht so lange. Gibt die Anzahl zurück.
    @discardableResult
    func refreshOutdatedDays() async -> Int {
        var count = 0
        for id in ((try? allDays()) ?? []).filter({ !$0.isActive && storedSegments(of: $0) == nil }).map(\.id) {
            // Neu holen: In der Zwischenzeit kann der Tag gelöscht oder schon ausgewertet sein.
            guard let day = try? day(id: id), storedSegments(of: day) == nil else { continue }
            let points = adjustedPoints(of: day), edits = day.editsData, analyzer = analyzer(for: day)
            let result = await Task.detached(priority: .utility) { analyzer.analyze(points) }.value
            guard let day = try? self.day(id: id), day.editsData == edits, storedSegments(of: day) == nil else { continue }
            try? store(result, in: day)
            count += 1
        }
        return count
    }

    /// Auswertung mit den Schwellwerten des Tages (Skitag oder Testmodus Gehen).
    func analyzer(for day: SkiDayRecord) -> DayAnalyzer { analyzer(for: day.mode) }

    func analyzer(for mode: TrackingMode) -> DayAnalyzer {
        var a = analyzer
        a.tuning = mode.segmentTuning
        return a
    }

    func engine(of day: SkiDayRecord) -> TrackingEngine? {
        day.engineState.flatMap { try? JSONDecoder().decode(TrackingEngine.self, from: $0) }
    }

    // MARK: Schreiben

    func startDay(at date: Date, resortID: String? = nil, mode: TrackingMode = .ski) throws -> SkiDayRecord {
        let day = SkiDayRecord(startDate: date, resortID: resortID)
        day.mode = mode
        context.insert(day)
        try context.save()
        return day
    }

    /// Speichert neue Punkte als Block und den aktuellen Engine-Zustand.
    func append(_ points: [TrackPoint], engine: TrackingEngine, to day: SkiDayRecord) throws {
        if !points.isEmpty {
            let chunk = TrackChunkRecord(index: day.chunks.count, startDate: points[0].timestamp,
                                         pointCount: points.count, payload: TrackPointCodec.encode(points))
            context.insert(chunk)
            chunk.day = day
        }
        apply(engine.metrics, to: day)
        day.engineState = try JSONEncoder().encode(engine)
        try context.save()
    }

    /// Die Auswertung für `finish`, neben dem Hauptthread. Vorher muss alles gesichert sein.
    func prepareFinish(_ day: SkiDayRecord) async -> DayAnalyzer.Result {
        let blocks = payloads(of: day), edits = day.edits, analyzer = analyzer(for: day)
        return await Task.detached(priority: .userInitiated) {
            analyzer.analyze(edits.adjust(blocks.flatMap { TrackPointCodec.decode($0) }))
        }.value
    }

    /// `prepared`: von `prepareFinish`; gilt nur, wenn seither keine Punkte dazukamen.
    func finish(_ day: SkiDayRecord, engine: TrackingEngine, remaining: [TrackPoint], prepared: DayAnalyzer.Result? = nil) throws {
        try append(remaining, engine: engine, to: day)
        day.isActive = false
        day.endDate = engine.metrics.lastDate ?? .now
        day.engineState = nil   // nicht mehr nötig, spart Platz
        let result = if remaining.isEmpty, let prepared { prepared } else { analyzer(for: day).analyze(adjustedPoints(of: day)) }
        try store(result, in: day)
    }

    /// Schließt einen liegen gebliebenen Tag ab. Seine Werte stehen seit dem letzten Speichern fest und bleiben, auch wenn der
    /// Engine-Zustand nicht mehr lesbar ist.
    func closeLeftover(_ day: SkiDayRecord, at end: Date) throws {
        day.isActive = false
        day.endDate = end
        day.engineState = nil
        try store(analyzer(for: day).analyze(adjustedPoints(of: day)), in: day)
    }

    // MARK: Korrekturen von Hand

    /// Übernimmt Korrekturen und rechnet den Tag neu. Leere Korrekturen stellen die alten Werte wieder her.
    /// `mode`: Tag außerdem zum Skitag oder zum Test beim Gehen machen (nil = lassen).
    func setEdits(_ new: DayEdits, mode: TrackingMode? = nil, for day: SkiDayRecord) throws {
        let old = day.edits
        var edits = new
        let original = old.original ?? DayEdits.Totals(
            startDate: day.startDate, endDate: day.endDate, distance: day.distance, movingTime: day.movingTime,
            maxSpeed: day.maxSpeed, ascent: day.ascent, descent: day.descent, maxAltitude: day.maxAltitude, minAltitude: day.minAltitude)
        edits.original = original
        let trimmed = edits.adjust(storedPoints(of: day))
        guard trimmed.count >= 2 else { throw EditError.nothingLeft }
        if let mode { day.mode = mode }
        day.editsData = edits.isEmpty ? nil : try JSONEncoder().encode(edits)
        let analyzer = analyzer(for: day)
        var totals = original
        if edits.isTrimmed || edits.usesGPSAltitudeOnly,
           let new = DayEdits.totals(of: analyzer.vertical(trimmed).points, tuning: analyzer.tuning,
                                     end: edits.trimEnd == nil ? original.endDate : nil) {
            if edits.isTrimmed {
                totals = new
            } else {   // nur die Höhe ist neu, Strecke und Tempo bleiben
                totals.ascent = new.ascent; totals.descent = new.descent
                totals.maxAltitude = new.maxAltitude; totals.minAltitude = new.minAltitude
            }
        }
        day.startDate = totals.startDate; day.endDate = totals.endDate
        day.distance = totals.distance; day.movingTime = totals.movingTime; day.maxSpeed = totals.maxSpeed
        day.ascent = totals.ascent; day.descent = totals.descent
        day.maxAltitude = totals.maxAltitude; day.minAltitude = totals.minAltitude
        day.pointCount = trimmed.count
        try store(analyzer.analyze(trimmed), in: day)
    }

    enum EditError: LocalizedError {
        case nothingLeft
        var errorDescription: String? { String(localized: "So bliebe vom Skitag nichts übrig.") }
    }

    /// Speichert Abschnitte und die Zähler für die Liste.
    func store(_ result: DayAnalyzer.Result, in day: SkiDayRecord) throws {
        revision += 1
        segmentCache[day.id] = nil
        loading[day.id] = nil
        if lastTrack?.id == day.id { lastTrack = nil }
        var segments = day.edits.apply(to: result.segments)
        if segments != result.segments, let resort = result.resortID.flatMap({ _ in analyzer.resortFor(points(of: day)) }) {
            segments = DayAnalyzer.rematch(segments, original: result.segments, points: points(of: day), resort: resort)
        }
        if let id = result.resortID { day.resortID = id }
        day.segmentsData = try JSONEncoder().encode(segments)
        day.segmentsVersion = DayAnalyzer.version
        if let e = result.correctedElevation, !day.isActive {
            day.ascent = e.ascent
            day.descent = e.descent
        }
        // Das Höchsttempo gehört zur schnellsten Abfahrt, nicht zum Auto oder Skibus davor und danach. Derselbe Wert wie bei der Abfahrt und
        // in den Rekorden: Der Tacho der Aufnahme misst ungeglättet und liegt um Zehntel daneben.
        if !day.isActive, day.mode == .ski, let fastest = segments.filter({ $0.kind == .run }).map(\.maxSpeed).max() {
            day.maxSpeed = fastest
        }
        if !day.isActive, day.mode == .ski { leaveOutRides(segments, in: day) }
        day.runCount = segments.count { $0.kind == .run }
        day.liftCount = segments.count { $0.kind == .lift }
        try context.save()
    }

    /// Zu den Tageswerten zählt nur Skifahren: Höhenmeter bergab sind immer die Summe der Abfahrten (ohne Gondel ins Tal und ohne Schieben zum
    /// Lift), und Auto oder Skibus gehören auch nicht zu Strecke und Aufstieg. Mehrfach angewendet kommt immer dasselbe heraus.
    private func leaveOutRides(_ segments: [Segment], in day: SkiDayRecord) {
        guard !segments.isEmpty else { return }
        day.descent = segments.filter { $0.kind == .run }.map(\.descent).reduce(0, +)
        if segments.contains(where: { $0.kind == .other && $0.distance > 500 }) {
            let onMountain = segments.filter { $0.kind != .other }
            day.distance = min(day.distance, onMountain.map(\.distance).reduce(0, +))
            day.ascent = min(day.ascent, onMountain.map(\.ascent).reduce(0, +))
        }
    }

    // MARK: Fusion

    /// Alle fusionierten Abfahrten eines Tages (aktuelle Verfahrensversion), nach Zeit.
    func fusedRuns(of day: SkiDayRecord) -> [FusedRun] {
        day.fusedRuns.filter { $0.algorithmVersion == FusedRun.algorithmVersion }
            .sorted { $0.startDate < $1.startDate }
            .compactMap { FusedRunCodec.decode($0.payload) }
    }

    /// Die fusionierte Bahn zu einer Abfahrt (überlappt mindestens zur Hälfte), nil wenn keine.
    func fusedRun(for segment: Segment, in day: SkiDayRecord) -> FusedRun? {
        fusedRecord(for: segment.start, end: segment.end, in: day).flatMap { FusedRunCodec.decode($0.payload) }
    }

    func hasFusedRun(start: Date, end: Date, in day: SkiDayRecord) -> Bool {
        fusedRecord(for: start, end: end, in: day) != nil
    }

    private func fusedRecord(for start: Date, end: Date, in day: SkiDayRecord) -> FusedRunRecord? {
        let length = max(end.timeIntervalSince(start), 1)
        return day.fusedRuns
            .filter { $0.algorithmVersion == FusedRun.algorithmVersion }
            .max { overlap($0, start, end) < overlap($1, start, end) }
            .flatMap { overlap($0, start, end) >= 0.5 * length ? $0 : nil }
    }

    private func overlap(_ r: FusedRunRecord, _ start: Date, _ end: Date) -> Double {
        max(0, min(r.endDate, end).timeIntervalSince(max(r.startDate, start)))
    }

    /// Speichert eine fusionierte Abfahrt; ersetzt eine ältere für dieselbe Abfahrt.
    func store(fused run: FusedRun, from start: Date, to end: Date, in day: SkiDayRecord) throws {
        for old in day.fusedRuns where overlap(old, start, end) >= 0.5 * max(end.timeIntervalSince(start), 1) {
            context.delete(old)
        }
        let record = FusedRunRecord(startDate: start, endDate: end, algorithmVersion: run.algorithmVersion,
                                    payload: FusedRunCodec.encode(run))
        context.insert(record)
        record.day = day
        try context.save()
    }

    func setRawReplay(_ name: String, for day: SkiDayRecord) {
        guard day.rawReplayName == nil else { return }
        day.rawReplayName = name
        try? context.save()
    }

    func delete(_ day: SkiDayRecord) throws {
        segmentCache[day.id] = nil
        if lastTrack?.id == day.id { lastTrack = nil }
        let id = day.id
        context.delete(day)
        try context.save()
        onDeleted?(id)
    }

    private func apply(_ m: TrackingMetrics, to day: SkiDayRecord) {
        day.distance = m.distance
        day.movingTime = m.movingTime
        day.maxSpeed = m.maxSpeed
        day.ascent = m.ascent
        day.descent = m.descent
        day.maxAltitude = m.maxAltitude
        day.minAltitude = m.minAltitude
        day.pointCount = m.pointCount
        if let first = m.startDate { day.startDate = min(day.startDate, first) }
    }
}
