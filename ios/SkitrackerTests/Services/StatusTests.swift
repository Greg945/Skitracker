import Foundation
import Testing
@testable import Skitracker

/// Offene Anlagen, Lawinenstufe, Heimweg.
@MainActor
struct StatusTests {
    private let zone = TimeZone(identifier: "Europe/Vienna")!

    // MARK: Seite von ischgl.com

    /// Aufbau wie auf der echten Seite (23.12.2026), gekürzt.
    private func lift(_ ref: String, open: Bool, hours: String = "09:00 -\n                16:00", slopes: [(String, Bool)] = []) -> String {
        """
        <div class="accordion-item facilities-accordion-item">
          <span class="icon icon-check facilities-accordion-item__status-icon facilities-accordion-item__status-icon--\(open ? "open" : "closed")" role="img"></span>
          <span class="icon icon-infr-zub facilities-accordion-item__icon me-2" role="img"></span>
          <span>\(ref)</span> <h5 class="mb-0">Bahn \(ref)</h5>
        """ + slopes.map { ref, open in
            """
            <div class="facilities-accordion-grid facilities-accordion-grid--slopes facilities-accordion-item__slopes">
              <span class="icon facilities-accordion-item__status-icon me-md-3 facilities-accordion-item__status-icon--\(open ? "open" : "closed")"></span>
              <span class="status status--medium" title="Medium"> <span class="status__letter">M</span>
                </span>
                    \(ref)
              </div>
            """
        }.joined() + "<td>Operating hours</td><td>\(hours)</td><td>Operating hours evening</td><td>19:00 - 20:30</td></div>"
    }

    private func page(_ blocks: [String]) -> String {
        "<html><div id=\"accordion-facilities\" class=\"accordion\">" + blocks.joined()
            + "</div><div class=\"capacity-update\">\n Last update 23.12.2026, 01:20 o&#039;clock</div></html>"
    }

    private func normalDay() -> [String] {
        [lift("A1", open: true, hours: "08:30 -\n 16:00", slopes: [("1", true), ("1a", true)]),
         lift("E5", open: false, slopes: [("41", false), ("40a", true)]),
         lift("E4", open: true, slopes: [("40a", false), ("41", false)])]
            + (1...20).map { lift("B\($0)", open: true, slopes: [("\($0 + 50)", true)]) }
    }

    @Test func readsLiftsPistesAndHours() throws {
        let s = try #require(ResortStatusParser.parse(page(normalDay()), fetched: .now, timeZone: zone))
        #expect(s.lifts.count == 23 && s.openLifts == 22)
        #expect(s.lifts["lift:A1"] == .init(isOpen: true, hours: .init(opens: 510, closes: 960)))
        #expect(s.state(forGroup: "lift:E5") == .closed)
        #expect(s.state(forGroup: "piste:1a") == .open)
        #expect(s.state(forGroup: "piste:41") == .closed)
        #expect(s.state(forGroup: "piste:40a") == .partly)       // ein Abschnitt offen, einer zu
        #expect(s.closedGroups == ["lift:E5", "piste:41"])
        #expect(s.updated == ISO8601DateFormatter().date(from: "2026-12-23T01:20:00+01:00"))
    }

    /// Lieber kein Stand als ein falscher, wenn die Seite umgebaut wurde.
    @Test func rejectsUnknownPages() {
        #expect(ResortStatusParser.parse("<html>Wartung</html>", fetched: .now, timeZone: zone) == nil)
        #expect(ResortStatusParser.parse(page([lift("A1", open: true)]), fetched: .now, timeZone: zone) == nil)
        #expect(ResortStatusParser.parse("", fetched: .now, timeZone: zone) == nil)
    }

    @Test func oldStatusDoesNotCount() throws {
        var s = try #require(ResortStatusParser.parse(page(normalDay()), fetched: .now, timeZone: zone))
        s.fetched = .now; s.updated = .now.addingTimeInterval(-600)
        #expect(s.isFresh(at: .now))
        s.updated = .now.addingTimeInterval(-4 * 3600)
        #expect(!s.isFresh(at: .now))
        s.updated = nil; s.fetched = .now.addingTimeInterval(-4 * 3600)
        #expect(!s.isFresh(at: .now))
    }

    // MARK: Lawinen

    private func bulletin(_ ratings: String) -> Data {
        Data("""
        {"bulletins":[{"regions":[{"name":"Silvretta Ost","regionID":"AT-07-12"}],
        "validTime":{"startTime":"2026-12-22T16:00:00Z","endTime":"2026-12-23T16:00:00Z"},"dangerRatings":[\(ratings)]}]}
        """.utf8)
    }

    @Test func avalancheLevelPerElevation() throws {
        let data = bulletin(#"{"mainValue":"low","elevation":{"upperBound":"2000"},"validTimePeriod":"all_day"},{"mainValue":"moderate","elevation":{"lowerBound":"2000"},"validTimePeriod":"all_day"}"#)
        let b = try #require(try AvalancheBulletin.parse(data, fetched: .now))
        #expect(b.highest == .moderate)
        #expect(b.text == "Stufe 2 (mäßig) über 2000 m, darunter 1")
        #expect(b.isValid(at: ISO8601DateFormatter().date(from: "2026-12-23T10:00:00Z")!))
        #expect(!b.isValid(at: ISO8601DateFormatter().date(from: "2026-12-23T17:00:00Z")!))
        #expect(try AvalancheBulletin.parse(data, region: "AT-07-99", fetched: .now) == nil)
    }

    /// Steigt die Gefahr am Nachmittag, zählt die höhere Stufe.
    @Test func afternoonRiseCounts() throws {
        let data = bulletin(#"{"mainValue":"moderate","validTimePeriod":"earlier"},{"mainValue":"considerable","validTimePeriod":"later"}"#)
        let b = try #require(try AvalancheBulletin.parse(data, fetched: .now))
        #expect(b.text == "Stufe 3 (erheblich)")
    }

    // MARK: Navigation meidet Geschlossenes

    @Test func routeAvoidsClosedLifts() throws {
        let resort = try ResortLoader().load("ischgl")
        let net = SkiNetwork(resort: resort)
        let start = try #require(resort.lifts.first { $0.groupKey == "lift:A2" }?.line.first)
        let goals = net.goalNodes(forGroup: "lift:B4")
        let normal = SkiRoute(hops: try #require(net.route(from: start, to: goals, ability: .expert)), resort: resort, goalTitle: "")
        let used = try #require(normal.steps.first { $0.kind == .lift }?.key)
        let other = SkiRoute(hops: try #require(net.route(from: start, to: goals, ability: .expert, avoiding: [used])), resort: resort, goalTitle: "")
        #expect(!other.steps.contains { $0.key == used })
        #expect(other.time >= normal.time)
        #expect(net.route(from: start, to: goals, ability: .expert, avoiding: ["lift:A1", "lift:A2", "lift:A3"]) == nil)
    }

    // MARK: Heimweg

    private func home(_ base: WayHome.Base = .ischgl, closing change: (inout [String: Int]) -> Void = { _ in }) throws -> (WayHome, Resort) {
        let resort = try ResortLoader().load("ischgl")
        var closing = try #require(ResortLoader().liftHours("ischgl")).updated(with: nil)
        change(&closing)
        return (WayHome(network: SkiNetwork(resort: resort), resort: resort, base: base, closing: closing, ability: .intermediate), resort)
    }

    private func top(_ key: String, _ resort: Resort) throws -> GeoPoint { try #require(resort.lifts.first { $0.groupKey == key }?.line.last) }
    private func bottom(_ key: String, _ resort: Resort) throws -> GeoPoint { try #require(resort.lifts.first { $0.groupKey == key }?.line.first) }

    @Test func fromTheTopOfPardatschgratYouCanSkiDown() throws {
        let (home, resort) = try home()
        let a = try #require(home.latestDeparture(from: top("lift:A2", resort)))
        #expect(a.latest > 15 * 3600 && a.latest < 17 * 3600)
        #expect(a.criticalLift == nil)
    }

    @Test func fromSamnaunYouNeedALiftInTime() throws {
        let (home, resort) = try home()
        let a = try #require(home.latestDeparture(from: bottom("lift:M2", resort)))
        #expect(a.criticalLift != nil)
        #expect(a.latest > 13 * 3600 && a.latest < 16 * 3600)
        // Schließt alles eine Stunde früher, muss man auch früher los.
        let (early, _) = try self.home { $0 = $0.mapValues { $0 - 60 } }
        let b = try #require(early.latestDeparture(from: bottom("lift:M2", resort)))
        #expect(b.latest < a.latest - 1800)
    }

    @Test func reminderAlsoComesWhenItIsAlreadyTight() {
        let latest = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let info = WayHomeService.Info(latest: latest, base: .ischgl, lift: "Höllbodenbahn", isLive: true)
        #expect(WayHomeService.reminder(info, now: latest - 45 * 60) == nil)
        #expect(WayHomeService.reminder(info, now: latest - 20 * 60)?.hasPrefix("Fahr spätestens um") == true)
        #expect(WayHomeService.reminder(info, now: latest + 5 * 60) == "Fahr jetzt gleich los: Höllbodenbahn ist für den Weg nach Ischgl schon knapp.")
        #expect(WayHomeService.reminder(info, now: latest + 25 * 60) == nil)
        #expect(WayHomeService.reminder(.init(latest: latest, base: .ischgl, lift: nil, isLive: true), now: latest) == nil)
    }

    @Test func noWayHomeWhenAllLiftsAreClosed() throws {
        let (home, resort) = try home { $0 = $0.mapValues { _ in 0 } }
        #expect(try home.latestDeparture(from: bottom("lift:M2", resort)) == nil)
        #expect(home.latestDeparture(from: GeoPoint(latitude: 48.2, longitude: 16.4)) == nil)
    }

    /// Mitten auf einer Liftfahrt oder daheim im Ort darf nie „kein Weg mehr“ stehen.
    @Test func neverClaimsStrandedWithoutKnowing() async throws {
        let resort = try ResortLoader().load("ischgl"), net = SkiNetwork(resort: resort)
        let hours = try #require(ResortLoader().liftHours("ischgl"))
        let noon = try #require(ISO8601DateFormatter().date(from: "2026-12-23T12:00:00+01:00"))
        func service(at p: GeoPoint, ability: SkiNetwork.Ability = .intermediate, status: ResortStatus? = nil) async -> WayHomeService {
            let s = WayHomeService(defaults: UserDefaults(suiteName: UUID().uuidString)!)
            await s.update(location: p, resort: resort, network: net, ability: ability, status: status, hours: hours, now: noon, recording: false)
            return s
        }
        let (home, _) = try home()
        // Punkte ohne Netz ringsum, aber im Skigebiet (über Tälern und Graten)
        var offNetwork = 0
        for lift in resort.lifts where lift.length > 1500 {
            let a = lift.line.first!, b = lift.line.last!
            let mid = GeoPoint(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)
            guard !home.isOnNetwork(mid) else { continue }
            offNetwork += 1
            let s = await service(at: mid)
            #expect(!s.isStranded && s.info == nil, "\(lift.title)")
        }
        #expect(offNetwork > 0)
        let valley = try #require(WayHome.valleyStations(.ischgl, resort).first)
        #expect(await service(at: valley).info == nil)
        // Alle Lifte zu: in Samnaun wirklich gestrandet, auch für Könner.
        let closed = ResortStatus(fetched: noon, updated: noon, lifts: hours.lifts.mapValues { _ in .init(isOpen: false, hours: nil) }, pistes: [:])
        let samnaun = try bottom("lift:M2", resort)
        let stranded = await service(at: samnaun, status: closed)
        #expect(stranded.isStranded && !stranded.needsHarderPistes)
    }

    /// „Heimweg starten“ führt ganz ins Tal, nicht nur zur Mittelstation.
    @Test func wayHomeLeadsToTheValley() async throws {
        let env = AppEnvironment(inMemory: true)
        let resort = try #require(env.defaultResort)
        let start = try top("lift:A2", resort)
        #expect(await env.startWayHome(from: start))
        let end = try #require(env.navigation.route?.line.last)
        #expect(WayHome.valleyStations(.ischgl, resort).contains { GeoMath.distance($0, end) < 200 })
        #expect(env.navigation.route?.goalTitle == "Ischgl")
    }

    @Test func closedLiftsOfTodayOverrideTheUsualHours() throws {
        let hours = LiftHours(asOf: "2026-12-23", source: "", lifts: ["lift:A1": [510, 960], "lift:B1": [540, 960]])
        let status = ResortStatus(fetched: .now, updated: nil, lifts: ["lift:A1": .init(isOpen: false, hours: nil),
                                                                      "lift:B1": .init(isOpen: true, hours: .init(opens: 540, closes: 900))], pistes: [:])
        #expect(hours.updated(with: status) == ["lift:A1": 0, "lift:B1": 900])
        #expect(hours.updated(with: nil) == ["lift:A1": 960, "lift:B1": 960])
    }
}
