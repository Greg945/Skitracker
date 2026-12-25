import ActivityKit
import Foundation

/// Hält die Anzeige auf dem Sperrbildschirm aktuell, solange ein Skitag läuft. Fehlt die Erweiterung (manche
/// Signier-Programme entfernen sie) oder sind Live-Aktivitäten ausgeschaltet, läuft die App normal weiter.
/// DEVICE-VERIFY: Takt über Stunden mit gesperrtem Bildschirm (in der Mitteilungszentrale kommt alle 3 s ein Wert).
final class LiveActivityService {
    /// Danach gilt der Wert als alt (z. B. App beendet), s.
    static let staleAfter: TimeInterval = 90

    var isEnabled: () -> Bool = { true }
    private let pace = LockScreenPace()

    private var activity: ActivityKit.Activity<SkiDayActivity>?
    private var lastState: SkiDayActivity.ContentState?
    private var lastUpdate = Date.distantPast
    private var begun = Date.distantPast
    /// Gerade ersetzte Anzeige: nicht versehentlich weiterverwenden.
    private var replaced: String?

    /// Bei jedem Herzschlag der Aufzeichnung. Beginnt die Anzeige, sobald die App sichtbar ist (iOS erlaubt
    /// den Beginn nur dann).
    func update(_ state: SkiDayActivity.ContentState, start: Date, canStart: Bool, now: Date = .now) {
        guard isEnabled() else { end(); return }
        if let running = activity {
            switch running.activityState {
            // Vom Nutzer weggewischt: nicht wieder aufdrängen.
            case .dismissed: return
            // Nach 8 Stunden beendet iOS die Anzeige; neu beginnen geht nur mit offener App.
            case .ended: guard canStart else { return }; replace(running)
            default: if canStart, pace.shouldRenew(age: now.timeIntervalSince(begun)) { replace(running) }
            }
        }
        guard pace.shouldUpdate(from: lastState.map(Self.value), to: Self.value(state), elapsed: now.timeIntervalSince(lastUpdate)) else { return }
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(Self.staleAfter))
        if let activity {
            lastUpdate = now
            lastState = state
            Task { await activity.update(content) }
        } else if canStart, ActivityAuthorizationInfo().areActivitiesEnabled {
            lastUpdate = now
            lastState = state
            // Übrig von einem Neustart der App: weiterverwenden statt eine zweite zu zeigen.
            if let running = ActivityKit.Activity<SkiDayActivity>.activities.first(where: { $0.id != replaced && ($0.activityState == .active || $0.activityState == .stale) }) {
                activity = running
                begun = start
                Task { await running.update(content) }
            } else {
                activity = try? ActivityKit.Activity.request(attributes: SkiDayActivity(start: start), content: content)
                begun = now
            }
        }
    }

    private static func value(_ s: SkiDayActivity.ContentState) -> LockScreenPace.Value {
        .init(speed: s.speed, maxSpeed: s.maxSpeed, isRun: s.activity == .run, activity: s.activity.rawValue,
              rating: s.rating.map { "\($0.piste) \($0.stars ?? 0)" } ?? "")
    }

    /// Alte Anzeige weg, die nächste Meldung beginnt eine neue.
    private func replace(_ old: ActivityKit.Activity<SkiDayActivity>) {
        replaced = old.id
        activity = nil
        lastState = nil
        Task { await old.end(nil, dismissalPolicy: .immediate) }
    }

    /// Skitag beendet: sofort weg. Räumt auch Reste einer früheren App-Sitzung auf.
    func end() {
        activity = nil
        lastState = nil
        lastUpdate = .distantPast
        for old in ActivityKit.Activity<SkiDayActivity>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
