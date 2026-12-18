import Foundation
import Observation

/// Spielt eine Replay-Datei als Sensorquelle ab. Die Zeitstempel bleiben die originalen
/// (Startdatum + Offset), nur das Abspieltempo lässt sich beschleunigen.
@Observable
final class ReplaySensorSource: SensorSource, LocationConfigurable {
    let log: ReplayLog
    /// Abspieltempo: 1 = Echtzeit, 60 = eine Minute pro Sekunde, `.infinity` = sofort.
    var speed: Double
    private(set) var currentOffset: TimeInterval = 0
    private(set) var isPlaying = false
    /// Wird von der `PowerPolicy` gesetzt. Das Replay liefert trotzdem alle Punkte (die Aufnahme ist
    /// fest); die Änderungen werden nur protokolliert, damit Tests und Diagnose sie prüfen können.
    var configuration: LocationConfiguration = .balanced {
        didSet { if configuration != oldValue { configurationLog.append((currentOffset, configuration)) } }
    }
    @ObservationIgnored private(set) var configurationLog: [(offset: TimeInterval, configuration: LocationConfiguration)] = []

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(log: ReplayLog, speed: Double = 60) {
        self.log = log
        self.speed = speed
    }

    var name: String { "Replay: \(log.header.name)" }
    var isAvailable: Bool { !log.entries.isEmpty }
    var progress: Double { log.duration > 0 ? min(1, currentOffset / log.duration) : 0 }
    var currentTruth: SegmentKind? { log.truthKind(at: currentOffset) }

    func events() -> AsyncStream<SensorEvent> {
        stop()
        let (stream, continuation) = AsyncStream<SensorEvent>.makeStream(bufferingPolicy: .unbounded)
        let entries = log.entries
        isPlaying = true
        currentOffset = 0
        task = Task { [weak self] in
            // Zeitplan gegen eine feste Uhr statt einzelner Pausen: so summieren sich
            // Verzögerungen nicht auf, und 300× ist wirklich 300×.
            let clock = ContinuousClock()
            var anchorTime = clock.now
            var anchorOffset = entries.first?.offset ?? 0
            var anchorSpeed = self?.speed ?? .infinity
            var lastProgressUpdate = clock.now
            for entry in entries {
                if Task.isCancelled { break }
                let speed = self?.speed ?? .infinity
                if speed != anchorSpeed {   // Tempo geändert: ab hier neu verankern
                    anchorTime = clock.now
                    anchorOffset = entry.offset
                    anchorSpeed = speed
                }
                if speed.isFinite, speed > 0 {
                    let due = anchorTime + .seconds((entry.offset - anchorOffset) / speed)
                    if due > clock.now {
                        try? await Task.sleep(until: due, clock: clock)
                        if Task.isCancelled { break }
                    }
                }
                continuation.yield(entry.event)
                // Fortschritt nur ~10× pro Sekunde veröffentlichen, sonst rendert die UI
                // bei schnellen Replays bei jedem Ereignis neu und bremst alles aus.
                if clock.now - lastProgressUpdate > .milliseconds(100) {
                    lastProgressUpdate = clock.now
                    self?.currentOffset = entry.offset
                }
            }
            self?.currentOffset = entries.last?.offset ?? 0
            self?.isPlaying = false
            continuation.finish()
        }
        generation += 1
        let current = generation
        continuation.onTermination = { _ in
            Task { @MainActor in if self.generation == current { self.task?.cancel() } }
        }
        return stream
    }

    func stop() {
        task?.cancel()
        task = nil
        isPlaying = false
    }
}
