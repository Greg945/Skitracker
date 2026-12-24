import Foundation
import Observation
import UserNotifications

/// „Spätestens 15:20 los“: rechnet aus Netz, Betriebszeiten und Können, bis wann der Heimweg noch klappt.
/// Rechnet ohne Netz mit den üblichen Zeiten; ein frischer Stand von heute geht vor.
@Observable
final class WayHomeService {
    struct Info: Hashable {
        /// Späteste Abfahrt.
        var latest: Date
        var base: WayHome.Base
        /// Der Lift, der knapp wird; nil = man kommt ohne Lift ins Tal.
        var lift: String?
        /// Zeiten vom heutigen Stand (sonst aus dem Paket).
        var isLive: Bool

        func remaining(at now: Date) -> TimeInterval { latest.timeIntervalSince(now) }
    }

    private(set) var info: Info?
    /// Es gibt heute keinen Weg mehr mit Lift und Ski (nur wenn der Standort im Gebiet liegt).
    private(set) var isStranded = false
    /// Mit dem gewählten Können geht es nicht mehr, über schwarze Pisten oder Skirouten schon.
    private(set) var needsHarderPistes = false
    /// So nah an einer Talstation ist man schon zu Hause, m.
    static let homeRadius = 500.0

    var base: WayHome.Base { didSet { defaults.set(base.rawValue, forKey: "homeBase"); reset() } }
    /// Mitteilung, wenn es während der Aufzeichnung knapp wird.
    var remind: Bool { didSet { defaults.set(remind, forKey: "homeReminder") } }

    /// So viel vorher kommt die Mitteilung, s.
    static let reminderLead: TimeInterval = 30 * 60
    /// So lange nach der spätesten Zeit lohnt es sich noch, sofort loszufahren (Reserve von zwei Liften), s.
    static let lateLimit: TimeInterval = 20 * 60
    static let notificationID = "wayhome.reminder"
    static let updateInterval: TimeInterval = 60

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var model: WayHome?
    @ObservationIgnored private var modelKey: Key?
    @ObservationIgnored private var lastUpdate = Date.distantPast
    @ObservationIgnored private var updating = false
    @ObservationIgnored private var remindedOn: Date?

    private struct Key: Hashable {
        var base: WayHome.Base
        var ability: SkiNetwork.Ability
        var statusTime: Date?
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        base = defaults.string(forKey: "homeBase").flatMap(WayHome.Base.init(rawValue:)) ?? .ischgl
        remind = defaults.object(forKey: "homeReminder") as? Bool ?? true
    }

    private func reset() {
        model = nil; modelKey = nil; clear()
        lastUpdate = .distantPast
    }

    private func clear() {
        if info != nil { info = nil }
        if isStranded { isStranded = false }
        if needsHarderPistes { needsHarderPistes = false }
    }

    /// Neu rechnen, höchstens einmal pro Minute. `location` nil = kein Standort im Gebiet.
    func update(location: GeoPoint?, resort: Resort, network: SkiNetwork?, ability: SkiNetwork.Ability,
                status: ResortStatus?, hours: LiftHours?, now: Date = .now, recording: Bool) async {
        guard let network, let hours, !updating, abs(now.timeIntervalSince(lastUpdate)) >= Self.updateInterval else { return }
        guard let location, resort.manifest.contains(location),
              !WayHome.valleyStations(base, resort).contains(where: { GeoMath.distance($0, location) < Self.homeRadius }) else { clear(); return }
        updating = true
        defer { updating = false }
        lastUpdate = now
        let live = status.flatMap { SunService.calendar.isDate($0.asOf, inSameDayAs: now) ? $0 : nil }
        let key = Key(base: base, ability: ability, statusTime: live?.fetched)
        if modelKey != key || model == nil {
            let base = base
            let closing = hours.updated(with: live), closed = live?.closedGroups ?? []
            model = await Task.detached(priority: .utility) {
                WayHome(network: network, resort: resort, base: base, closing: closing, closedPistes: closed, ability: ability)
            }.value
            modelKey = key
        }
        let midnight = SunService.calendar.startOfDay(for: now)
        guard let model, model.isOnNetwork(location) else { clear(); return }
        guard let answer = model.latestDeparture(from: location) else {
            var harder = false
            if ability != .expert {
                let base = base
                let closing = hours.updated(with: live), closed = live?.closedGroups ?? []
                harder = await Task.detached(priority: .utility) {
                    WayHome(network: network, resort: resort, base: base, closing: closing, closedPistes: closed, ability: .expert)
                        .latestDeparture(from: location) != nil
                }.value
            }
            info = nil; isStranded = true; needsHarderPistes = harder
            return
        }
        isStranded = false; needsHarderPistes = false
        let new = Info(latest: midnight.addingTimeInterval(answer.latest), base: base,
                       lift: answer.criticalLift.map(resort.title(forGroup:)), isLive: live != nil)
        if new != info { info = new }
        if recording { remindIfNeeded(new, now: now) }
    }

    /// Grenzen für eine Runde, die jetzt beginnt. nil ohne Standort im Gebiet: Dann wird für einen anderen Tag geplant.
    func tourLimits(hours: LiftHours?, status: ResortStatus?, now: Date = .now) -> PisteTour.Limits? {
        guard info != nil || isStranded, let model, let hours else { return nil }
        let live = status.flatMap { SunService.calendar.isDate($0.asOf, inSameDayAs: now) ? $0 : nil }
        return .init(start: now.timeIntervalSince(SunService.calendar.startOfDay(for: now)), closing: hours.updated(with: live), home: model)
    }

    /// Text der Mitteilung, nil = (noch) keine. Auch kurz nach der spätesten Zeit: Sie enthält eine Reserve, und wer eben erst auf die
    /// andere Bergseite gefahren ist, hatte noch keine Warnung.
    static func reminder(_ info: Info, now: Date) -> String? {
        guard let lift = info.lift else { return nil }
        let left = info.remaining(at: now)
        guard left <= reminderLead, left > -lateLimit else { return nil }
        return left > 0
            ? String(localized: "Fahr spätestens um \(SunText.time(info.latest)) Uhr los, sonst wird \(lift) knapp für den Weg nach \(info.base.title).")
            : String(localized: "Fahr jetzt gleich los: \(lift) ist für den Weg nach \(info.base.title) schon knapp.")
    }

    private func remindIfNeeded(_ info: Info, now: Date) {
        guard remind, let text = Self.reminder(info, now: now) else { return }
        if let last = remindedOn, SunService.calendar.isDate(last, inSameDayAs: now) { return }
        remindedOn = now
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Zeit für den Heimweg")
        content.body = text
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.notificationID, content: content, trigger: nil)) }
    }
}

extension RouteTimetable {
    /// Ab jetzt, mit den heutigen Betriebszeiten. nil am Abend und in der Nacht: Dann plant man für einen anderen Tag.
    init?(route: SkiRoute, along: Double = 0, goalKey: String?, at now: Date, hours: LiftHours?, status: ResortStatus?) {
        let seconds = now.timeIntervalSince(SunService.calendar.startOfDay(for: now))
        guard Self.skiingHours.contains(seconds) else { return nil }
        let live = status.flatMap { SunService.calendar.isDate($0.asOf, inSameDayAs: now) ? $0 : nil }
        self.init(route: route, along: along, goalKey: goalKey, now: seconds, closing: hours?.updated(with: live) ?? [:])
    }
}
