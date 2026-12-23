import ActivityKit
import Foundation

/// Hält die Anzeige auf dem Sperrbildschirm aktuell, solange ein Skitag läuft. Fehlt die Erweiterung (manche
/// Signier-Programme entfernen sie) oder sind Live-Aktivitäten ausgeschaltet, läuft die App normal weiter.
/// DEVICE-VERIFY: wie oft iOS die Anzeige im Hintergrund wirklich erneuert.
final class LiveActivityService {
    /// Höchstens so oft aktualisieren, s. Etwas kürzer als der Herzschlag der Aufzeichnung (3 s), sonst fiele
    /// durch kleine Schwankungen jeder zweite Wert aus.
    static let updateInterval: TimeInterval = 2
    /// Danach gilt der Wert als alt (z. B. App beendet), s.
    static let staleAfter: TimeInterval = 90

    var isEnabled: () -> Bool = { true }

    private var activity: ActivityKit.Activity<SkiDayActivity>?
    private var lastState: SkiDayActivity.ContentState?
    private var lastUpdate = Date.distantPast

    /// Bei jedem Herzschlag der Aufzeichnung. Beginnt die Anzeige, sobald die App sichtbar ist (iOS erlaubt
    /// den Beginn nur dann).
    func update(_ state: SkiDayActivity.ContentState, start: Date, canStart: Bool, now: Date = .now) {
        guard isEnabled() else { end(); return }
        guard now.timeIntervalSince(lastUpdate) >= Self.updateInterval else { return }
        // Vom Nutzer weggewischt: nicht wieder aufdrängen.
        if let activity, activity.activityState != .active, activity.activityState != .stale { return }
        let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(Self.staleAfter))
        if let activity {
            // Unverändert nur ab und zu auffrischen, damit der Wert nicht als alt gilt.
            guard state != lastState || now.timeIntervalSince(lastUpdate) > Self.staleAfter / 2 else { return }
            lastUpdate = now
            lastState = state
            Task { await activity.update(content) }
        } else if canStart, ActivityAuthorizationInfo().areActivitiesEnabled {
            lastUpdate = now
            lastState = state
            // Übrig von einem Neustart der App: weiterverwenden statt eine zweite zu zeigen.
            if let running = ActivityKit.Activity<SkiDayActivity>.activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
                activity = running
                Task { await running.update(content) }
            } else {
                activity = try? ActivityKit.Activity.request(attributes: SkiDayActivity(start: start), content: content)
            }
        }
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
