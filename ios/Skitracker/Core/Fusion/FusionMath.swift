import Accelerate
import Foundation
import simd

/// Rechenhilfen der Fusion: Rotationen (SO(3)) mit simd und kleine dichte Matrizen mit Accelerate.
/// Beides ist Teil von iOS (keine Fremdabhängigkeit, FUSION_PLAN 8).
nonisolated enum SO3 {
    typealias V = SIMD3<Double>
    typealias M = simd_double3x3

    static let identity = M(diagonal: V(1, 1, 1))

    /// Kreuzprodukt-Matrix [v]×.
    static func skew(_ v: V) -> M {
        M(rows: [V(0, -v.z, v.y), V(v.z, 0, -v.x), V(-v.y, v.x, 0)])
    }

    static func exp(_ phi: V) -> M {
        let th2 = simd_length_squared(phi)
        let K = skew(phi)
        let a: Double, b: Double
        if th2 < 1e-16 {
            a = 1; b = 0.5
        } else {
            let th = th2.squareRoot()
            a = sin(th) / th
            b = (1 - cos(th)) / th2
        }
        return identity + a * K + b * (K * K)
    }

    static func log(_ R: M) -> V {
        let c = min(1, max(-1, (R[0, 0] + R[1, 1] + R[2, 2] - 1) / 2))
        let th = acos(c)
        // simd: R[Spalte, Zeile]
        let w = V(R[1, 2] - R[2, 1], R[2, 0] - R[0, 2], R[0, 1] - R[1, 0])
        if th < 1e-7 { return 0.5 * w }
        return th / (2 * sin(th)) * w
    }

    /// Rotationsmatrix einer Einheitsquaternion.
    static func matrix(_ q: Quaternion) -> M {
        let n = q.normalized
        return M(simd_quatd(ix: n.x, iy: n.y, iz: n.z, r: n.w))
    }

    static func quaternion(_ R: M) -> Quaternion {
        let q = simd_quatd(R)
        return Quaternion(x: q.imag.x, y: q.imag.y, z: q.imag.z, w: q.real)
    }

    static func rotZ(_ a: Double) -> M {
        M(rows: [V(cos(a), -sin(a), 0), V(sin(a), cos(a), 0), V(0, 0, 1)])
    }

    /// roll, pitch, yaw (rad) für R = Rz(yaw) Ry(pitch) Rx(roll).
    static func euler(_ R: M) -> (roll: Double, pitch: Double, yaw: Double) {
        // Zeile i, Spalte j = R[j, i]
        let yaw = atan2(R[0, 1], R[0, 0])
        let pitch = -asin(min(1, max(-1, R[0, 2])))
        let roll = atan2(R[1, 2], R[2, 2])
        return (roll, pitch, yaw)
    }

    /// Orthonormalisieren (gegen Rundungsfehler nach vielen Schritten).
    static func orthonormalize(_ R: M) -> M {
        M(simd_quatd(R).normalized)
    }
}

/// Dichte Matrix (zeilenweise), für die 16 Fehlerzustände und kleine Messmodelle.
nonisolated struct Matrix: Sendable, Equatable {
    var rows: Int
    var cols: Int
    var data: [Double]

    init(rows: Int, cols: Int, data: [Double]) {
        self.rows = rows
        self.cols = cols
        self.data = data
    }

    init(rows: Int, cols: Int) {
        self.init(rows: rows, cols: cols, data: [Double](repeating: 0, count: rows * cols))
    }

    static func identity(_ n: Int) -> Matrix {
        var m = Matrix(rows: n, cols: n)
        for i in 0..<n { m.data[i * n + i] = 1 }
        return m
    }

    static func diagonal(_ d: [Double]) -> Matrix {
        var m = Matrix(rows: d.count, cols: d.count)
        for i in d.indices { m.data[i * d.count + i] = d[i] }
        return m
    }

    subscript(r: Int, c: Int) -> Double {
        get { data[r * cols + c] }
        set { data[r * cols + c] = newValue }
    }

    var transposed: Matrix {
        var t = Matrix(rows: cols, cols: rows)
        data.withUnsafeBufferPointer { a in
            t.data.withUnsafeMutableBufferPointer { b in
                vDSP_mtransD(a.baseAddress!, 1, b.baseAddress!, 1, vDSP_Length(cols), vDSP_Length(rows))
            }
        }
        return t
    }

    static func * (a: Matrix, b: Matrix) -> Matrix {
        precondition(a.cols == b.rows)
        var c = Matrix(rows: a.rows, cols: b.cols)
        a.data.withUnsafeBufferPointer { pa in
            b.data.withUnsafeBufferPointer { pb in
                c.data.withUnsafeMutableBufferPointer { pc in
                    vDSP_mmulD(pa.baseAddress!, 1, pb.baseAddress!, 1, pc.baseAddress!, 1,
                               vDSP_Length(a.rows), vDSP_Length(b.cols), vDSP_Length(a.cols))
                }
            }
        }
        return c
    }

    static func + (a: Matrix, b: Matrix) -> Matrix {
        var c = a
        vDSP.add(a.data, b.data, result: &c.data)
        return c
    }

    static func - (a: Matrix, b: Matrix) -> Matrix {
        var c = a
        vDSP.subtract(a.data, b.data, result: &c.data)
        return c
    }

    func times(_ v: [Double]) -> [Double] {
        precondition(v.count == cols)
        var out = [Double](repeating: 0, count: rows)
        for r in 0..<rows {
            var s = 0.0
            for c in 0..<cols { s += data[r * cols + c] * v[c] }
            out[r] = s
        }
        return out
    }

    var diagonalValues: [Double] { (0..<min(rows, cols)).map { self[$0, $0] } }

    /// Symmetrisch machen: (A + Aᵀ)/2.
    var symmetrized: Matrix { (self + transposed).scaled(0.5) }

    func scaled(_ f: Double) -> Matrix {
        var c = self
        vDSP.multiply(f, data, result: &c.data)
        return c
    }

    /// Inverse kleiner Matrizen (Messmodelle bis 3×3) per Gauß-Jordan mit Pivotsuche.
    var inverse: Matrix? {
        precondition(rows == cols)
        let n = rows
        var a = data
        var inv = Matrix.identity(n).data
        for col in 0..<n {
            var pivot = col
            for r in col..<n where abs(a[r * n + col]) > abs(a[pivot * n + col]) { pivot = r }
            guard abs(a[pivot * n + col]) > 1e-300 else { return nil }
            if pivot != col {
                for k in 0..<n {
                    a.swapAt(col * n + k, pivot * n + k)
                    inv.swapAt(col * n + k, pivot * n + k)
                }
            }
            let d = a[col * n + col]
            for k in 0..<n { a[col * n + k] /= d; inv[col * n + k] /= d }
            for r in 0..<n where r != col {
                let f = a[r * n + col]
                guard f != 0 else { continue }
                for k in 0..<n { a[r * n + k] -= f * a[col * n + k]; inv[r * n + k] -= f * inv[col * n + k] }
            }
        }
        return Matrix(rows: n, cols: n, data: inv)
    }

    /// Determinante kleiner Matrizen (bis 3×3).
    var determinant: Double {
        switch rows {
        case 1: return data[0]
        case 2: return data[0] * data[3] - data[1] * data[2]
        case 3:
            return data[0] * (data[4] * data[8] - data[5] * data[7])
                - data[1] * (data[3] * data[8] - data[5] * data[6])
                + data[2] * (data[3] * data[7] - data[4] * data[6])
        default:
            return Matrix.choleskyLogDet(self).map { Darwin.exp($0) } ?? 0
        }
    }

    /// Löst A·X = B für symmetrisch positiv definites A (Cholesky). nil, wenn A nicht SPD ist.
    static func solveSPD(_ A: Matrix, _ B: Matrix) -> Matrix? {
        let n = A.rows
        guard let L = cholesky(A) else { return nil }
        var X = B
        for c in 0..<B.cols {
            // vorwärts: L y = b
            for i in 0..<n {
                var s = X[i, c]
                for k in 0..<i { s -= L[i * n + k] * X[k, c] }
                X[i, c] = s / L[i * n + i]
            }
            // rückwärts: Lᵀ x = y
            for i in stride(from: n - 1, through: 0, by: -1) {
                var s = X[i, c]
                for k in (i + 1)..<n { s -= L[k * n + i] * X[k, c] }
                X[i, c] = s / L[i * n + i]
            }
        }
        return X
    }

    private static func cholesky(_ A: Matrix) -> [Double]? {
        let n = A.rows
        var L = [Double](repeating: 0, count: n * n)
        for i in 0..<n {
            for j in 0...i {
                var s = A[i, j]
                for k in 0..<j { s -= L[i * n + k] * L[j * n + k] }
                if i == j {
                    guard s > 0 else { return nil }
                    L[i * n + i] = s.squareRoot()
                } else {
                    L[i * n + j] = s / L[j * n + j]
                }
            }
        }
        return L
    }

    static func choleskyLogDet(_ A: Matrix) -> Double? {
        guard let L = cholesky(A) else { return nil }
        return (0..<A.rows).reduce(0) { $0 + 2 * Darwin.log(L[$1 * A.rows + $1]) }
    }
}
