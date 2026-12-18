import Foundation
import Observation

/// Gespeicherte Einstellungen für Akku, Auto-Pause, Auto-Start/-Stopp und der gemessene Verbrauch.
@Observable
final class PowerSettingsStore {
    @ObservationIgnored private let defaults: UserDefaults
    static let powerKey = "powerSettings"
    static let automationKey = "automationSettings"
    static let batteryKey = "batteryStats"

    var power: PowerSettings { didSet { save(power, Self.powerKey) } }
    var automation: AutomationSettings { didSet { save(automation, Self.automationKey) } }
    var battery: BatteryStats { didSet { save(battery, Self.batteryKey) } }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        power = Self.load(defaults, Self.powerKey) ?? .standard
        automation = Self.load(defaults, Self.automationKey) ?? .standard
        battery = Self.load(defaults, Self.batteryKey) ?? BatteryStats()
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ defaults: UserDefaults, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
