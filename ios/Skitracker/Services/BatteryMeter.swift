import Foundation
import UIKit

/// Misst den Akkuverbrauch während der Aufzeichnung und mittelt ihn je Profil
/// (Anzeige in den Einstellungen). Im Simulator gibt es keinen Akkustand, dann passiert nichts.
@MainActor
final class BatteryMeter {
    private let store: PowerSettingsStore
    private var startLevel: Double?
    private var startTime: Date?

    init(store: PowerSettingsStore) { self.store = store }

    private var level: Double? {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let l = Double(UIDevice.current.batteryLevel)
        // Beim Laden nicht messen.
        guard l >= 0, UIDevice.current.batteryState == .unplugged else { return nil }
        return l
    }

    func begin() {
        startLevel = level
        startTime = .now
    }

    /// Abschnitt abschließen (z. B. beim Profilwechsel) und neu beginnen.
    func split(key: String) {
        end(key: key)
        begin()
    }

    /// `key`: `BatteryStats.key(profile:plan:)` des Abschnitts.
    func end(key: String) {
        defer { startLevel = nil; startTime = nil }
        guard let s = startLevel, let t = startTime, let e = level else { return }
        store.battery.record(key: key, from: s, to: e, duration: Date.now.timeIntervalSince(t))
    }
}
