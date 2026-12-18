import Foundation

/// Führt mehrere Sensorquellen zu einem Ereignisstrom zusammen.
/// Neue Sensoren werden einfach als weitere Quelle übergeben.
final class SensorHub {
    let sources: [any SensorSource]
    private var tasks: [Task<Void, Never>] = []
    private var continuation: AsyncStream<SensorEvent>.Continuation?
    private var generation = 0

    init(sources: [any SensorSource]) {
        self.sources = sources
    }

    var isRunning: Bool { continuation != nil }

    /// Startet alle verfügbaren Quellen. Der Strom endet, wenn alle Quellen fertig sind
    /// oder `stop()` gerufen wird.
    func start() -> AsyncStream<SensorEvent> {
        stop()
        let (stream, continuation) = AsyncStream<SensorEvent>.makeStream(
            bufferingPolicy: .bufferingNewest(20_000))
        self.continuation = continuation
        generation += 1
        let myGeneration = generation

        var sourceTasks: [Task<Void, Never>] = []
        for source in sources where source.isAvailable {
            let events = source.events()
            sourceTasks.append(Task {
                for await event in events {
                    continuation.yield(event)
                }
            })
        }
        tasks = sourceTasks
        tasks.append(Task { [weak self] in
            for task in sourceTasks { await task.value }
            continuation.finish()
            if let self, self.generation == myGeneration { self.continuation = nil }
        })
        return stream
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks.removeAll()
        sources.forEach { $0.stop() }
        continuation?.finish()
        continuation = nil
    }
}
