import Foundation
import simd

/// Unterschied zweier Fusionen derselben Abfahrt, z. B. Variante A (Apple-Lage) gegen B (Gyroskop)
/// (FUSION_PLAN 10, Nacharbeit 3). Verglichen werden Messungen zur selben Zeit (± 20 ms).
nonisolated struct FusionComparison: Hashable, Sendable {
    /// verglichene Messungen
    var count: Int
    /// horizontaler Abstand der Bahnen, m
    var horizontalMedian: Double
    var horizontalRMS: Double
    var horizontalMax: Double
    /// senkrechter Abstand, m (Betrag, Maximum)
    var verticalMax: Double
    /// Unterschied des horizontalen Tempos, m/s (RMS)
    var speedRMS: Double
    /// Unterschied der Neigung (Winkel zwischen den Schwerkraftrichtungen im Gerät), Grad
    var tiltMedian: Double
    var tiltMax: Double
    /// Unterschied der Gier (Fahrtrichtung des Geräts), Grad
    var yawMedian: Double
    var yawMax: Double

    init?(_ a: FusedRun, _ b: FusedRun) {
        var h: [Double] = [], v: [Double] = [], speed: [Double] = [], tilt: [Double] = [], yaw: [Double] = []
        let shift = b.startDate.timeIntervalSince(a.startDate)
        let sameFrame = a.frame == b.frame
        var j = 0
        for s in a.samples {
            let t = s.t - shift                     // Zeit im System von b
            while j + 1 < b.samples.count, abs(b.samples[j + 1].t - t) <= abs(b.samples[j].t - t) { j += 1 }
            guard j < b.samples.count, abs(b.samples[j].t - t) <= 0.02 else { continue }
            let o = b.samples[j]
            // b im System von a
            var e = o.east, n = o.north, u = o.up
            if !sameFrame {
                let c = b.coordinate(of: o)
                let enu = a.frame.enu(latitude: c.latitude, longitude: c.longitude, altitude: c.altitude)
                e = enu.e; n = enu.n; u = enu.u
            }
            let de: Double = s.east - e, dn: Double = s.north - n
            h.append((de * de + dn * dn).squareRoot())
            v.append(abs(s.up - u))
            speed.append(abs(s.horizontalSpeed - o.horizontalSpeed))
            let ra = SO3.matrix(s.attitude), rb = SO3.matrix(o.attitude)
            let down = SIMD3<Double>(0, 0, -1)
            let ga = ra.transpose * down, gb = rb.transpose * down
            tilt.append(acos(min(max(simd_dot(ga, gb), -1), 1)) * 180 / .pi)
            var dy = abs(SO3.euler(ra).yaw - SO3.euler(rb).yaw) * 180 / .pi
            dy = dy.truncatingRemainder(dividingBy: 360)
            yaw.append(dy > 180 ? 360 - dy : dy)
        }
        guard !h.isEmpty else { return nil }
        func median(_ x: [Double]) -> Double { x.sorted()[x.count / 2] }
        func rms(_ x: [Double]) -> Double { (x.reduce(0) { $0 + $1 * $1 } / Double(x.count)).squareRoot() }
        count = h.count
        horizontalMedian = median(h)
        horizontalRMS = rms(h)
        horizontalMax = h.max() ?? 0
        verticalMax = v.max() ?? 0
        speedRMS = rms(speed)
        tiltMedian = median(tilt)
        tiltMax = tilt.max() ?? 0
        yawMedian = median(yaw)
        yawMax = yaw.max() ?? 0
    }
}
