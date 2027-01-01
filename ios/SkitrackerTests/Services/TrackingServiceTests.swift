import Foundation
import SwiftData
import Testing
@testable import Skitracker

@MainActor
struct TrackingServiceTests {
    private func makeService() async throws -> (TrackingService, DayRepository, ReplayLog) {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let service = TrackingService(repository: repo) {
            [ReplaySensorSource(log: log, speed: .infinity)]
        }
        return (service, repo, log)
    }

    @Test func replayDayIsRecordedAndSavedWhenSourceEnds() async throws {
        let (service, repo, log) = try await makeService()
        await service.start()
        #expect(service.isRecording)

        // Warten, bis das sofortige Replay durch ist und der Dienst den Tag abschließt.
        for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        #expect(service.state == .idle)

        let days = try repo.allDays()
        #expect(days.count == 1)
        let day = try #require(days.first)
        #expect(!day.isActive)
        let expected = try #require(log.header.expected)
        #expect(abs(day.distance - expected.distance) / expected.distance < 0.05)
        #expect(day.pointCount == repo.points(of: day).count)
        #expect(day.chunks.count >= 1)
        // Abschnitte wurden beim Beenden erkannt und gespeichert.
        #expect(day.runCount == expected.runs)
        #expect(day.liftCount == expected.lifts)
        #expect(repo.storedSegments(of: day)?.isEmpty == false)
    }

    /// Eine Aufnahme mit allen Messungen des Replays, die noch läuft; die Auswertung beginnt erst mit `isUIVisible = true`.
    private func makeRepository() throws -> DayRepository { DayRepository(container: try PersistenceController.makeContainer(inMemory: true)) }

    private func runningService(backgroundFrom points: Int, in repository: DayRepository? = nil) async throws -> TrackingService {
        let repo = try repository ?? makeRepository()
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        let source = OpenEndedSource(events: try await ReplayParser.load(contentsOf: item.url).entries.map(\.event))
        let service = TrackingService(repository: repo) { [source] }
        service.isUIVisible = false
        service.backgroundEvaluationPoints = points
        service.detectionInterval = 0
        await service.start()
        for _ in 0..<400 where service.livePoints.count < 4_000 { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(200))
        return service
    }

    /// Auf der Tafel und später im Verlauf steht dasselbe Höchsttempo wie bei der schnellsten Abfahrt.
    @Test func topSpeedIsTheFastestRun() async throws {
        let live = try await runningService(backgroundFrom: .max)
        live.isUIVisible = true
        #expect(live.topSpeed == live.summary.runs.map(\.maxSpeed).max())
        live.stop()

        let (service, repo, _) = try await makeService()
        await service.start()
        for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        let day = try #require(try repo.allDays().first)
        #expect(day.maxSpeed == repo.segments(of: day).filter { $0.kind == .run }.map(\.maxSpeed).max())
    }

    /// Lange Tage werden neben dem Hauptthread ausgewertet, mit demselben Ergebnis.
    @Test func backgroundEvaluationGivesTheSameSegments() async throws {
        let direct = try await runningService(backgroundFrom: .max), background = try await runningService(backgroundFrom: 1)
        direct.isUIVisible = true
        #expect(!direct.segments.isEmpty)
        let before = background.trackRevision
        background.isUIVisible = true
        #expect(background.segments.isEmpty)   // blockiert nicht
        for _ in 0..<200 where background.trackRevision == before { try await Task.sleep(for: .milliseconds(10)) }
        #expect(background.segments.map(\.startIndex) == direct.segments.map(\.startIndex))
        #expect(background.segments.map(\.kind) == direct.segments.map(\.kind))
        #expect(background.liveRuns == direct.liveRuns)
        #expect(background.summary.runs.count == background.liveRuns)
        direct.stop(); background.stop()
    }

    /// Von Hand beendet wird neben dem Hauptthread ausgewertet: Es muss derselbe Tag herauskommen.
    @Test func finishingInTheBackgroundGivesTheSameDay() async throws {
        let slowRepo = try makeRepository(), quickRepo = try makeRepository()
        let slow = try await runningService(backgroundFrom: .max, in: slowRepo)
        let quick = try await runningService(backgroundFrom: .max, in: quickRepo)
        slow.stop()
        let finishing = Task { await quick.finish() }
        await Task.yield()
        #expect(quick.isFinishing && quick.isRecording)   // blockiert nicht
        await quick.finish()                              // zweites Tippen ändert nichts
        await finishing.value
        #expect(quick.state == .idle && !quick.isFinishing)
        let old = try #require(try slowRepo.allDays().first), new = try #require(try quickRepo.allDays().first)
        #expect(!new.isActive)
        #expect(new.endDate == old.endDate)
        #expect(new.pointCount == old.pointCount)
        #expect(new.runCount == old.runCount)
        #expect(new.runCount > 0)
        #expect(new.descent == old.descent)
        #expect(new.maxSpeed == old.maxSpeed)
        #expect(new.distance == old.distance)
        let expected = slowRepo.segments(of: old).map(\.startIndex)
        #expect(quickRepo.storedSegments(of: new)?.map(\.startIndex) == expected)
    }

    /// Beendet Siri den Tag, während die Auswertung läuft, bleibt es bei einem fertigen Tag.
    @Test func stoppingWhileFinishingIsSafe() async throws {
        let repo = try makeRepository()
        let service = try await runningService(backgroundFrom: .max, in: repo)
        let finishing = Task { await service.finish() }
        await Task.yield()
        service.stop()
        let finished = service.finishedDayID
        await finishing.value
        #expect(service.state == .idle && !service.isFinishing && service.finishedDayID == finished)
        let days = try repo.allDays()
        #expect(days.map(\.isActive) == [false])
    }

    /// Endet der Tag mitten in der Auswertung, darf ihr Ergebnis nicht mehr auf „Heute“ auftauchen.
    @Test func resultAfterTheEndIsDropped() async throws {
        let service = try await runningService(backgroundFrom: 1)
        let before = service.trackRevision
        service.isUIVisible = true
        service.stop()
        try await Task.sleep(for: .milliseconds(300))
        #expect(service.state == .idle && service.segments.isEmpty && service.trackRevision == before)
    }

    /// Barometer blockiert: Der Dienst meldet es am Ende, die nächste Aufnahme beginnt dann mit GPS-Höhe.
    @Test func aFailedStartLeavesNoEmptyDay() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let broken = TrackingService(repository: repo) { throw CocoaError(.fileNoSuchFile) }
        await broken.start()
        #expect(broken.state == .idle && broken.errorMessage != nil)
        #expect(try repo.allDays().isEmpty)

        let (service, other, _) = try await makeService()
        service.startBlocker = { "Standort fehlt" }
        await service.start()
        #expect(service.state == .idle)
        #expect(try other.allDays().isEmpty)
    }

    /// Gestern war der Akku leer: Heute beginnt kein Anhängsel an den alten Tag.
    @Test func yesterdaysOpenDayIsClosedInsteadOfResumed() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let yesterday = Date.now.addingTimeInterval(-26 * 3600)
        let day = try repo.startDay(at: yesterday)
        var engine = TrackingEngine()
        for i in 0..<40 {
            engine.process(.location(LocationReading(timestamp: yesterday + Double(i), coordinate: GeoPoint(latitude: 46.98 + Double(i) * 1e-4, longitude: 10.32),
                                                     altitude: 2300, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 11, speedAccuracy: 0.5)))
        }
        try repo.append(engine.drainPoints(), engine: engine, to: day)
        let empty = try repo.startDay(at: yesterday)
        let emptyID = empty.id

        let service = TrackingService(repository: repo) { [] }
        await service.restoreIfNeeded()
        #expect(service.state == .idle)
        #expect(!day.isActive && day.pointCount == 40)
        #expect(abs(try #require(day.endDate).timeIntervalSince(yesterday + 39)) < 1)
        #expect(try repo.day(id: emptyID) == nil)
    }

    /// Ist der Engine-Zustand nicht lesbar, bleiben die gespeicherten Tageswerte stehen.
    @Test func leftoverDayKeepsItsTotalsWithoutEngineState() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let yesterday = Date.now.addingTimeInterval(-26 * 3600)
        let day = try repo.startDay(at: yesterday)
        var engine = TrackingEngine()
        for i in 0..<40 {
            engine.process(.location(LocationReading(timestamp: yesterday + Double(i), coordinate: GeoPoint(latitude: 46.98 + Double(i) * 1e-4, longitude: 10.32),
                                                     altitude: 2300, horizontalAccuracy: 5, verticalAccuracy: 5, speed: 11, speedAccuracy: 0.5)))
        }
        try repo.append(engine.drainPoints(), engine: engine, to: day)
        let distance = day.distance
        #expect(distance > 100)
        day.engineState = Data("kaputt".utf8)

        await TrackingService(repository: repo) { [] }.restoreIfNeeded()
        #expect(!day.isActive && day.distance == distance && day.pointCount == 40)
    }

    /// Wer nach einem Sturz nicht antwortet, soll für die Crew sichtbar bleiben.
    @Test func openFallAlertKeepsTheDayRunning() {
        let now = Date.now
        #expect(TrackingService.mayEndAutomatically(fallRaised: nil, now: now))
        #expect(!TrackingService.mayEndAutomatically(fallRaised: now - 5 * 3600, now: now))
        #expect(TrackingService.mayEndAutomatically(fallRaised: now - 13 * 3600, now: now))
    }

    /// Grobe Ortungen im Liegen ersetzen die Sturzstelle nicht.
    @Test func fallPlacePrefersPreciseFixes() {
        let t = Date.now, spot = GeoPoint(latitude: 46.98, longitude: 10.32), other = GeoPoint(latitude: 46.981, longitude: 10.32)
        let alert = FallDetector.Alert(time: t, coordinate: spot, speedBefore: 14)
        func fix(_ after: Double, accuracy: Double) -> LocationReading {
            LocationReading(timestamp: t + after, coordinate: other, altitude: 2300, horizontalAccuracy: accuracy, verticalAccuracy: 8, speed: 0)
        }
        #expect(alert.place(latest: nil) == spot)
        #expect(alert.place(latest: fix(600, accuracy: 100)) == spot)
        #expect(alert.place(latest: fix(-5, accuracy: 5)) == spot)
        #expect(alert.place(latest: fix(600, accuracy: 8)) == other)
    }

    @Test func openDayIsOnlyOverOnAnotherDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))! }
        #expect(!TrackingService.isOver(lastPoint: at(5, 9), now: at(5, 15), calendar: calendar))
        #expect(!TrackingService.isOver(lastPoint: at(5, 23), now: at(6, 0), calendar: calendar))
        #expect(TrackingService.isOver(lastPoint: at(5, 16), now: at(6, 9), calendar: calendar))
    }

    @Test func locationProblems() {
        #expect(PermissionsService.problem(location: .denied, precise: true) == .denied)
        #expect(PermissionsService.problem(location: .whenInUse, precise: false) == .imprecise)
        #expect(PermissionsService.problem(location: .always, precise: true) == nil)
        #expect(PermissionsService.problem(location: .notDetermined, precise: false) == nil)
    }

    @Test func blockedBarometerIsRememberedForTheNextDay() async throws {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        var log = try await ReplayParser.load(contentsOf: item.url)
        for i in log.entries.indices {
            if case .altitude(var r) = log.entries[i].event {
                r.relativeAltitude = 0
                log.entries[i].event = .altitude(r)
            }
        }
        let blocked = log
        let service = TrackingService(repository: repo) { [ReplaySensorSource(log: blocked, speed: .infinity)] }
        var suspect = false
        service.barometerSuspect = { suspect }
        service.onBarometerVerdict = { suspect = !$0 }
        func record() async throws {
            await service.start()
            for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        }
        try await record()
        #expect(suspect)
        try await record()
        #expect(suspect)
        let days = try repo.allDays()
        #expect(days.count == 2)
        // Ein Tag beginnt noch mit dem Barometer, der andere hat nur GPS-Höhe
        let onlyGPS = days.map { repo.storedPoints(of: $0).allSatisfy { $0.altitudeSource == .gps } }
        #expect(onlyGPS.count { $0 } == 1)
    }

    /// Schalter „Barometer benutzen“ aus: Der ganze Tag hat GPS-Höhe, das gemerkte Urteil bleibt unberührt.
    @Test func switchedOffBarometerRecordsGPSAltitudeOnly() async throws {
        let (service, repo, log) = try await makeService()
        service.usesBarometer = { false }
        var verdicts = 0
        service.onBarometerVerdict = { _ in verdicts += 1 }
        await service.start()
        for _ in 0..<200 where service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        let day = try #require(try repo.allDays().first)
        #expect(repo.storedPoints(of: day).allSatisfy { $0.altitudeSource == .gps })
        #expect(day.runCount == log.header.expected?.runs)
        #expect(day.liftCount == log.header.expected?.lifts)
        #expect(verdicts == 0)
    }

    @Test func barometerSwitchIsOffByDefaultAndSaved() throws {
        let name = "barometer-switch-test"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = TrackingSourceSettings(defaults: defaults)
        #expect(!settings.usesBarometer)
        settings.usesBarometer = true
        #expect(TrackingSourceSettings(defaults: defaults).usesBarometer)
    }

    @Test func restoreResumesActiveDay() async throws {
        let (service, repo, _) = try await makeService()
        let day = try repo.startDay(at: .now)   // simuliert: App wurde während der Aufnahme beendet
        await service.restoreIfNeeded()
        #expect(service.activeDayID == day.id)
        #expect(service.resumedAfterRestart)
        service.stop()
        #expect(try repo.activeDay() == nil)
    }

    /// Der Selbsttest in den Einstellungen besteht auf allen mitgelieferten Tagen, mit und ohne Barometer.
    @Test func replayCheckPassesOnBundledDays() async throws {
        let check = ReplayCheck(analyzer: DayAnalyzer())
        var checked = 0
        for item in ReplayCatalog().items() where item.isBundled {
            let log = try ReplayParser.parse(Data(contentsOf: item.url))
            guard let expected = log.header.expected else { continue }
            for barometer in [true, false] {
                #expect(check.problems(check.run(log, usesBarometer: barometer), expected: expected).isEmpty, "\(item.displayName), Barometer \(barometer)")
            }
            var wrong = check.run(log, usesBarometer: true)
            wrong.runs += 1
            #expect(check.problems(wrong, expected: expected).count == 1)
            checked += 1
        }
        #expect(checked >= 4)
    }

    /// Schlechter Empfang ohne Barometer: Am echten Tag bleiben alle Abfahrten und Lifte erhalten.
    @Test(arguments: PoorReception.levels) func poorReceptionKeepsRunsAndLifts(level: PoorReception) async throws {
        let resort = try ResortLoader().load("ischgl")
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_real_day.skireplay" })
        let log = try ReplayParser.parse(Data(contentsOf: item.url))
        #expect(level.apply(to: log, seed: 1).entries == level.apply(to: log, seed: 1).entries)
        #expect(level.apply(to: log, seed: 1).entries != level.apply(to: log, seed: 2).entries)
        var analyzer = DayAnalyzer(resortFor: { _ in resort })
        analyzer.terrain = try #require(TerrainTiles.bundled(resortID: "ischgl"))
        let check = ReplayCheck(analyzer: analyzer)
        let result = check.hardness(log, normal: check.run(log, usesBarometer: false), level: level)
        #expect(result.exact == result.outcomes.count)
        #expect(result.distance < 0.03 && result.descent < 0.06)
    }

    /// Auch wo Lifte und Gelände der Karte nicht zur Aufnahme passen, zerfällt bis 28 m keine Liftfahrt, und beim Anstehen kommen keine
    /// Höhenmeter dazu.
    @Test(arguments: PoorReception.levels.prefix(3)) func poorReceptionKeepsLiftsTheMapDoesNotKnow(level: PoorReception) async throws {
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent == "ischgl_synthetic_day.skireplay" })
        let log = try ReplayParser.parse(Data(contentsOf: item.url))
        let check = ReplayCheck(analyzer: DayAnalyzer())
        let result = check.hardness(log, normal: check.run(log, usesBarometer: false), level: level)
        #expect(result.exact == result.outcomes.count)
        #expect(result.descent < 0.06)
    }

    /// Startet iOS die App neu, während jemand liegt, bleibt der Hinweis offen, aber nur am selben Tag.
    @Test func openFallSurvivesARestart() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let raised = Date.now - 300
        let alert = FallDetector.Alert(time: raised - 45, coordinate: GeoPoint(latitude: 46.98, longitude: 10.32), speedBefore: 14)
        func store(_ day: UUID) throws {
            defaults.set(try JSONEncoder().encode(FallDetector.OpenAlert(dayID: day, alert: alert, raised: raised)), forKey: "openFallAlert")
        }
        let (service, repo, _) = try await makeService()
        service.fallStore = defaults
        try store(try repo.startDay(at: .now).id)
        await service.restoreIfNeeded()
        #expect(service.fallAlert == alert)
        #expect(service.unansweredFall == alert.time)      // die 90 s zum Antworten sind längst um
        service.fallAlert = nil                            // „Mir geht's gut“
        #expect(defaults.data(forKey: "openFallAlert") == nil)
        service.stop()

        let (other, otherRepo, _) = try await makeService()
        other.fallStore = defaults
        try store(UUID())                                  // von einem anderen Tag
        _ = try otherRepo.startDay(at: .now)
        await other.restoreIfNeeded()
        #expect(other.fallAlert == nil)
        other.stop()
    }
}

/// Liefert alle Messungen sofort und bleibt dann offen, wie ein iPhone, das weiter aufzeichnet.
private final class OpenEndedSource: SensorSource {
    let name = "Test"
    let isAvailable = true
    private let all: [SensorEvent]
    private var continuation: AsyncStream<SensorEvent>.Continuation?

    init(events: [SensorEvent]) { all = events }

    func events() -> AsyncStream<SensorEvent> {
        let (stream, continuation) = AsyncStream<SensorEvent>.makeStream()
        self.continuation = continuation
        for e in all { continuation.yield(e) }
        return stream
    }

    func stop() { continuation?.finish() }
}
