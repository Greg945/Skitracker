import Foundation
import UIKit

/// Misst den Akkuverbrauch während der Aufzeichnung und mittelt ihn je Profil
/// (Anzeige in den Einstellungen). Im Simulator gibt es keinen Akkustand, dann passiert nichts.
@MainActor
final class BatteryMeter {
    private let store: PowerSettingsStore
    private var startLevel: Double?
    private var startTime: Date?
    /// Letzter Stand ohne Ladekabel.
    private var last: (level: Double, time: Date)?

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
        last = startLevel.map { ($0, .now) }
    }

    /// Einmal pro Minute: Stand merken und vorhersagen, wie lange der Akku reicht. nil beim Laden oder ohne genug Messung.
    /// Laden unterwegs (Powerbank) beendet den Messabschnitt, sonst sähe der Tag viel zu sparsam aus.
    func sample(key: String, now: Date = .now) -> BatteryOutlook? {
        guard let level else {
            if let s = startLevel, let t = startTime, let last {
                store.battery.record(key: key, from: s, to: last.level, duration: last.time.timeIntervalSince(t))
            }
            startLevel = nil
            startTime = nil
            last = nil
            return nil
        }
        if startLevel == nil || level > (last?.level ?? 1) + 0.001 { begin() }
        last = (level, now)
        guard let s = startLevel, let t = startTime else { return nil }
        return .make(level: level, used: (s - level) * 100, hours: now.timeIntervalSince(t) / 3600, learned: store.battery.entries[key], now: now)
    }

    /// Abschnitt abschließen (z. B. beim Profilwechsel) und neu beginnen.
    func split(key: String) {
        end(key: key)
        begin()
    }

    /// `key`: `BatteryStats.key(profile:plan:)` des Abschnitts.
    func end(key: String) {
        defer { startLevel = nil; startTime = nil; last = nil }
        guard let s = startLevel, let t = startTime, let e = level else { return }
        store.battery.record(key: key, from: s, to: e, duration: Date.now.timeIntervalSince(t))
    }
}
