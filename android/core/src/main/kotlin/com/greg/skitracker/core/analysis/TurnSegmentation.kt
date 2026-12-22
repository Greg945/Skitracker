package com.greg.skitracker.core.analysis

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.fusion.FusedRun
import com.greg.skitracker.core.fusion.FusionInput
import com.greg.skitracker.core.fusion.SO3
import com.greg.skitracker.core.geo.ElevationModel
import com.greg.skitracker.core.geo.LocalFrame
import kotlinx.serialization.Serializable
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlin.math.tan

/** Schwellwerte der Schwunganalyse (wie `TurnTuning` in `TurnSegmentation.swift`). Teil von `TrackingTuning`. */
@Serializable
data class TurnTuning(
    /** Tiefpass (Butterworth 2. Ordnung, vor- und rückwärts), Hz */
    val lowPassHz: Double = 1.5,
    /** Tempo: Geschwindigkeitsvektor über so viele Sekunden mitteln */
    val velocityWindow: Double = 0.3,
    /** Kantenwechsel-Hysterese der Drehrate, rad/s */
    val hysteresis: Double = 0.15,
    /** Kürzere Schwünge mit dem Nachbarn verschmelzen, s */
    val minTurnDuration: Double = 0.4,
    /** Darunter (m/s) ist es kein Schwung */
    val minSpeed: Double = 3.0,
    /** Kurvenlage, ab der ein Schwung zählt, Grad */
    val minLean: Double = 10.0,
    /** „Stark aufgekantet“ ab, Grad */
    val strongLean: Double = 35.0,
    /** Kurvenlage aus v·ω und aus der Querkraft weichen stärker ab → Schwung unsicher, Grad */
    val crossCheckLean: Double = 10.0,
    /** Verhältnis Bahn-/Handy-Drehrate nur mit so viel Kurvenfahrt schätzen, s */
    val bodyTurnRatioMinSeconds: Double = 20.0,
    /** Stil: Kurzschwung bis / Weitschwung ab (Radius m, Dauer s) */
    val shortRadius: Double = 12.0,
    val shortDuration: Double = 1.6,
    val longRadius: Double = 25.0,
    val longDuration: Double = 3.0,
) {
    companion object {
        val standard = TurnTuning()
    }
}

/** Ein Schwung (von Kantenwechsel zu Kantenwechsel). */
data class Turn(
    val index: Int,
    val direction: Direction,
    /** Sekunden ab `FusedRun.startDate` */
    val start: Double,
    val end: Double,
    /** Indizes in `FusedRun.samples` (inklusive) */
    val startSample: Int,
    val endSample: Int,
    val distance: Double,
    val altitudeLoss: Double,
    /** Radius im Scheitel (v/|ω| bei der stärksten Kurvenlage); kleinster Radius */
    val radius: Double,
    val minRadius: Double,
    /** Kurvenlage atan(v·ω / (g·cos Hangneigung)), Spitze und Mittel (Grad, Betrag) */
    val peakLean: Double,
    val meanLean: Double,
    /** Gegenprobe aus der Querkraft, Spitze, Grad */
    val forceLean: Double,
    val forceFromImu: Boolean = false,
    /** Lagen weichen ab: Wert unsicher */
    val uncertain: Boolean,
    /** Höchste Gesamtlast, g */
    val peakG: Double,
    val speedIn: Double,
    val speedOut: Double,
    /** Zeit mit kleiner Drehrate um den Kantenwechsel am Anfang, s */
    val edgeChange: Double,
    /** Kleinste senkrechte Last am Kantenwechsel, g (< 1 = Entlastung) */
    val unloading: Double,
    /** Neigung der Bahn aus Höhe und Strecke, Grad */
    val slope: Double,
    /** Hangneigung des Geländes im Scheitel (Höhenmodell), Grad; null ohne Modell */
    val terrainSlope: Double? = null,
) {
    enum class Direction { LEFT, RIGHT }

    val duration: Double get() = end - start
    val speedLoss: Double get() = speedIn - speedOut
    val mid: Double get() = (start + end) / 2
}

/**
 * Schwunganalyse einer fusionierten Abfahrt. Schwunggrenzen, Radius und Kurvenlage kommen aus der
 * **Krümmung der Bahn**, nicht aus der Drehrate des Handys (der Oberkörper dreht nur teilweise mit).
 */
data class TurnReport(
    val turns: List<Turn>,
    /** 0–100 %: 100 = alle Schwünge gleich lang */
    val rhythm: Double?,
    val style: Style,
    /** Anteil der Schwünge mit Kurvenlage ≥ `strongLean` */
    val strongShare: Double,
    val leftCount: Int,
    val rightCount: Int,
    val leftLean: Double? = null, val rightLean: Double? = null,
    val leftRadius: Double? = null, val rightRadius: Double? = null,
    val leftDuration: Double? = null, val rightDuration: Double? = null,
    /** Kurvenlage je Abtastung (Grad, mit Vorzeichen, positiv = links), für die Einfärbung der Karte. */
    val leanTrack: List<Double>,
) {
    enum class Style { SHORT, MEDIUM, LONG, MIXED }

    val leanSymmetry: Double? get() = if (leftLean != null && rightLean != null) leftLean - rightLean else null
    val radiusSymmetry: Double? get() = if (leftRadius != null && rightRadius != null) leftRadius - rightRadius else null
    val durationSymmetry: Double? get() = if (leftDuration != null && rightDuration != null) leftDuration - rightDuration else null

    val averageLean: Double? get() = if (turns.isEmpty()) null else turns.sumOf { it.peakLean } / turns.size
    val averageRadius: Double? get() = if (turns.isEmpty()) null else median(turns.map { it.radius })
    val averageDuration: Double? get() = if (turns.isEmpty()) null else turns.sumOf { it.duration } / turns.size
    val averageTerrainSlope: Double?
        get() {
            val v = turns.mapNotNull { it.terrainSlope }
            return if (v.isEmpty()) null else v.average()
        }

    companion object {
        fun median(v: List<Double>): Double {
            val s = v.sorted()
            if (s.isEmpty()) return 0.0
            return if (s.size % 2 == 1) s[s.size / 2] else (s[s.size / 2 - 1] + s[s.size / 2]) / 2
        }
    }
}

object TurnSegmentation {
    fun analyze(run: FusedRun, tuning: TurnTuning = TurnTuning.standard, terrain: ElevationModel? = null): TurnReport {
        val s = run.samples
        val empty = TurnReport(emptyList(), null, TurnReport.Style.MIXED, 0.0, 0, 0, leanTrack = List(s.size) { 0.0 })
        val k = kinematics(s, tuning) ?: return empty
        val n = s.size
        val dt = k.dt
        val g = LocalFrame.normalGravity(run.frame.latitude, run.frame.altitude)
        val speed = k.speed
        val omega = k.omega
        val aLat = k.aLat
        val aUp = k.aUp
        val lean = DoubleArray(n)
        for (i in 0 until n) if (speed[i] >= tuning.minSpeed) lean[i] = atan(speed[i] * omega[i] / g) * 180 / PI
        // Gegenprobe: Querkraft aus der IMU, sonst aus der Bahn
        val imuCount = s.count { it.imuForceLateral != null }
        val fromImu = imuCount > n / 2
        val fLat: DoubleArray
        val fUp: DoubleArray
        if (fromImu) {
            fLat = lowPass(DoubleArray(n) { s[it].imuForceLateral ?: aLat[it] }, tuning.lowPassHz, dt)
            fUp = lowPass(DoubleArray(n) { s[it].imuForceUp ?: (g + aUp[it]) }, tuning.lowPassHz, dt)
        } else {
            fLat = aLat
            fUp = DoubleArray(n) { g + aUp[it] }
        }

        // 3. Schwünge: Seite nach Drehrate mit Hysterese; Grenze = letzter Nulldurchgang
        val ranges = ArrayList<IntArray>()
        var side = 0
        var lastZero = 0
        var turnStart = 0
        var movingSince = 0
        for (i in 1 until n) {
            if ((omega[i - 1] > 0) != (omega[i] > 0)) lastZero = i
            val moving = speed[i] >= tuning.minSpeed
            if (moving && speed[i - 1] < tuning.minSpeed) movingSince = i
            var newSide = side
            if (!moving) newSide = 0
            else if (omega[i] > tuning.hysteresis) newSide = 1
            else if (omega[i] < -tuning.hysteresis) newSide = -1
            if (newSide == side) continue
            val edge = if (newSide == 0) i else max(if (side == 0) max(lastZero, movingSince) else lastZero, turnStart)
            if (side != 0 && edge > turnStart) ranges += intArrayOf(turnStart, edge)
            turnStart = edge
            side = newSide
        }
        if (side != 0 && n - 1 > turnStart) ranges += intArrayOf(turnStart, n - 1)
        // 4. sehr kurze verschmelzen
        val merged = ArrayList<IntArray>()
        for (r in ranges) {
            val last = merged.lastOrNull()
            if (last != null && (r[1] - r[0]) * dt < tuning.minTurnDuration && last[1] == r[0]) last[1] = r[1]
            else merged += intArrayOf(r[0], r[1])
        }

        val turns = ArrayList<Turn>()
        for ((a, b) in merged.map { it[0] to it[1] }) {
            val seg = a..b
            val peakIdx = seg.maxByOrNull { abs(lean[it]) } ?: a
            val terrainSlope = terrain?.let { model ->
                val c = run.coordinate(s[peakIdx])
                model.slope(c.latitude, c.longitude)?.degrees
            }
            val cosSlope = cos((terrainSlope ?: 0.0) * PI / 180)
            fun onSlope(l: Double) = atan(tan(abs(l) * PI / 180) / cosSlope) * 180 / PI
            val peak = onSlope(lean[peakIdx])
            if (peak < tuning.minLean) continue
            val direction = if (lean[peakIdx] >= 0) Turn.Direction.LEFT else Turn.Direction.RIGHT
            // Radius im Scheitel: v/|ω| genau bei der stärksten Kurvenlage. ω ist schon tiefpassgefiltert; ein Median
            // über die Nachbarn mittelt kein Rauschen mehr weg, macht den Radius aber gut 1 % zu groß.
            val apex = if (abs(omega[peakIdx]) > 1e-3 && speed[peakIdx] >= tuning.minSpeed) speed[peakIdx] / abs(omega[peakIdx]) else null
            val allRadii = seg.mapNotNull { i -> if (abs(omega[i]) > 0.05 && speed[i] >= tuning.minSpeed) speed[i] / abs(omega[i]) else null }
            var distance = 0.0
            for (i in a + 1..b) distance += speed[i] * dt
            val forceLean = onSlope(seg.maxOfOrNull { abs(atan2(fLat[it], fUp[it])) * 180 / PI } ?: 0.0)
            val peakG = seg.maxOfOrNull { i -> sqrt(aLat[i] * aLat[i] + (g + aUp[i]) * (g + aUp[i])) / g } ?: 1.0
            var lo = a
            var hi = a
            while (lo > 0 && abs(omega[lo - 1]) < tuning.hysteresis && a - lo < (1 / dt).toInt()) lo--
            while (hi < b && abs(omega[hi]) < tuning.hysteresis) hi++
            val window = max(0, a - (0.3 / dt).toInt())..min(n - 1, a + (0.3 / dt).toInt())
            val unloading = window.minOfOrNull { (g + aUp[it]) / g } ?: 1.0
            val loss = s[a].up - s[b].up
            turns += Turn(
                index = turns.size + 1, direction = direction, start = s[a].t, end = s[b].t, startSample = a, endSample = b,
                distance = distance, altitudeLoss = loss,
                radius = apex ?: allRadii.minOrNull() ?: 0.0,
                minRadius = allRadii.minOrNull() ?: 0.0,
                peakLean = peak, meanLean = seg.sumOf { onSlope(lean[it]) } / (b - a + 1),
                forceLean = forceLean, forceFromImu = fromImu, uncertain = abs(forceLean - peak) > tuning.crossCheckLean,
                peakG = peakG, speedIn = speed[a], speedOut = speed[b],
                edgeChange = (hi - lo) * dt, unloading = unloading,
                slope = if (distance > 1) atan(max(loss, 0.0) / distance) * 180 / PI else 0.0,
                terrainSlope = terrainSlope,
            )
        }

        // 5. je Abfahrt
        fun mean(v: List<Double>): Double? = if (v.isEmpty()) null else v.average()
        val left = turns.filter { it.direction == Turn.Direction.LEFT }
        val right = turns.filter { it.direction == Turn.Direction.RIGHT }
        var rhythm: Double? = null
        val m = mean(turns.map { it.duration })
        if (turns.size >= 3 && m != null && m > 0) {
            val sd = sqrt(turns.sumOf { (it.duration - m) * (it.duration - m) } / turns.size)
            rhythm = max(0.0, min(100.0, 100 * (1 - sd / m)))
        }
        val shortCount = turns.count { it.radius < tuning.shortRadius || it.duration < tuning.shortDuration }
        val longCount = turns.count { it.radius > tuning.longRadius && it.duration > tuning.longDuration }
        val style = when {
            turns.isEmpty() -> TurnReport.Style.MIXED
            shortCount.toDouble() / turns.size >= 0.6 -> TurnReport.Style.SHORT
            longCount.toDouble() / turns.size >= 0.6 -> TurnReport.Style.LONG
            (shortCount + longCount).toDouble() / turns.size <= 0.4 -> TurnReport.Style.MEDIUM
            else -> TurnReport.Style.MIXED
        }
        return TurnReport(
            turns = turns, rhythm = rhythm, style = style,
            strongShare = if (turns.isEmpty()) 0.0 else turns.count { it.peakLean >= tuning.strongLean }.toDouble() / turns.size,
            leftCount = left.size, rightCount = right.size,
            leftLean = mean(left.map { it.peakLean }), rightLean = mean(right.map { it.peakLean }),
            leftRadius = if (left.isEmpty()) null else TurnReport.median(left.map { it.radius }),
            rightRadius = if (right.isEmpty()) null else TurnReport.median(right.map { it.radius }),
            leftDuration = mean(left.map { it.duration }), rightDuration = mean(right.map { it.duration }),
            leanTrack = lean.toList(),
        )
    }

    // Bahn

    class Kinematics(
        val dt: Double,
        val speed: DoubleArray,
        /** Drehrate der Bahn (Fahrtrichtung), rad/s, positiv = links; tiefpassgefiltert */
        val omega: DoubleArray,
        /** Querbeschleunigung (positiv = links) und senkrechte Beschleunigung, m/s², tiefpassgefiltert */
        val aLat: DoubleArray,
        val aUp: DoubleArray,
    )

    /** Tempo, Drehrate und Beschleunigungen der geglätteten Bahn. */
    fun kinematics(s: List<FusedRun.Sample>, tuning: TurnTuning): Kinematics? {
        if (s.size <= 20) return null
        val n = s.size
        val dt = (s[n - 1].t - s[0].t) / (n - 1)
        if (dt <= 0) return null
        val half = max(1, (tuning.velocityWindow / dt / 2).roundToInt())
        val mean = { x: DoubleArray -> restored(x) { boxMean(it, half) } }
        val vE = mean(DoubleArray(n) { s[it].vEast })
        val vN = mean(DoubleArray(n) { s[it].vNorth })
        val vU = mean(DoubleArray(n) { s[it].vUp })
        val aE = derivative(vE, dt)
        val aN = derivative(vN, dt)
        val aU = derivative(vU, dt)
        val speed = DoubleArray(n)
        val omega = DoubleArray(n)
        val aLat = DoubleArray(n)
        for (i in 0 until n) {
            val v2 = vE[i] * vE[i] + vN[i] * vN[i]
            speed[i] = sqrt(v2)
            if (speed[i] < 0.5) continue
            val cross = vE[i] * aN[i] - vN[i] * aE[i]
            omega[i] = cross / v2
            aLat[i] = cross / speed[i]
        }
        return Kinematics(
            dt, speed, lowPass(omega, tuning.lowPassHz, dt), lowPass(aLat, tuning.lowPassHz, dt), lowPass(aU, tuning.lowPassHz, dt),
        )
    }

    /**
     * Wie stark das Handy (Oberkörper) die Kurven mitdreht: Verhältnis Drehrate der Bahn zu Drehrate des Handys
     * um die Senkrechte (RMS über die Fahrt). null bei zu wenig Kurvenfahrt.
     */
    fun bodyTurnRatio(run: FusedRun, imu: List<FusionInput.Imu>, tuning: TurnTuning = TurnTuning.standard): Double? {
        val s = run.samples
        val k = kinematics(s, tuning) ?: return null
        if (imu.isEmpty()) return null
        var phone = DoubleArray(s.size)
        var j = 0
        for (i in s.indices) {
            val lo = s[i].t - k.dt / 2
            val hi = s[i].t + k.dt / 2
            while (j < imu.size && imu[j].t < lo) j++
            var sum = 0.0
            var count = 0
            var m = j
            while (m < imu.size && imu[m].t < hi) {
                sum += (SO3.matrix(imu[m].q) * imu[m].w).z
                count++
                m++
            }
            phone[i] = if (count > 0) sum / count else if (i > 0) phone[i - 1] else 0.0
        }
        phone = lowPass(phone, tuning.lowPassHz, k.dt)
        var sp = 0.0
        var sb = 0.0
        var turning = 0
        for (i in s.indices) {
            if (k.speed[i] < tuning.minSpeed) continue
            sp += k.omega[i] * k.omega[i]
            sb += phone[i] * phone[i]
            if (abs(k.omega[i]) >= tuning.hysteresis) turning++
        }
        if (turning * k.dt < tuning.bodyTurnRatioMinSeconds || sb <= 1e-9) return null
        return sqrt(sp / sb)
    }

    /** Sprunghöhe aus der fusionierten senkrechten Bahn: höchster Punkt über dem Absprung (m). */
    fun jumpHeight(run: FusedRun, landing: Time, airtime: Double): Double? {
        val end = landing - run.startDate
        val start = end - airtime
        val inAir = run.samples.filter { it.t >= start - 0.1 && it.t <= end + 0.1 }
        val first = inAir.firstOrNull() ?: return null
        val top = inAir.maxOf { it.up }
        return max(0.0, top - first.up)
    }

    // Signalverarbeitung

    /**
     * Glättet und rechnet den Verlust zurück: S(x) + S(x − S(x)). Jede Glättung flacht die Spitze einer Kurve ab
     * (Radius zu groß, Kurvenlage zu klein). Bleibt vom Signal der Anteil G, sind es so 1 − (1 − G)²: bei
     * Schwungfrequenz fast 1, hohe Frequenzen (Rauschen, Pendeln) bleiben gedämpft.
     */
    fun restored(x: DoubleArray, smooth: (DoubleArray) -> DoubleArray): DoubleArray {
        val y = smooth(x)
        val rest = smooth(DoubleArray(x.size) { x[it] - y[it] })
        return DoubleArray(x.size) { y[it] + rest[it] }
    }

    /** Nullphasiger Tiefpass mit zurückgerechnetem Verlust. */
    fun lowPass(x: DoubleArray, cutoff: Double, dt: Double): DoubleArray = restored(x) { filtfilt(it, cutoff, dt) }

    fun boxMean(x: DoubleArray, half: Int): DoubleArray {
        val prefix = DoubleArray(x.size + 1)
        for (i in x.indices) prefix[i + 1] = prefix[i] + x[i]
        return DoubleArray(x.size) { i ->
            val lo = max(0, i - half)
            val hi = min(x.size, i + half + 1)
            (prefix[hi] - prefix[lo]) / (hi - lo)
        }
    }

    fun derivative(x: DoubleArray, dt: Double): DoubleArray {
        if (x.size <= 2) return DoubleArray(x.size)
        return DoubleArray(x.size) { i ->
            val a = max(0, i - 1)
            val b = min(x.size - 1, i + 1)
            (x[b] - x[a]) / ((b - a) * dt)
        }
    }

    /** Butterworth 2. Ordnung (bilinear), vor- und rückwärts: keine Phasenverschiebung. */
    fun filtfilt(x: DoubleArray, cutoff: Double, dt: Double): DoubleArray {
        if (x.size <= 6 || cutoff <= 0 || cutoff >= 0.5 / dt) return x
        val k = tan(PI * cutoff * dt)
        val q = sqrt(2.0)
        val norm = 1 / (1 + q * k + k * k)
        val b0 = k * k * norm
        val b1 = 2 * b0
        val b2 = b0
        val a1 = 2 * (k * k - 1) * norm
        val a2 = (1 - q * k + k * k) * norm
        fun pass(y: DoubleArray): DoubleArray {
            val out = DoubleArray(y.size)
            var x1 = y[0]; var x2 = y[0]; var y1 = y[0]; var y2 = y[0]
            for (i in y.indices) {
                val v = b0 * y[i] + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = y[i]; y2 = y1; y1 = v
                out[i] = v
            }
            return out
        }
        return pass(pass(x).reversedArray()).reversedArray()
    }
}
