import Foundation
import Observation
import SwiftData

/// Deine besten Zeiten je Piste für den Vergleich mit Freunden. Die Trackpunkte eines Tages werden dafür nur einmal gelesen, das Ergebnis
/// liegt je Tag in einer Datei. Sie ist nur ein Zwischenspeicher und steht in keinem Backup.
@Observable
final class PisteTimeStore {
    private struct Day: Codable {
        var stamp: String
        var times: [String: PisteTime]
    }

    private(set) var times: [String: PisteTime] = [:]
    /// Zeiten des Beispielfreunds, einmal gerechnet.
    private(set) var demo: [String: PisteTime] = [:]
    @ObservationIgnored private var days: [String: Day] = [:]
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var isRunning = false
    /// Erhöhen, wenn sich Messstellen oder Regeln ändern.
    private static let version = 1

    init(directory: URL?) {
        file = directory?.appendingPathComponent("piste-times.json")
        days = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Day].self, from: $0) } ?? [:]
        times = PisteTime.merge(days.values.map(\.times))
    }

    /// Rechnet neue und geänderte Tage nach, neben dem Hauptthread. Gibt zurück, ob sich eine Bestzeit geändert hat.
    func refresh(repository: DayRepository, resort: Resort) async -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        defer { isRunning = false }
        var new: [String: Day] = [:], changed = false
        for day in (try? repository.allDays()) ?? [] {
            guard day.modelContext != nil, !day.isActive, day.mode == .ski, (day.resortID ?? resort.id) == resort.id else { continue }
            let id = day.id.uuidString
            let stamp = "\(Self.version)|\(day.segmentsVersion)|\(day.pointCount)|\(day.editsData?.base64EncodedString() ?? "")"
            if let known = days[id], known.stamp == stamp { new[id] = known; continue }
            let track = await repository.track(of: day)
            let found = await Task.detached(priority: .utility) {
                var course = PisteTime.Course(resort: resort)
                return course.times(segments: track.segments, points: track.points)
            }.value
            new[id] = Day(stamp: stamp, times: found)
            changed = true
        }
        guard changed || new.count != days.count else { return false }
        days = new
        if let file { try? JSONEncoder().encode(days).write(to: file, options: .atomic) }
        let best = PisteTime.merge(days.values.map(\.times))
        guard best != times else { return false }
        times = best
        return true
    }

    func prepareDemo(resort: Resort) async {
        guard demo.isEmpty else { return }
        demo = await Task.detached(priority: .utility) {
            var course = PisteTime.Course(resort: resort)
            return DemoFriend.times(course: &course)
        }.value
    }
}
