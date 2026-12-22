import Foundation
import Testing
@testable import Skitracker

/// Sonnenstand, Bergschatten und Sonnenzeiten der Pisten.
struct SunTests {
    private static func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
    private static let ischgl = GeoPoint(latitude: 46.98, longitude: 10.29)

    /// Ebene auf 2000 m, optional mit einer hohen Wand südlich einer Breite.
    private struct Plain: ElevationModel {
        var wallSouthOf: Double?
        func elevation(latitude: Double, longitude: Double) -> Double? {
            if let w = wallSouthOf, latitude < w { return 4000 }
            return 2000
        }
    }

    private static func resort(_ pistes: [Piste]) -> Resort {
        Resort(manifest: ResortManifest(id: "test", name: "Test", center: [10.29, 46.98], zoom: 12,
                                        bbox: [10.2, 46.9, 10.4, 47.1], attribution: ""), pistes: pistes, lifts: [])
    }

    private static func piste(_ id: String, ref: String, latitude: Double) -> Piste {
        Piste(id: id, ref: ref, difficulty: .easy, isArea: false, isConnection: false,
              line: [GeoPoint(latitude: latitude, longitude: 10.29), GeoPoint(latitude: latitude, longitude: 10.30)], length: 760)
    }

    @Test func solarPositionMatchesAlmanac() {
        // Wahrer Mittag: 90° − Breite ± Ekliptikschiefe, genau im Süden
        let winter = SolarPosition(date: Self.date("2026-12-22T12:17:10+01:00"), at: Self.ischgl)
        #expect(abs(winter.elevation - 19.6) < 0.15)
        #expect(abs(winter.azimuth - 180) < 0.5)
        let summer = SolarPosition(date: Self.date("2026-06-21T13:20:45+02:00"), at: Self.ischgl)
        #expect(abs(summer.elevation - 66.46) < 0.1)
        // Tagundnachtgleiche: Aufgang fast genau im Osten, Untergang im Westen
        let morning = SolarPosition(date: Self.date("2027-03-20T06:26:00+01:00"), at: Self.ischgl)
        #expect(abs(morning.elevation) < 1 && abs(morning.azimuth - 90) < 2)
        #expect(SolarPosition(date: Self.date("2026-12-22T00:00:00+01:00"), at: Self.ischgl).elevation < -50)
    }

    @Test func plainIsSunnyFromSunriseToSunset() throws {
        let sun = SunExposure(resort: Self.resort([Self.piste("a", ref: "1", latitude: 46.98)]), terrain: Plain())
        let day = try #require(sun.day(forGroup: "piste:1", on: Self.date("2026-12-22T11:00:00+01:00"), calendar: SunService.calendar))
        #expect(day.windows.count == 1)
        #expect(abs(day.total - 8.4 * 3600) < 1200)
        #expect(day.maxShare == 1)
        #expect(sun.day(forGroup: "piste:99", on: .now, calendar: SunService.calendar) == nil)
        #expect(sun.snapshot(at: Self.date("2026-12-22T20:00:00+01:00")).lit.isEmpty)
    }

    @Test func mountainInTheSouthCastsShadow() throws {
        // Wand 2000 m hoch: 1 km entfernt immer Schatten, 11 km entfernt (Horizont ~10°) mittags Sonne
        let resort = Self.resort([Self.piste("a", ref: "1", latitude: 46.95), Self.piste("b", ref: "2", latitude: 47.04)])
        let sun = SunExposure(resort: resort, terrain: Plain(wallSouthOf: 46.941))
        let noon = Self.date("2026-12-22T12:17:00+01:00")
        #expect(sun.snapshot(at: noon).sunnyGroups == ["piste:2"])
        let shaded = try #require(sun.day(forGroup: "piste:1", on: noon, calendar: SunService.calendar))
        #expect(!shaded.isSunny(at: noon))
        let sunny = try #require(sun.day(forGroup: "piste:2", on: noon, calendar: SunService.calendar))
        #expect(sunny.isSunny(at: noon) && sunny.share(at: noon) == 1)
    }

    @Test func splitKeepsLengthAndEnds() {
        let line = [GeoPoint(latitude: 46.98, longitude: 10.29), GeoPoint(latitude: 46.9805, longitude: 10.2901),
                    GeoPoint(latitude: 46.983, longitude: 10.292)]
        let pieces = SunExposure.split(line, length: 60)
        #expect(pieces.first?.first == line.first && pieces.last?.last == line.last)
        #expect(abs(pieces.reduce(0) { $0 + GeoMath.length(of: $1) } - GeoMath.length(of: line)) < 0.1)
        #expect(pieces.allSatisfy { GeoMath.length(of: $0) < 61 })
        for (a, b) in zip(pieces, pieces.dropFirst()) { #expect(a.last == b.first) }
    }

    /// Echtes Gelände: im Dezember kürzere Sonne als im März, morgens weniger Pisten als mittags.
    @Test func ischglHasPlausibleSun() throws {
        let resort = try ResortLoader().load("ischgl")
        let terrain = try #require(TerrainTiles.bundled(resortID: "ischgl"))
        #expect(terrain.coarseElevation(latitude: 46.85, longitude: 10.15) != nil)   // Silvretta, außerhalb des Pakets
        let sun = SunExposure(resort: resort, terrain: terrain)
        let morning = sun.snapshot(at: Self.date("2026-12-22T09:00:00+01:00"))
        let noon = sun.snapshot(at: Self.date("2026-12-22T12:15:00+01:00"))
        #expect(morning.sunnyGroups.count < noon.sunnyGroups.count / 2)
        #expect(noon.sunnyGroups.count < Set(resort.pistes.map(\.groupKey)).count)
        let december = try #require(sun.day(forGroup: "piste:11", on: noon.date, calendar: SunService.calendar))
        let march = try #require(sun.day(forGroup: "piste:11", on: Self.date("2027-03-15T12:00:00+01:00"), calendar: SunService.calendar))
        #expect(!december.windows.isEmpty)
        #expect(march.total > december.total + 3600)
    }

    @Test func planLabelsBelongToRealPistes() throws {
        let resort = try ResortLoader().load("ischgl")
        let plan = try #require(ResortLoader().planGeoreference("ischgl"))
        let labels = try #require(plan.labels)
        #expect(labels.allSatisfy { resort.piste(forGroup: $0.groupKey) != nil })
        // Jede nummerierte Piste ist auf dem Plan antippbar
        #expect(Set(resort.pistes.filter { !$0.isArea }.compactMap(\.ref)) == Set(labels.map(\.ref)))
        #expect(plan.label(atX: 2375, y: 1862, radius: 40)?.ref == "11")
        #expect(plan.label(atX: 100, y: 100, radius: 40) == nil)
    }

    @Test func daylightRunsFromSunriseToSunset() throws {
        let day = try #require(SolarPosition.daylight(on: Self.date("2026-12-22T23:30:00+01:00"), at: Self.ischgl, calendar: SunService.calendar))
        #expect(abs(day.start.timeIntervalSince(Self.date("2026-12-22T08:03:00+01:00"))) < 480)
        #expect(abs(day.end.timeIntervalSince(Self.date("2026-12-22T16:29:00+01:00"))) < 480)
        // Polarnacht
        #expect(SolarPosition.daylight(on: day.start, at: GeoPoint(latitude: 80, longitude: 10), calendar: SunService.calendar) == nil)
    }

    /// Der Zeitregler rechnet für die gewählte Zeit, die letzte Auswahl gewinnt, Schließen führt zurück zu jetzt.
    @Test func previewShowsTheChosenTime() async throws {
        let defaults = try #require(UserDefaults(suiteName: "SunTests.preview"))
        defaults.removePersistentDomain(forName: "SunTests.preview")
        let service = SunService(resort: Self.resort([Self.piste("a", ref: "1", latitude: 46.98)]), defaults: defaults) { Plain() }
        let day = try #require(service.daylight)
        service.openPreview()
        #expect(service.preview.map { day.start.addingTimeInterval(-300) <= $0 && $0 <= day.end.addingTimeInterval(300) } == true)
        for minutes in [60.0, 90, 120, 182] { service.select(day.start.addingTimeInterval(minutes * 60)) }
        let chosen = day.start.addingTimeInterval(180 * 60)   // auf 5 min gerundet
        #expect(service.preview == chosen)
        for _ in 0..<200 where service.snapshot?.date != chosen { try await Task.sleep(for: .milliseconds(20)) }
        #expect(service.snapshot?.date == chosen)
        #expect(service.snapshot?.sunnyGroups == ["piste:1"])
        service.closePreview()
        #expect(service.preview == nil)
        for _ in 0..<200 where service.snapshot?.date == chosen { try await Task.sleep(for: .milliseconds(20)) }
        #expect(abs(service.snapshot?.date.timeIntervalSinceNow ?? -999) < 30)
        service.openPreview()
        service.isOn = false
        #expect(service.preview == nil)
    }

    @Test func statusNamesTheChosenTime() {
        let noon = Self.date("2026-12-22T12:00:00+01:00")
        let day = SunDay(windows: [DateInterval(start: noon, duration: 7200)], shares: [1], start: noon, step: 7200)
        #expect(SunText.status(day, now: noon) == "Jetzt sonnig, noch bis 14:00 Uhr")
        #expect(SunText.status(day, now: noon, preview: noon.addingTimeInterval(-3600)) == "Um 11:00 Uhr schattig, Sonne ab 12:00 Uhr")
        #expect(SunText.status(day, now: noon, preview: noon.addingTimeInterval(9000)) == "Um 14:30 Uhr keine Sonne mehr")
    }

    @Test func oldWeatherSaysNothingAboutClouds() throws {
        let now = Date.now
        let weather = try OpenMeteo.parse(Data(WeatherSample.json.utf8), fetched: now)   // Berg: Schneefall
        #expect(SunService.isOvercast(weather, now: now))
        #expect(!SunService.isOvercast(weather, now: now.addingTimeInterval(3 * 3600)))
        #expect(!SunService.isOvercast(nil, now: now))
    }
}
