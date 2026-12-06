import Foundation
import Observation
import SwiftData

/// Steckt die Abhängigkeiten der App zusammen. Features bekommen alles über diese Umgebung,
/// nie über direkte Initialisierung von Infrastruktur. So lassen sich Live, Replay und
/// Preview austauschen, ohne Features zu ändern.
@Observable
final class AppEnvironment {
    let permissions: PermissionsService
    let replayCatalog: ReplayCatalog
    let modelContainer: ModelContainer
    let repository: DayRepository
    let backup: BackupService
    @ObservationIgnored private(set) var tracking: TrackingService!
    let settings: TrackingSourceSettings
    /// Akku-Profil, Auto-Pause, Auto-Start/-Stopp, gemessener Verbrauch.
    let power: PowerSettingsStore
    @ObservationIgnored private(set) var autoStart: AutoStartService!
    /// Ablauf der kostenlosen Signatur (7 Tage): Warnung und Erinnerung.
    let signature: SignatureService
    /// Wetter am Skigebiet (Tal und Berg), zwischengespeichert.
    let weather: WeatherService
    /// Gesetzt, wenn die Datenbank nicht geöffnet werden konnte.
    let storageError: String?
    /// Mitgelieferte Skigebiete (Pisten, Lifte, Karte).
    let resorts: [Resort]
    let resortError: String?

    init(inMemory: Bool = false,
         permissions: PermissionsService = PermissionsService(),
         replayCatalog: ReplayCatalog = ReplayCatalog(),
         defaults: UserDefaults = .standard) {
        self.permissions = permissions
        self.replayCatalog = replayCatalog
        do {
            modelContainer = try PersistenceController.makeContainer(inMemory: inMemory)
            storageError = nil
        } catch {
            // Speicher kaputt: nicht abstürzen, aber deutlich anzeigen (nichts wird gespeichert).
            modelContainer = try! PersistenceController.makeContainer(inMemory: true)
            storageError = error.localizedDescription
        }
        repository = DayRepository(container: modelContainer)
        let loader = ResortLoader()
        var loaded: [Resort] = []
        var resortError: String?
        for id in loader.availableIDs() {
            do { loaded.append(try loader.load(id)) } catch { resortError = error.localizedDescription }
        }
        resorts = loaded
        self.resortError = resortError
        repository.analyzer.resortFor = { points in
            guard !points.isEmpty else { return nil }
            let mid = points[points.count / 2].coordinate
            return loaded.first { $0.manifest.contains(mid) }
        }
        backup = BackupService(repository: repository)
        signature = SignatureService()
        weather = WeatherService(points: loaded.first.flatMap(WeatherPoints.init(resort:)))
        settings = TrackingSourceSettings(defaults: defaults)
        power = PowerSettingsStore(defaults: inMemory ? Self.testDefaults() : defaults)
        tracking = TrackingService(repository: repository) { [unowned self] in
            try await self.makeTrackingSources()
        }
        let power = self.power
        tracking.powerSettings = { power.power }
        tracking.automationSettings = { power.automation }
        let region = loaded.first.flatMap { ResortRegion.around($0.manifest) }
        tracking.resortRegion = region
        tracking.battery = BatteryMeter(store: power)
        tracking.fallDetector = FallDetector(resort: loaded.first)
        tracking.onFall = { alert in FallNotifier.notify(alert) }
        if ProcessInfo.processInfo.arguments.contains("-simulateFall") {   // UI-Test
            tracking.fallAlert = .init(time: .now, coordinate: GeoPoint(latitude: 46.9705, longitude: 10.2915), speedBefore: 13.4)
        }
        autoStart = AutoStartService(tracking: tracking, settings: power, region: region)
    }

    /// Im Test (UI-Tests, Vorschau) eigene, leere Einstellungen, damit nichts vom Gerät hineinspielt.
    private static func testDefaults() -> UserDefaults {
        let name = "skitracker.tests"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    /// Beim App-Start (auch im Hintergrund nach einem Standort-Neustart durch iOS): laufenden Tag
    /// fortsetzen und den Auto-Start wieder einrichten.
    func launch() async {
        await tracking.restoreIfNeeded()
        await autoStart.refresh()
        await signature.scheduleReminder()
    }

    /// Das Skigebiet für Karte und Statistik (vorerst nur Ischgl).
    var defaultResort: Resort? { resorts.first }

    func resort(id: String?) -> Resort? {
        id.flatMap { id in resorts.first { $0.id == id } }
    }

    /// Echte iPhone-Sensoren.
    func makeLiveSources(configuration: LocationConfiguration = .balanced) -> [any SensorSource] {
        [LiveLocationSource(configuration: configuration), LiveAltitudeSource(), LiveActivitySource()]
    }

    /// Quellen für die Aufzeichnung laut Einstellung (live oder Replay zum Ausprobieren).
    func makeTrackingSources() async throws -> [any SensorSource] {
        guard let name = settings.replayFileName,
              let item = replayCatalog.items().first(where: { $0.url.lastPathComponent == name }) else {
            return makeLiveSources(configuration: PowerPolicy.configuration(for: .moving, settings: power.power))
        }
        let log = try await ReplayParser.load(contentsOf: item.url)
        return [ReplaySensorSource(log: log, speed: settings.replaySpeed)]
    }

    /// Für UI-Tests: Start mit `-uiTesting YES` nutzt einen leeren Speicher im Arbeitsspeicher.
    static let live = AppEnvironment(
        inMemory: ProcessInfo.processInfo.arguments.contains("-uiTesting"))
    static let preview = AppEnvironment(inMemory: true)
}

/// Woher die Aufzeichnung ihre Daten bekommt. Standard: echte Sensoren.
/// Ein Replay ist nützlich im Simulator und um die App ohne Skitag auszuprobieren.
@Observable
final class TrackingSourceSettings {
    @ObservationIgnored private let defaults: UserDefaults
    static let replayKey = "trackingReplay"
    static let speedKey = "trackingReplaySpeed"

    /// Dateiname eines Replays oder nil für Live-Sensoren.
    var replayFileName: String? {
        didSet { defaults.set(replayFileName, forKey: Self.replayKey) }
    }
    /// Abspieltempo; 0 bedeutet „sofort“.
    var replaySpeed: Double {
        didSet { defaults.set(replaySpeed, forKey: Self.speedKey) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        replayFileName = defaults.string(forKey: Self.replayKey).flatMap { $0.isEmpty ? nil : $0 }
        replaySpeed = defaults.object(forKey: Self.speedKey) != nil ? defaults.double(forKey: Self.speedKey) : 60
    }
}
