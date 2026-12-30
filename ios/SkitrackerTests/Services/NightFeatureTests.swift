import Foundation
import SwiftData
import Testing
@testable import Skitracker

/// Update-Prüfung, Ansagen, Tageskorrektur, Rückblick, Backup, Stundenwetter, Treffpunkt.
@MainActor
struct NightFeatureTests {
    // MARK: Update

    private func releases(_ items: [String]) -> Data { Data("[\(items.joined(separator: ","))]".utf8) }
    private func release(_ tag: String, name: String = "Skitracker 4.0", host: String = "github.com", draft: Bool = false, asset: String = "Skitracker.ipa") -> String {
        """
        {"tag_name":"\(tag)","name":"\(name)","body":"Neu:\\n- Eins\\n* Zwei\\nText","draft":\(draft),"prerelease":false,"published_at":"2026-12-23T06:00:00Z",
        "html_url":"https://github.com/Greg945/Skitracker/releases/tag/\(tag)","assets":[{"name":"\(asset)","size":21000000,"browser_download_url":"https://\(host)/Greg945/Skitracker/releases/download/\(tag)/\(asset)"}]}
        """
    }

    @Test func findsTheNewestIOSRelease() throws {
        let r = try #require(try AppRelease.latest(in: releases([release("android-99", asset: "Skitracker.apk"), release("ios-30"), release("ios-31", name: "Skitracker 4.1"), release("ios-40", draft: true)])))
        #expect(r.build == 31 && r.number == "4.1")
        #expect(r.notes == ["Eins", "Zwei"])
        #expect(r.sideStoreURL?.absoluteString.hasPrefix("sidestore://install?url=https") == true)
        #expect(try AppRelease.latest(in: releases([])) == nil)
        #expect(try AppRelease.latest(in: releases([release("ios-50", host: "evil.example")])) == nil)
    }

    /// Antwortet statt GitHub.
    private final class FeedStub: URLProtocol {
        nonisolated(unsafe) static var body: Data?
        nonisolated(unsafe) static var requests = 0
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            Self.requests += 1
            guard let body = Self.body, let url = request.url,
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil) else {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// Liegt inzwischen etwas Neueres bereit, ersetzt es die gemerkte Version; ohne Netz bleibt sie stehen.
    @Test func updateButtonAlwaysOffersTheNewest() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FeedStub.self]
        let session = URLSession(configuration: config)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        FeedStub.requests = 0
        FeedStub.body = releases([release("ios-36")])
        let service = UpdateService(defaults: defaults, session: session, currentBuild: 35)
        await service.checkIfDue()
        #expect(service.available?.build == 36)
        await service.checkIfDue()
        #expect(FeedStub.requests == 1)   // eben erst nachgesehen
        FeedStub.body = releases([release("ios-36"), release("ios-37")])
        await service.checkIfDue(after: 0)
        #expect(service.available?.build == 37)
        FeedStub.body = nil
        await service.check()
        #expect(service.available?.build == 37)
        // Nach dem Installieren der 37 ist alles aktuell, auch aus dem Gemerkten.
        #expect(UpdateService(defaults: defaults, session: session, currentBuild: 37).available == nil)
    }

    // MARK: Ansagen

    @Test func voiceReadsNumbersAndNames() {
        #expect(NavigationVoice.spoken("14a Idjochabfahrt") == "Piste 14 a, Idjochabfahrt")
        #expect(NavigationVoice.spoken("Piste 12") == "Piste 12")
        #expect(NavigationVoice.spoken("B3 Idjochbahn") == "Idjochbahn")
        #expect(NavigationVoice.spoken("Mia") == "Mia")
        var step = SkiRoute.Step(index: 1, kind: .piste(difficulty: .easy), key: "piste:7", title: "Piste 7", distance: 100, time: 10, turn: .left, line: [], offset: 0)
        #expect(NavigationVoice.text(.ahead(meters: 97), step: step, goal: "") == "In 100 Metern: Links auf Piste 7.")
        step.kind = .lift; step.title = "B3 Idjochbahn"
        #expect(NavigationVoice.text(.now, step: step, goal: "") == "Nimm den Lift Idjochbahn.")
        #expect(NavigationVoice.text(.arrived, step: nil, goal: "Mia") == "Du bist da: Mia.")
        #expect(NavigationVoice.text(.detour(["B3 Idjochbahn"]), step: nil, goal: "") == "Idjochbahn ist zu. Neue Route.")
        #expect(NavigationVoice.text(.blocked(["B3 Idjochbahn", "Piste 7"]), step: nil, goal: "")
            == "Achtung, Idjochbahn und Piste 7 sind zu. Ich finde keinen anderen Weg.")
        #expect(NavigationVoice.text(.closing(.init(key: "lift:B3", title: "B3 Idjochbahn", closes: 16 * 3600, reached: 16 * 3600 + 300)), step: nil, goal: "")
            == "Achtung, Idjochbahn schließt um 16:00 Uhr. Das geht sich nicht aus.")
        #expect(NavigationVoice.text(.closing(.init(key: "lift:B3", title: "B3 Idjochbahn", closes: 16 * 3600, reached: 16 * 3600 - 60)), step: nil, goal: "")
            == "Achtung, Idjochbahn schließt um 16:00 Uhr. Das wird knapp.")
        step.kind = .piste(difficulty: .easy); step.title = "Skiweg"
        #expect(NavigationVoice.action(step) == "Links auf den Skiweg")
    }

    // MARK: Tag korrigieren

    private func recordedDay() async throws -> (DayRepository, SkiDayRecord) {
        let repo = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent.contains("synthetic") })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let service = TrackingService(repository: repo) { [ReplaySensorSource(log: log, speed: 0)] }
        await service.start()
        while service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        return (repo, try #require(try repo.allDays().first))
    }

    @Test func trimmingIsReversibleAndChangesTheTotals() async throws {
        let (repo, day) = try await recordedDay()
        let runs = day.runCount, distance = day.distance, descent = day.descent, start = day.startDate, end = day.endDate
        let segments = repo.segments(of: day)
        let cut = try #require(segments.filter { $0.kind == .run }.dropFirst(2).first).start
        var edits = DayEdits()
        edits.trimEnd = cut
        try repo.setEdits(edits, for: day)
        #expect(day.runCount == 2)
        #expect(day.distance < distance * 0.7 && day.distance > 0)
        #expect(day.descent < descent)
        #expect(day.endDate! <= cut.addingTimeInterval(1))
        #expect(repo.points(of: day).last!.timestamp <= cut)
        #expect(repo.storedPoints(of: day).count > repo.points(of: day).count)
        try repo.setEdits(DayEdits(), for: day)
        #expect(day.runCount == runs && day.distance == distance && day.descent == descent && day.startDate == start && day.endDate == end)
        #expect(day.editsData == nil)
    }

    @Test func swappingLiftAndRunSurvivesReanalysisAndBackup() async throws {
        let (repo, day) = try await recordedDay()
        let lifts = day.liftCount, runs = day.runCount
        let lift = try #require(repo.segments(of: day).first { $0.kind == .lift })
        var edits = DayEdits()
        edits.setKind(.run, from: lift.start, to: lift.end)
        try repo.setEdits(edits, for: day)
        #expect(day.liftCount == lifts - 1 && day.runCount == runs + 1)
        day.segmentsVersion = 0   // neue Erkennung: Korrektur bleibt
        #expect(repo.segments(of: day).first { $0.start == lift.start }?.kind == .run)

        let data = try BackupService(repository: repo).exportData(appVersion: "test")
        let other = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        #expect(try BackupService(repository: other).importData(data) == 1)
        let copy = try #require(try other.allDays().first)
        #expect(copy.runCount == day.runCount && copy.liftCount == day.liftCount)
        #expect(copy.edits.kinds == edits.kinds)
    }

    @Test func recalculatingWithoutBarometerIsReversibleAndInTheBackup() async throws {
        let (repo, day) = try await recordedDay()
        let ascent = day.ascent, descent = day.descent, distance = day.distance, top = day.maxSpeed, runs = day.runCount
        #expect(repo.points(of: day).contains { $0.altitudeSource == .barometer })
        var edits = DayEdits()
        edits.gpsAltitudeOnly = true
        try repo.setEdits(edits, for: day)
        #expect(repo.points(of: day).allSatisfy { $0.altitudeSource == .gps })
        #expect(repo.storedPoints(of: day).contains { $0.altitudeSource == .barometer })   // Aufzeichnung unverändert
        #expect(day.descent != descent && abs(day.descent - descent) < 0.2 * descent)
        #expect(day.distance == distance && day.maxSpeed == top && day.runCount == runs)

        let data = try BackupService(repository: repo).exportData(appVersion: "test")
        let other = DayRepository(container: try PersistenceController.makeContainer(inMemory: true))
        #expect(try BackupService(repository: other).importData(data) == 1)
        let copy = try #require(try other.allDays().first)
        #expect(copy.edits.usesGPSAltitudeOnly && abs(copy.descent - day.descent) < 0.01)
        #expect(other.points(of: copy).allSatisfy { $0.altitudeSource == .gps })

        try repo.setEdits(DayEdits(), for: day)
        #expect(day.ascent == ascent && day.descent == descent && day.editsData == nil)
    }

    @Test func dayCanBecomeAWalkingTestAndBack() async throws {
        let (repo, day) = try await recordedDay()
        let runs = day.runCount, lifts = day.liftCount, distance = day.distance
        try repo.setEdits(DayEdits(), mode: .walkingTest, for: day)
        #expect(day.mode == .walkingTest && day.distance == distance)
        try repo.setEdits(DayEdits(), mode: .ski, for: day)
        #expect(day.mode == .ski && day.runCount == runs && day.liftCount == lifts)
    }

    @Test func editsFromOlderBackupsStillDecode() throws {
        let old = try JSONDecoder().decode(DayEdits.self, from: Data(#"{"kinds":[]}"#.utf8))
        #expect(old.isEmpty && !old.usesGPSAltitudeOnly)
        // Zu wenige GPS-Höhen: Der Tag bleibt, wie er ist
        var edits = DayEdits()
        edits.gpsAltitudeOnly = true
        let p = TrackPoint(timestamp: .now, coordinate: GeoPoint(latitude: 47, longitude: 10), altitude: 2000, speed: 5,
                           horizontalAccuracy: 5, altitudeSource: .barometer)
        #expect(edits.adjust([p, p]) == [p, p])
    }

    @Test func cuttingEverythingIsRefused() async throws {
        let (repo, day) = try await recordedDay()
        let distance = day.distance
        var edits = DayEdits()
        edits.trimEnd = day.startDate.addingTimeInterval(-60)
        #expect(throws: DayRepository.EditError.self) { try repo.setEdits(edits, for: day) }
        #expect(day.distance == distance && day.editsData == nil)
    }

    @Test func suggestsCuttingTheDriveHome() {
        let t0 = Date(timeIntervalSince1970: 1_797_940_800)
        func point(_ i: Int, _ lon: Double, _ speed: Double) -> TrackPoint {
            TrackPoint(timestamp: t0.addingTimeInterval(Double(i)), coordinate: GeoPoint(latitude: 47, longitude: lon), altitude: 1400, speed: speed, horizontalAccuracy: 5)
        }
        let ski = (0..<300).map { point($0, 10.3, 10) }, drive = (300..<900).map { point($0, 10.6, 18) }
        let run = Segment(kind: .run, start: ski[0].timestamp, end: ski[250].timestamp, startIndex: 0, endIndex: 250)
        let inside: (GeoPoint) -> Bool = { $0.longitude < 10.5 }
        #expect(DayEdits.suggestedEnd(points: ski + drive, segments: [run], isInside: inside) == run.end)
        #expect(DayEdits.suggestedEnd(points: ski, segments: [run], isInside: inside) == nil)
    }

    // MARK: Rückblick

    @Test func highlightsShowOnlyNewThings() {
        func day(_ offset: Double, speed: Double, keys: [String]) -> RecordBook.DayInput {
            let start = Date(timeIntervalSince1970: 1_797_940_800 + offset)
            let run = Segment(kind: .run, start: start, end: start.addingTimeInterval(300), startIndex: 0, endIndex: 9, distance: 1500, descent: 400, maxSpeed: speed,
                              matches: keys.map { ElementMatch(key: $0, startIndex: 0, endIndex: 9, distance: 500) })
            return .init(id: UUID(), date: start, segments: [run], maxAltitude: 2500, descent: 400)
        }
        let first = day(0, speed: 15, keys: ["piste:1"]), second = day(86400, speed: 20, keys: ["piste:1", "piste:2", "piste:Skiweg"])
        let h = DayHighlights.compute(day: second, before: [first], countedPistes: ["piste:1", "piste:2"])
        #expect(h.records.map(\.kind) == [.topSpeed])
        #expect(h.newPistes == ["piste:2"])
        let start = DayHighlights.compute(day: first, before: [], countedPistes: ["piste:1"])
        #expect(start.isFirstDay && start.records.isEmpty && start.newPistes == ["piste:1"])
    }

    // MARK: Backup

    @Test func automaticBackupKeepsTheLastThree() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in ["Skitracker-Auto-2026-01-01-1600.json", "Skitracker-Auto-2026-01-02-1600.json", "Skitracker-Auto-2026-01-03-1600.json", "Mein Backup.json"] {
            try Data("alt".utf8).write(to: dir.appending(path: name))
        }
        let (repo, _) = try await recordedDay()
        let auto = AutoBackupService(backup: BackupService(repository: repo), directory: dir, defaults: UserDefaults(suiteName: UUID().uuidString)!)
        await auto.run()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted()
        #expect(files.count == 4 && files.contains("Mein Backup.json"))
        #expect(!files.contains("Skitracker-Auto-2026-01-01-1600.json"))
        #expect(auto.lastBackup != nil && auto.errorMessage == nil)
        #expect(auto.needsExport(dayCount: 1) && !auto.needsExport(dayCount: 0))
        auto.noteExport()
        #expect(!auto.needsExport(dayCount: 1))
    }

    // MARK: Wetter

    @Test func hourlyWeatherIsReadAndSummarised() throws {
        let place = #"{"elevation":2800,"utc_offset_seconds":3600,"current":{"time":"2026-12-23T10:00","temperature_2m":-6,"weather_code":3,"wind_speed_10m":20,"wind_gusts_10m":40},"daily":{"time":[],"weather_code":[],"temperature_2m_max":[],"temperature_2m_min":[],"snowfall_sum":[],"sunshine_duration":[],"wind_gusts_10m_max":[]},"hourly":{"time":["2026-12-23T09:00","2026-12-23T10:00","2026-12-23T11:00","2026-12-23T12:00"],"temperature_2m":[-7,-6,-5,null],"weather_code":[3,3,73,73],"wind_gusts_10m":[30,40,72,50],"snowfall":[0,0,1.4,2],"visibility":[20000,8000,300,300],"freezing_level_height":[900,1000,1100,1100]}}"#
        let w = try OpenMeteo.parse(Data("[\(place),\(place)]".utf8))
        let now = ISO8601DateFormatter().date(from: "2026-12-23T10:20:00+01:00")!
        let hours = w.summit.nextHours(from: now)
        #expect(hours.count == 2)                       // 10 und 11 Uhr; ohne Temperatur fällt 12 weg
        #expect(hours.last?.visibility == 300 && hours.last?.snowfall == 1.4)
        let night = ISO8601DateFormatter().date(from: "2026-12-22T22:30:00+01:00")!
        #expect(w.summit.nextHours(from: night).count == 3)                     // nachts: der nächste Skitag
        #expect(w.summit.nextHours(from: now.addingTimeInterval(9 * 3600)).isEmpty)
        let hint = MountainOutlook.hint(hours, elevation: 2800) { _ in "11:00" }
        #expect(hint == "Ab 11:00 Böen bis 72 km/h, Lifte können stehen.")
        #expect(MountainOutlook.hint([], elevation: 2800) { _ in "" } == nil)
    }

    // MARK: Freunde

    @Test func newestMeetingPointWinsAndCanBeCleared() {
        let now = Date(timeIntervalSince1970: 1_797_940_800), p = GeoPoint(latitude: 46.98, longitude: 10.31)
        let old = CrewMeetingPoint(set: now.addingTimeInterval(-600), point: p, title: "Idalp")
        let new = CrewMeetingPoint(set: now, point: p, title: "Alp Trida", at: now.addingTimeInterval(3600))
        #expect(CrewMeetingPoint.current(mine: old, friends: [new], now: now) == new)
        #expect(CrewMeetingPoint.current(mine: new, friends: [old], now: now) == new)
        // Hebt ein Freund seinen auf, bleiben die der anderen; hebe ich auf, sind die älteren bei mir weg, neuere nicht
        let cleared = CrewMeetingPoint(set: now, point: nil, title: "")
        #expect(CrewMeetingPoint.current(mine: nil, friends: [old, cleared], now: now) == old)
        #expect(CrewMeetingPoint.current(mine: cleared, friends: [old], now: now) == nil)
        let later = CrewMeetingPoint(set: now.addingTimeInterval(60), point: p, title: "Neu")
        #expect(CrewMeetingPoint.current(mine: cleared, friends: [later], now: now) == later)
        #expect(CrewMeetingPoint.current(mine: old, friends: [], now: now.addingTimeInterval(11 * 3600)) == nil)
        #expect(CrewMeetingPoint.current(mine: nil, friends: [], now: now) == nil)
    }

    /// Ältere Versionen und Android kennen die neuen Felder nicht; umgekehrt fehlen sie bei uns.
    @Test func crewDataStaysCompatible() throws {
        struct OldProfile: Codable { var name: String; var color: String }
        let p = CrewProfile(name: "Mia", color: "#0E9F73", meet: CrewMeetingPoint(set: .now, point: GeoPoint(latitude: 46.98, longitude: 10.31), title: "Idalp"))
        let old = try JSONDecoder().decode(OldProfile.self, from: JSONEncoder().encode(p))
        #expect(old.name == "Mia")
        #expect(try JSONDecoder().decode(CrewProfile.self, from: JSONEncoder().encode(old)).meet == nil)
        // Verschlüsselt muss es in das Limit des Servers passen (1400 Zeichen)
        let long = CrewProfile(name: String(repeating: "ä", count: 40), color: "#0E9F73",
                               meet: CrewMeetingPoint(set: .now, point: GeoPoint(latitude: 46.98123, longitude: 10.31456), title: String(repeating: "ö", count: 60), at: .now))
        let seal = try #require(CrewSeal(membership: .founding()))
        #expect(try seal.seal(long, kind: .profile, member: "a").count < 1400)
        let position = CrewPosition(time: .now, point: GeoPoint(latitude: 46.98, longitude: 10.31), speed: 3, activity: .idle)
        #expect(!String(decoding: try JSONEncoder().encode(position), as: UTF8.self).contains("fall"))
    }

    // MARK: Vergleich mit der Bestzeit

    private func ride(_ minute: Double, _ duration: Double, distance: Double = 1000, key: String = "piste:11") -> Segment {
        let start = Date(timeIntervalSince1970: 1_797_940_800 + minute * 60)
        return Segment(kind: .run, start: start, end: start.addingTimeInterval(duration), startIndex: 0, endIndex: 1, distance: distance,
                       matches: [ElementMatch(key: key, startIndex: 0, endIndex: 1, distance: distance, duration: duration, maxSpeed: 15)])
    }

    @Test func runIsComparedWithSimilarRunsOnly() throws {
        let slow = ride(0, 90), fast = ride(20, 70), short = ride(40, 30, distance: 500), other = ride(60, 50, key: "piste:7")
        let day = RecordBook.DayInput(id: UUID(), date: slow.start, segments: [slow, fast, short, other])
        let c = try #require(PisteComparison(run: slow, days: [day]))
        #expect(c.rank == 2 && c.count == 2 && c.gap == 20 && !c.isBest && c.bestOther == 70)
        let best = try #require(PisteComparison(run: fast, days: [day]))
        #expect(best.isBest && best.gap == -20)
        #expect(PisteComparison(run: short, days: [day]) == nil)    // kürzeres Stück: kein fairer Vergleich
        #expect(PisteComparison(run: other, days: [day]) == nil)    // erste Fahrt auf dieser Piste
    }

    // MARK: Technik-Zwischenspeicher

    @Test func techniqueTotalsFollowCorrections() async throws {
        let env = AppEnvironment(inMemory: true)
        let item = try #require(ReplayCatalog().items().first { $0.url.lastPathComponent.contains("technique_demo") })
        let log = try await ReplayParser.load(contentsOf: item.url)
        let service = TrackingService(repository: env.repository) { [ReplaySensorSource(log: log, speed: 0)] }
        await service.start()
        while service.state != .idle { try await Task.sleep(for: .milliseconds(50)) }
        let days = try env.repository.allDays(), day = try #require(days.first)
        let first = await TechniqueTotals.compute(days: days, environment: env)
        #expect(first.hasTechnique && first.days.count == 1)
        // Demo: 9 Sprünge. 4 liegen im Flachen bei Gehtempo nach einer Abfahrt und zählen dort nicht; die Karte des Tages zeigt keine.
        let points = env.repository.points(of: day), segments = env.repository.segments(of: day)
        let runs = segments.filter { $0.kind == .run }
        let shown = runs.map {
            MapTrack(points: points, segments: segments, revision: 1, highlight: $0.startIndex...$0.endIndex, heatmap: true).parts().jumps.count
        }
        #expect(MapTrack(points: points, segments: segments, revision: 1).parts().jumps.isEmpty)
        let whole = MapTrack(points: points, segments: segments, revision: 1, topSpeed: day.maxSpeed)
        let top = try #require(whole.parts().fastest)
        #expect(abs(SpeedHeatmap.held(points, top) - day.maxSpeed) < 0.1)
        #expect(shown == [1, 1, 0, 1, 2])
        #expect(first.totalJumps == 5)
        let outside = points.indices.filter { i in
            (points[i].motion?.airtime ?? 0) > 0 && !runs.contains { ($0.startIndex...($0.endIndex + 1)).contains(i) }
        }
        #expect(outside.count == 4 && outside.allSatisfy { points[$0].speed < 3 })
        let again = await TechniqueTotals.compute(days: days, environment: env)
        #expect(again.totalJumps == first.totalJumps && again.deepestLean?.value == first.deepestLean?.value)
        // Letzte Abfahrt abschneiden: Der gemerkte Stand gilt nicht mehr.
        let last = try #require(env.repository.segments(of: day).last { $0.kind == .run })
        var edits = DayEdits()
        edits.trimEnd = last.start.addingTimeInterval(-1)
        try env.repository.setEdits(edits, for: day)
        let after = await TechniqueTotals.compute(days: days, environment: env)
        #expect(after.days[0].runs == first.days[0].runs - 1)
    }
}
