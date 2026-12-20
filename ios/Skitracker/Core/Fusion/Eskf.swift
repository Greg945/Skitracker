import Foundation
import simd

/// Error-State-Kalman-Filter (INS/GNSS lose gekoppelt) mit 16 Fehlerzuständen (FUSION_PLAN 5.3):
/// δp(3), δv(3), δθ(3, lokal im Gerätesystem), δb_a(3), δb_g(3), δb_baro(1).
/// Nominal: p, v (ENU), R (Gerät → ENU), b_a, b_g, b_baro. Nach `Tools/reference_pipeline/skitrack/eskf.py`.
nonisolated struct Eskf: Sendable {
    typealias V = SIMD3<Double>
    static let n = 16
    static let chi2: [Int: Double] = [1: 10.828, 2: 13.816, 3: 16.266]

    var p = V.zero
    var v = V.zero
    var R = SO3.identity
    var ba = V.zero
    var bg = V.zero
    var bb = 0.0
    var P = Matrix.identity(Eskf.n)

    let gravity: V
    let tuning: FusionTuning

    init(gravity g: Double, tuning: FusionTuning) {
        gravity = V(0, 0, -g)
        self.tuning = tuning
    }

    /// Ein IMU-Schritt mit vorintegrierten Inkrementen (Gerätesystem am Anfang des Schritts):
    /// Drehvektor `dtheta`, Geschwindigkeits- und Weginkrement aus der spezifischen Kraft.
    /// Gibt die Übergangsmatrix F zurück (für die Glättung).
    @discardableResult
    mutating func predict(dtheta: V, dv: V, dp: V, dt: Double) -> Matrix {
        let dth = dtheta - bg * dt
        let dvb = dv - ba * dt
        let dpb = dp - 0.5 * ba * dt * dt
        let R0 = R
        p = p + v * dt + R0 * dpb + 0.5 * gravity * dt * dt
        v = v + R0 * dvb + gravity * dt
        let dR = SO3.exp(dth)
        R = R0 * dR

        var F = Matrix.identity(Eskf.n)
        Self.set(&F, 0, 3, SO3.identity * dt)
        Self.set(&F, 0, 6, -(R0 * SO3.skew(dpb)))
        Self.set(&F, 0, 9, R0 * (-0.5 * dt * dt))
        Self.set(&F, 3, 6, -(R0 * SO3.skew(dvb)))
        Self.set(&F, 3, 9, R0 * (-dt))
        Self.set(&F, 6, 6, dR.transpose)
        Self.set(&F, 6, 12, SO3.identity * (-dt))
        let t = tuning
        var q = [Double](repeating: 0, count: Eskf.n)
        for i in 3..<6 { q[i] = t.accNoise * t.accNoise * dt }
        for i in 6..<9 { q[i] = t.gyroNoise * t.gyroNoise * dt }
        for i in 9..<12 { q[i] = t.accBiasWalk * t.accBiasWalk * dt }
        for i in 12..<15 { q[i] = t.gyroBiasWalk * t.gyroBiasWalk * dt }
        q[15] = t.baroBiasWalk * t.baroBiasWalk * dt
        var newP = F * P * F.transposed
        for i in 0..<Eskf.n { newP[i, i] += q[i] }
        P = newP
        return F
    }

    struct UpdateResult {
        /// Angewandte Korrektur (nil = abgelehnt)
        var dx: [Double]?
        /// normierte Innovation (NIS)
        var nis: Double
        var logDetS: Double
    }

    /// Kalman-Update mit Joseph-Form. `gate`: χ²-Prüfung (99,9 %).
    mutating func update(innovation y: [Double], H: Matrix, noise Rm: Matrix, gate: Bool) -> UpdateResult {
        let PHt = P * H.transposed
        let S = H * PHt + Rm
        guard let Sinv = S.inverse else { return UpdateResult(dx: nil, nis: .infinity, logDetS: 0) }
        let Sy = Sinv.times(y)
        let nis = zip(y, Sy).reduce(0) { $0 + $1.0 * $1.1 }
        let logDet = Foundation.log(max(S.determinant, 1e-300))
        if gate, nis > (Self.chi2[y.count] ?? .infinity) { return UpdateResult(dx: nil, nis: nis, logDetS: logDet) }
        let K = PHt * Sinv
        let dx = K.times(y)
        let IKH = Matrix.identity(Eskf.n) - K * H
        P = (IKH * P * IKH.transposed + K * Rm * K.transposed).symmetrized
        inject(dx)
        return UpdateResult(dx: dx, nis: nis, logDetS: logDet)
    }

    /// Fehler in den Nominalzustand übernehmen (Fehlerzustand danach null).
    mutating func inject(_ dx: [Double]) {
        p += V(dx[0], dx[1], dx[2])
        v += V(dx[3], dx[4], dx[5])
        R = R * SO3.exp(V(dx[6], dx[7], dx[8]))
        ba += V(dx[9], dx[10], dx[11])
        bg += V(dx[12], dx[13], dx[14])
        bb += dx[15]
    }

    static func set(_ m: inout Matrix, _ r: Int, _ c: Int, _ b: simd_double3x3) {
        for i in 0..<3 { for j in 0..<3 { m[r + i, c + j] = b[j, i] } }
    }

    // MARK: Messmodelle

    static let hPosition: Matrix = {
        var h = Matrix(rows: 3, cols: n)
        for i in 0..<3 { h[i, i] = 1 }
        return h
    }()

    static let hVelocity2D: Matrix = {
        var h = Matrix(rows: 2, cols: n)
        h[0, 3] = 1; h[1, 4] = 1
        return h
    }()

    static let hVelocity3D: Matrix = {
        var h = Matrix(rows: 3, cols: n)
        for i in 0..<3 { h[i, 3 + i] = 1 }
        return h
    }()

    static let hGyroBias: Matrix = {
        var h = Matrix(rows: 3, cols: n)
        for i in 0..<3 { h[i, 12 + i] = 1 }
        return h
    }()

    /// Höhe allein (Geländemodell): U
    static let hHeight: Matrix = {
        var h = Matrix(rows: 1, cols: n)
        h[0, 2] = 1
        return h
    }()

    /// Barometer: h_rel = U − b_baro
    static let hBaro: Matrix = {
        var h = Matrix(rows: 1, cols: n)
        h[0, 2] = 1; h[0, 15] = -1
        return h
    }()
}
