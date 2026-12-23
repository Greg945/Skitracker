import Foundation
import Observation

/// Zeigt im Diagnose-Bildschirm, was die Sensoren (live oder Replay) liefern.
/// Bewusst einfache Rohwerte; die echte Auswertung kommt mit der TrackingEngine (Phase 1).
@Observable
final class SensorDebugModel {
    enum Mode: Hashable {
        case live
        case replay(ReplayCatalog.Item)
    }

    private(set) var isRunning = false
    private(set) var errorMessage: String?
    private(set) var replay: ReplaySensorSource?
    private(set) var sourceNames: [String] = []

    /// Werte, die die Ansicht zeigt. Wird gedrosselt aktualisiert (max. 10× pro Sekunde),
    /// damit schnelle Replays die UI nicht ausbremsen.
    struct Stats {
        var lastLocation: LocationReading?
        var lastAltitude: AltitudeReading?
        var lastActivity: ActivityReading?
        var locationCount = 0
        var altitudeCount = 0
        var activityCount = 0
        var distance: Double = 0
        var maxSpeed: Double = 0
        var ascent: Double = 0
        var descent: Double = 0
        var firstTimestamp: Date?
        /// Alle Rohwerte mit Raten (für die Entwickler-Ansicht).
        var sensors = SensorSnapshot()

        var elapsed: TimeInterval {
            guard let first = firstTimestamp, let last = lastLocation?.timestamp else { return 0 }
            return last.timeIntervalSince(first)
        }
    }

    private(set) var stats = Stats()
    @ObservationIgnored private var working = Stats()
    @ObservationIgnored private var lastPublish = Date.distantPast

    var replaySpeed: Double = 60 {
        didSet { replay?.speed = replaySpeed }
    }

    @ObservationIgnored private var hub: SensorHub?
    @ObservationIgnored private var consumer: Task<Void, Never>?
    @ObservationIgnored private var lastGoodFix: LocationReading?
    @ObservationIgnored private var altitudeAnchor: Double?

    func start(mode: Mode, environment: AppEnvironment) async {
        stop()
        reset()
        working.sensors.verticalTuning.usesBarometer = environment.settings.usesBarometer
        errorMessage = nil
        let sources: [any SensorSource]
        switch mode {
        case .live:
            sources = environment.makeLiveSources(configuration: .precise, motion: .basic)
            replay = nil
        case .replay(let item):
            do {
                let log = try await ReplayParser.load(contentsOf: item.url)
                let source = ReplaySensorSource(log: log, speed: replaySpeed)
                replay = source
                sources = [source]
            } catch {
                errorMessage = error.localizedDescription
                return
            }
        }
        sourceNames = sources.map { "\($0.name)\($0.isAvailable ? "" : " (nicht verfügbar)")" }
        let hub = SensorHub(sources: sources)
        self.hub = hub
        isRunning = true
        let stream = hub.start()
        consumer = Task { [weak self] in
            for await event in stream {
                self?.handle(event)
            }
            self?.publish()
            self?.isRunning = false
        }
    }

    func stop() {
        publish()
        consumer?.cancel()
        consumer = nil
        hub?.stop()
        hub = nil
        isRunning = false
    }

    private func reset() {
        working = Stats()
        stats = Stats()
        lastGoodFix = nil
        altitudeAnchor = nil
    }

    private func publish() {
        stats = working
        lastPublish = .now
    }

    private func handle(_ event: SensorEvent) {
        update(&working, with: event)
        if Date.now.timeIntervalSince(lastPublish) > 0.1 { publish() }
    }

    private func update(_ s: inout Stats, with event: SensorEvent) {
        s.sensors.record(event)
        switch event {
        case .location(let r):
            s.locationCount += 1
            s.lastLocation = r
            if s.firstTimestamp == nil { s.firstTimestamp = r.timestamp }
            guard r.horizontalAccuracy <= 20 else { return }   // grobe Ausreißer ignorieren
            if let prev = lastGoodFix {
                let d = GeoMath.distance(prev.coordinate, r.coordinate)
                let dt = r.timestamp.timeIntervalSince(prev.timestamp)
                if dt > 0, d / dt < 45 { s.distance += d }   // > 160 km/h = Sprung
            }
            lastGoodFix = r
            if let v = r.speed, (r.speedAccuracy ?? 9) <= 1.5 { s.maxSpeed = max(s.maxSpeed, v) }
        case .altitude(let r):
            s.altitudeCount += 1
            s.lastAltitude = r
            // Höhenmeter mit 1-m-Hysterese gegen Rauschen.
            guard let anchor = altitudeAnchor else { altitudeAnchor = r.relativeAltitude; return }
            let delta = r.relativeAltitude - anchor
            if delta >= 1 { s.ascent += delta; altitudeAnchor = r.relativeAltitude }
            if delta <= -1 { s.descent -= delta; altitudeAnchor = r.relativeAltitude }
        case .activity(let r):
            s.activityCount += 1
            s.lastActivity = r
        case .absoluteAltitude, .motion, .imu:
            break
        }
    }
}
