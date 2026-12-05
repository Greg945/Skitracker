import Foundation
import Observation

/// Steckt die Abhängigkeiten der App zusammen. Features bekommen alles über diese Umgebung,
/// nie über direkte Initialisierung von Infrastruktur. So lassen sich Live, Replay und
/// Preview austauschen, ohne Features zu ändern.
@Observable
final class AppEnvironment {
    let permissions: PermissionsService
    let replayCatalog: ReplayCatalog

    init(permissions: PermissionsService = PermissionsService(),
         replayCatalog: ReplayCatalog = ReplayCatalog()) {
        self.permissions = permissions
        self.replayCatalog = replayCatalog
    }

    /// Echte iPhone-Sensoren.
    func makeLiveSources(configuration: LocationConfiguration = .balanced) -> [any SensorSource] {
        [LiveLocationSource(configuration: configuration), LiveAltitudeSource(), LiveActivitySource()]
    }

    static let live = AppEnvironment()
    static let preview = AppEnvironment()
}
