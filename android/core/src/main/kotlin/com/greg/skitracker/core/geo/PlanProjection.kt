package com.greg.skitracker.core.geo

import com.greg.skitracker.core.domain.GeoPoint
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sqrt

/** Passpunkte eines Pistenplans (`<id>.pistenplan.json`). */
@Serializable
data class PlanGeoreference(
    /** Größe des Originalbilds in Pixeln. */
    val width: Double,
    val height: Double,
    val points: List<ControlPoint>,
    /**
     * Aufgemalte Pistennummern. Zwischen den Passpunkten weicht das Panorama bis ~100 px von den echten
     * Linien ab, deshalb hängen Sonne und Antippen an den Nummern statt an umgerechneten Pistenlinien.
     */
    val labels: List<Label>? = null,
) {
    @Serializable
    data class Label(
        /** Pistennummer wie in den Pistendaten („14a“). */
        val ref: String,
        /** Mitte der Nummer im Originalbild. */
        val x: Double,
        val y: Double,
    ) {
        val groupKey: String get() = "piste:$ref"
    }

    /** Nächste Pistennummer innerhalb von `radius` Pixeln des Originalbilds. */
    fun label(x: Double, y: Double, radius: Double): Label? {
        fun distance(l: Label) = sqrt((l.x - x) * (l.x - x) + (l.y - y) * (l.y - y))
        return labels?.filter { distance(it) <= radius }?.minByOrNull { distance(it) }
    }

    @Serializable
    data class ControlPoint(
        val name: String,
        val lon: Double,
        val lat: Double,
        /** Bildpunkt (Pixel im Originalbild, Ursprung oben links). */
        val x: Double,
        val y: Double,
    )
}

/**
 * Bildet Orte auf ein gemaltes Panorama ab (Pistenplan): Thin-Plate-Spline durch die Passpunkte.
 * Gegenstück zu `Core/Geo/PlanProjection.swift`.
 */
class PlanProjection private constructor(
    val georeference: PlanGeoreference,
    private val origin: GeoPoint,
    private val centers: List<Pair<Double, Double>>,
    private val weightsX: DoubleArray,
    private val weightsY: DoubleArray,
) {
    data class ImagePoint(val x: Double, val y: Double)

    /** Bildpunkt (Pixel im Originalbild) eines Ortes. */
    fun imagePoint(p: GeoPoint): ImagePoint {
        val c = local(p, origin)
        val n = centers.size
        var x = weightsX[n] + weightsX[n + 1] * c.first + weightsX[n + 2] * c.second
        var y = weightsY[n] + weightsY[n + 1] * c.first + weightsY[n + 2] * c.second
        for (i in 0 until n) {
            val k = kernel(distance(c, centers[i]))
            x += weightsX[i] * k
            y += weightsY[i] * k
        }
        return ImagePoint(x, y)
    }

    /** Richtung auf dem Bild (Grad, 0 = oben, im Uhrzeigersinn) für eine Himmelsrichtung an einem Ort. */
    fun imageAngle(heading: Double, at: GeoPoint, step: Double = 40.0): Double {
        val a = imagePoint(at)
        val b = imagePoint(GeoMath.destination(at, heading, step))
        val angle = atan2(b.x - a.x, -(b.y - a.y)) * 180 / Math.PI
        return (angle + 360).rem(360)
    }

    /** Liegt der Ort im Gebiet der Passpunkte (mit Rand)? */
    fun covers(p: GeoPoint, margin: Double = 1500.0): Boolean {
        val lats = georeference.points.map { it.lat }
        val lons = georeference.points.map { it.lon }
        val dLat = margin / 111_000
        val dLon = margin / (111_000 * cos(p.latitude * Math.PI / 180))
        return p.latitude >= lats.min() - dLat && p.latitude <= lats.max() + dLat &&
            p.longitude >= lons.min() - dLon && p.longitude <= lons.max() + dLon
    }

    companion object {
        fun create(georeference: PlanGeoreference): PlanProjection? {
            val pts = georeference.points
            if (pts.size < 3) return null
            val origin = GeoPoint(pts.sumOf { it.lat } / pts.size, pts.sumOf { it.lon } / pts.size)
            val centers = pts.map { local(GeoPoint(it.lat, it.lon), origin) }
            val n = pts.size
            val size = n + 3
            val a = Array(size) { DoubleArray(size) }
            for (i in 0 until n) {
                for (j in 0 until n) a[i][j] = kernel(distance(centers[i], centers[j]))
                val poly = doubleArrayOf(1.0, centers[i].first, centers[i].second)
                for (k in 0 until 3) {
                    a[i][n + k] = poly[k]; a[n + k][i] = poly[k]
                }
            }
            val wx = solve(a, pts.map { it.x } + listOf(0.0, 0.0, 0.0)) ?: return null
            val wy = solve(a, pts.map { it.y } + listOf(0.0, 0.0, 0.0)) ?: return null
            return PlanProjection(georeference, origin, centers, wx, wy)
        }

        /** Lokale ebene Koordinaten in km. */
        private fun local(p: GeoPoint, origin: GeoPoint) = Pair(
            (p.longitude - origin.longitude) * 111.32 * cos(origin.latitude * Math.PI / 180),
            (p.latitude - origin.latitude) * 110.54,
        )

        private fun distance(a: Pair<Double, Double>, b: Pair<Double, Double>): Double {
            val dx = a.first - b.first
            val dy = a.second - b.second
            return sqrt(dx * dx + dy * dy)
        }

        private fun kernel(r: Double) = if (r > 0) r * r * ln(r) else 0.0

        /** Gauß-Elimination mit Spaltenpivot. */
        private fun solve(matrix: Array<DoubleArray>, rhs: List<Double>): DoubleArray? {
            val m = Array(matrix.size) { matrix[it].copyOf() }
            val b = rhs.toDoubleArray()
            val n = b.size
            for (col in 0 until n) {
                val pivot = (col until n).maxByOrNull { abs(m[it][col]) } ?: return null
                if (abs(m[pivot][col]) <= 1e-12) return null
                val tmp = m[col]; m[col] = m[pivot]; m[pivot] = tmp
                val tb = b[col]; b[col] = b[pivot]; b[pivot] = tb
                for (row in 0 until n) {
                    if (row == col) continue
                    val f = m[row][col] / m[col][col]
                    if (f == 0.0) continue
                    for (k in col until n) m[row][k] -= f * m[col][k]
                    b[row] -= f * b[col]
                }
            }
            return DoubleArray(n) { b[it] / m[it][it] }
        }
    }
}
