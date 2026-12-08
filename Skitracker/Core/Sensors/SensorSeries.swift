import Foundation

/// Ein Punkt einer Kurve: Zeit (s seit Messbeginn) und Wert.
nonisolated struct ChartPoint: Hashable, Sendable {
    var t: Double
    var v: Double
}

/// Laufende Statistik eines Kanals (über die ganze Messung).
nonisolated struct ChannelStats: Hashable, Sendable {
    var min = Double.infinity
    var max = -Double.infinity
    var sum = 0.0
    var count = 0

    var mean: Double? { count > 0 ? sum / Double(count) : nil }
    var range: (Double, Double)? { count > 0 ? (min, max) : nil }

    mutating func add(_ v: Double) {
        guard v.isFinite else { return }
        min = Swift.min(min, v)
        max = Swift.max(max, v)
        sum += v
        count += 1
    }
}

/// Messreihe mehrerer Kanäle für das Sensor-Labor: speichert alle Messungen (bis `capacity`),
/// liefert ausgedünnte Kurven fürs Diagramm und CSV zum Teilen. Fehlende Werte sind `nan`.
nonisolated struct SensorSeries: Sendable {
    let channelCount: Int
    /// Höchstens so viele Messungen; darüber fällt die ältere Hälfte weg (≈ 30 min bei 100 Hz).
    var capacity = 200_000

    private(set) var times: [Double] = []
    private(set) var values: [[Double]]
    private(set) var stats: [ChannelStats]
    private(set) var dropped = 0

    init(channelCount: Int, capacity: Int = 200_000) {
        self.channelCount = channelCount
        self.capacity = capacity
        values = Array(repeating: [], count: channelCount)
        stats = Array(repeating: ChannelStats(), count: channelCount)
    }

    var count: Int { times.count }
    var duration: Double { (times.last ?? 0) - (times.first ?? 0) }
    var latest: [Double] { values.map { $0.last ?? .nan } }

    /// Messungen pro Sekunde, aus den letzten bis zu 100 Messungen.
    var rate: Double? {
        let n = min(times.count, 100)
        guard n >= 2 else { return nil }
        let span = times[times.count - 1] - times[times.count - n]
        return span > 0 ? Double(n - 1) / span : nil
    }

    mutating func append(time: Double, values new: [Double]) {
        times.append(time)
        for i in 0..<channelCount {
            let v = i < new.count ? new[i] : .nan
            values[i].append(v)
            stats[i].add(v)
        }
        if times.count > capacity {
            let cut = times.count / 2
            times.removeFirst(cut)
            for i in 0..<channelCount { values[i].removeFirst(cut) }
            dropped += cut
        }
    }

    mutating func removeAll() {
        self = SensorSeries(channelCount: channelCount, capacity: capacity)
    }

    /// Die letzten `seconds` Sekunden eines Kanals, auf höchstens `maxPoints` Punkte ausgedünnt.
    /// Je Abschnitt bleiben Minimum und Maximum erhalten, damit kurze Spitzen (Stöße) sichtbar bleiben.
    func window(channel: Int, seconds: Double, maxPoints: Int = 300) -> [ChartPoint] {
        guard channel < channelCount, let end = times.last else { return [] }
        let startTime = end - seconds
        let first = firstIndex(atOrAfter: startTime)
        let n = times.count - first
        guard n > 0 else { return [] }
        let column = values[channel]
        if n <= maxPoints {
            return (first..<times.count).compactMap { i in
                column[i].isFinite ? ChartPoint(t: times[i], v: column[i]) : nil
            }
        }
        let buckets = max(1, maxPoints / 2)
        var result: [ChartPoint] = []
        result.reserveCapacity(buckets * 2)
        for b in 0..<buckets {
            let lo = first + n * b / buckets
            let hi = first + n * (b + 1) / buckets
            guard hi > lo else { continue }
            var minI = -1, maxI = -1
            for i in lo..<hi where column[i].isFinite {
                if minI < 0 || column[i] < column[minI] { minI = i }
                if maxI < 0 || column[i] > column[maxI] { maxI = i }
            }
            guard minI >= 0 else { continue }
            if minI == maxI {
                result.append(ChartPoint(t: times[minI], v: column[minI]))
            } else {
                let (a, c) = minI < maxI ? (minI, maxI) : (maxI, minI)
                result.append(ChartPoint(t: times[a], v: column[a]))
                result.append(ChartPoint(t: times[c], v: column[c]))
            }
        }
        return result
    }

    /// CSV mit Semikolon (Excel in Deutschland) und Punkt als Dezimaltrennzeichen.
    func csv(channels: [LabChannel], startDate: Date) -> String {
        var lines: [String] = []
        lines.reserveCapacity(times.count + 2)
        lines.append("# Skitracker Sensor-Labor, Start " + ISO8601DateFormatter().string(from: startDate))
        lines.append((["Zeit (s)"] + channels.prefix(channelCount).map { "\($0.name) (\($0.unit))" })
            .joined(separator: ";"))
        for i in times.indices {
            var row = [String(format: "%.4f", times[i])]
            for c in 0..<channelCount {
                let v = values[c][i]
                row.append(v.isFinite ? String(format: "%.\(c < channels.count ? max(channels[c].digits, 3) : 4)f", v) : "")
            }
            lines.append(row.joined(separator: ";"))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func firstIndex(atOrAfter t: Double) -> Int {
        var lo = 0, hi = times.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] < t { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }
}
