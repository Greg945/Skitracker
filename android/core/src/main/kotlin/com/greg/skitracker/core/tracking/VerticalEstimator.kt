package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Woher die Höhe eines Punkts stammt. Rohwert wie iOS (`TrackPointCodec` Version 4/5). */
@Serializable
enum class AltitudeSource(val raw: Int) {
    /** Barometer-Verlauf plus langsam nachgezogener GPS-Versatz */
    @SerialName("barometer") BAROMETER(1),
    /** geglättete GPS-Höhe (Barometer fehlt oder reagiert nicht) */
    @SerialName("gps") GPS(2);

    companion object {
        fun fromRaw(v: Int): AltitudeSource? = entries.firstOrNull { it.raw == v }
    }
}

/** Schwellwerte des [VerticalEstimator]. Teil von [TrackingTuning]. Gegenstück zu `VerticalTuning` (iOS). */
@Serializable
data class VerticalTuning(
    val processNoiseHeight: Double = 0.05,
    val processNoiseClimb: Double = 0.02,
    val maxVerticalAccuracy: Double = 8.0,
    /**
     * Kommt die Höhe aus dem GPS, zählen auch Fixes bis zu dieser Genauigkeit (m), entsprechend schwächer gewichtet,
     * wenn seit [poorFixDelay] s kein genauer kam. Sonst bliebe die Höhe stehen (Handy ohne Barometer).
     */
    val maxPoorVerticalAccuracy: Double = 40.0,
    val poorFixDelay: Double = 10.0,
    /** Angenommene Genauigkeit (m), wenn das Handy keine meldet. */
    val unknownVerticalAccuracy: Double = 15.0,
    val minGPSSigma: Double = 3.0,
    val gpsSigmaFactor: Double = sqrt(2.0),
    val outlierChi2: Double = 16.0,
    val maxConsecutiveOutliers: Int = 10,
    val referenceFixes: Int = 15,
    val maxReferenceSpan: Double = 30.0,
    val minReferenceFixes: Int = 5,
    val checkWindow: Double = 180.0,
    val minCheckSpan: Double = 60.0,
    val minReferenceSwing: Double = 8.0,
    val implausibleSlope: Double = 0.4,
    val plausibleSlopeLow: Double = 0.7,
    val plausibleSlopeHigh: Double = 1.4,
    val implausibleSlopeHigh: Double = 2.5,
    val maxResidualRMS: Double = 4.0,
    val residualNoiseFactor: Double = 3.0,
    val minCheckSpeed: Double = 1.0,
    val minSignalToNoise: Double = 1.5,
    val confirmTime: Double = 20.0,
    val minImplausibleDuration: Double = 60.0,
    val offsetGainPerSecond: Double = 0.003,
    val startFixes: Int = 10,
    val transitionTime: Double = 60.0,
    val gpsHysteresis: Double = 4.0,
    /** Bei ungenauer GPS-Höhe wächst sie mit (m je m gemeldeter Genauigkeit), sonst zählt das Wandern der Höhe im Stehen. */
    val gpsHysteresisPerAccuracy: Double = 0.6,
    /**
     * Das Barometer hat in der letzten Aufnahme nicht reagiert: gleich mit der GPS-Höhe beginnen, statt den Ausfall
     * jedes Mal neu zu suchen. Misst es wieder richtig, wechselt die laufende Prüfung zurück.
     */
    val barometerSuspect: Boolean = false,
    /**
     * So schnell (m/s) kann sich die Höhe höchstens ändern (steile Schussfahrt, Gondel ins Tal: unter 15). Springt sie von einem
     * Wert zum nächsten weiter (plus Messfehler), ist es ein Messfehler und zählt keine Höhenmeter.
     */
    val maxVerticalSpeed: Double = 15.0,
    /** Spielraum für Druckstöße am Barometer (Tunnel, Gondeltür), m, und Lücke (s), ab der ein Sprung nicht mehr zu beurteilen ist. */
    val barometerJumpMargin: Double = 10.0,
    val maxBarometerJumpGap: Double = 10.0,
    /** So lange (s) nach einem Sprung der GPS-Höhe setzt sie weder höchsten/tiefsten Punkt noch den Versatz des Barometers. */
    val altitudeJumpDistrust: Double = 120.0,
    /** Schalter „Barometer benutzen“: aus = Höhe nur aus dem GPS, wie auf einem Handy ohne Barometer. */
    val usesBarometer: Boolean = true,
) {
    /** Schwelle für Höhenmeter aus dem GPS bei dieser gemeldeten Genauigkeit, m. */
    fun gpsHysteresis(accuracy: Double?): Double = max(gpsHysteresis, gpsHysteresisPerAccuracy * max(0.0, accuracy ?: 0.0))

    fun gpsVariance(verticalAccuracy: Double): Double {
        val s = max(verticalAccuracy, minGPSSigma) * gpsSigmaFactor
        return s * s
    }

    fun isReliable(verticalAccuracy: Double?): Boolean = verticalAccuracy != null && verticalAccuracy > 0 && verticalAccuracy <= maxVerticalAccuracy

    /** Genauigkeit einer GPS-Höhe, die ohne genauere Fixes noch brauchbar ist, sonst null. */
    fun usableAccuracy(verticalAccuracy: Double?): Double? =
        (verticalAccuracy ?: unknownVerticalAccuracy).takeIf { it > 0 && it <= maxPoorVerticalAccuracy }

    /** Ob ein Fix in die Prüfung eingeht (Tempo unbekannt zählt als Bewegung). */
    fun isMoving(speed: Double?): Boolean = (speed ?: Double.POSITIVE_INFINITY) >= minCheckSpeed

    /** Erwartetes Rauschen (1σ) des Medians über `count` Fixes mit diesen Genauigkeiten, m. */
    fun referenceNoise(verticalAccuracies: List<Double>, count: Int? = null): Double {
        if (verticalAccuracies.isEmpty()) return 0.0
        val typical = VerticalEstimator.median(verticalAccuracies.map { max(it, minGPSSigma) })
        return 1.25 * typical / sqrt(max(count ?: referenceFixes, 1).toDouble())
    }

    /** Ob sich die GPS-Höhe zwischen zwei Werten schneller ändert, als es geht (mit ihren gemeldeten Genauigkeiten). */
    fun isJump(change: Double, duration: Double, accuracyBefore: Double, accuracyAfter: Double): Boolean =
        abs(change) > allowedChange(duration, accuracyBefore, accuracyAfter)

    fun allowedChange(duration: Double, accuracyBefore: Double, accuracyAfter: Double): Double =
        maxVerticalSpeed * max(0.0, duration) + 2 * (max(accuracyBefore, minGPSSigma) + max(accuracyAfter, minGPSSigma))

    companion object {
        val standard = VerticalTuning()
    }
}

/** Ergebnis einer Prüfung Barometer gegen GPS-Referenz über ein Fenster. */
@Serializable
data class BaroCheck(val slope: Double, val residualRMS: Double, val residualLimit: Double = 4.0) {
    fun isImplausible(t: VerticalTuning, residualMargin: Double = 1.0): Boolean {
        if (slope < t.implausibleSlope || slope > t.implausibleSlopeHigh) return true
        val slopeFine = slope > t.plausibleSlopeLow && slope < t.plausibleSlopeHigh
        return residualRMS > residualLimit * (if (slopeFine) residualMargin else 1.0)
    }

    fun isPlausible(t: VerticalTuning): Boolean =
        slope > t.plausibleSlopeLow && slope < t.plausibleSlopeHigh && residualRMS <= residualLimit

    companion object {
        fun evaluate(
            times: List<Double>, reference: List<Double>, barometer: List<Double>, tuning: VerticalTuning,
            referenceNoise: Double = 0.0,
        ): BaroCheck? {
            if (reference.size < 3 || reference.size != barometer.size) return null
            val t0 = times.firstOrNull() ?: return null
            val t1 = times.last()
            if (t1 - t0 < tuning.minCheckSpan) return null
            val lo = reference.min()
            val hi = reference.max()
            if (hi - lo < tuning.minReferenceSwing) return null
            val n = reference.size.toDouble()
            val mr = reference.sum() / n
            val mb = barometer.sum() / n
            var srr = 0.0
            var srb = 0.0
            for (i in reference.indices) {
                srr += (reference[i] - mr) * (reference[i] - mr)
                srb += (reference[i] - mr) * (barometer[i] - mb)
            }
            if (srr <= 0 || sqrt(srr / n) < tuning.minSignalToNoise * referenceNoise) return null
            val k = srb / srr
            var ss = 0.0
            for (i in reference.indices) {
                val r = (barometer[i] - mb) - k * (reference[i] - mr)
                ss += r * r
            }
            return BaroCheck(k, sqrt(ss / n), max(tuning.maxResidualRMS, tuning.residualNoiseFactor * referenceNoise))
        }
    }
}

/**
 * Höhe für alle Nutzer (TrackingEngine, PowerPolicy): Barometer für den Verlauf, solange es zum GPS passt,
 * sonst geglättete GPS-Höhe. Live, kausal und als Ganzes speicherbar. Gegenstück zu `VerticalEstimator.swift`.
 */
@Serializable
class VerticalEstimator {
    @Serializable data class Sample(val t: Double, val h: Double)
    @Serializable data class Pair(val t: Double, val reference: Double, val barometer: Double, val noise: Double? = null)
    @Serializable data class Fix(val t: Double, val h: Double, val accuracy: Double, val moving: Boolean)

    var mode: AltitudeSource? = null
        private set
    var lastCheck: BaroCheck? = null
        private set
    var modeChanges = 0
        private set
    var lastTime: Double? = null
        private set

    private var kfH: Double? = null
    private var kfV = 0.0
    private var p00 = 0.0
    private var p01 = 0.0
    private var p11 = 0.0
    private var kfTime: Double? = null
    private var outliers = 0
    private var lastRawGPS: Double? = null
    /** Zeit des letzten genauen Fixes ([VerticalTuning.isReliable]). */
    private var lastReliable: Double? = null
    /** Letzter Wert für den GPS-Filter und ob die laufende Reihe von Ausreißern einen unmöglichen Sprung enthält. */
    private var lastFix: Fix? = null
    private var outlierJump = false
    /** Bis dahin ist die GPS-Höhe nach einem Sprung unsicher ([VerticalTuning.altitudeJumpDistrust]). */
    private var distrustUntil: Double? = null
    /** Summe der herausgerechneten Barometer-Sprünge und Zeit des letzten Werts. */
    private var barometerShift = 0.0
    private var lastBarometer: Double? = null
    /** Übernommene Höhen seit dem (Neu-)Start des Filters. */
    private var acceptedFixes = 0
    private var lastFixMoving: Boolean? = null

    var hasBarometer = false
        private set
    private var rel: Double? = null
    private var offset: Double? = null
    private var offsetFinal = false
    private var lastOffsetUpdate: Double? = null
    private var startFixes = mutableListOf<Double>()
    private var absoluteStart: Double? = null

    private var recentFixes = mutableListOf<Fix>()
    private var baroHistory = mutableListOf<Sample>()
    private var pairs = mutableListOf<Pair>()
    private var pendingSince: Double? = null

    private var transitionOffset = 0.0
    private var transitionStart: Double? = null
    private var transitionTau = 60.0

    /** Unabhängige Kopie (auf iOS ist der Schätzer ein Werttyp). */
    fun copy(): VerticalEstimator = VerticalEstimator().also { c ->
        c.mode = mode; c.lastCheck = lastCheck; c.modeChanges = modeChanges; c.lastTime = lastTime
        c.kfH = kfH; c.kfV = kfV; c.p00 = p00; c.p01 = p01; c.p11 = p11; c.kfTime = kfTime; c.outliers = outliers
        c.lastRawGPS = lastRawGPS; c.lastReliable = lastReliable; c.acceptedFixes = acceptedFixes
        c.lastFix = lastFix; c.outlierJump = outlierJump; c.distrustUntil = distrustUntil; c.barometerShift = barometerShift; c.lastBarometer = lastBarometer
        c.lastFixMoving = lastFixMoving; c.hasBarometer = hasBarometer; c.rel = rel; c.offset = offset
        c.offsetFinal = offsetFinal; c.lastOffsetUpdate = lastOffsetUpdate; c.startFixes = startFixes.toMutableList()
        c.absoluteStart = absoluteStart; c.recentFixes = recentFixes.toMutableList()
        c.baroHistory = baroHistory.toMutableList(); c.pairs = pairs.toMutableList(); c.pendingSince = pendingSince
        c.transitionOffset = transitionOffset; c.transitionStart = transitionStart; c.transitionTau = transitionTau
    }

    /**
     * Urteil über das Barometer am Ende einer Aufnahme: true = folgt dem GPS, false = reagiert nicht,
     * null = nicht zu entscheiden (kein Barometer, zu wenig Höhenänderung oder nur gestört).
     */
    fun barometerWorks(tuning: VerticalTuning): Boolean? {
        if (!hasBarometer) return null
        val check = lastCheck ?: return null
        return when (mode) {
            AltitudeSource.BAROMETER -> if (check.isPlausible(tuning)) true else null
            AltitudeSource.GPS -> if (check.slope < tuning.implausibleSlope) false else null
            null -> null
        }
    }

    /** Ob der letzte brauchbare Fix in Bewegung war (ohne Fix: ja). Im Stand wandert die GPS-Höhe um mehrere Meter. */
    val isMoving: Boolean get() = lastFixMoving ?: recentFixes.lastOrNull()?.moving ?: true

    /** Beste Höhe jetzt (m über Meer), null ohne jede Höhenquelle. */
    val altitude: Double?
        get() = when (mode) {
            AltitudeSource.BAROMETER -> {
                val r = rel
                val o = offset
                if (r != null && o != null) r + o else gpsHeight ?: absoluteStart
            }
            AltitudeSource.GPS -> (gpsHeight ?: absoluteStart)?.let { it + currentTransition }
            null -> absoluteStart
        }

    /** Ob der Startversatz feststeht bzw. der GPS-Filter eingeschwungen ist (vorher kann die Höhe noch springen). */
    val isSettled: Boolean
        get() = when (mode) {
            AltitudeSource.BAROMETER -> offsetFinal
            AltitudeSource.GPS -> acceptedFixes >= SETTLED_FIXES && !isDistrusted
            null -> false
        }

    private val isDistrusted: Boolean get() = (lastTime ?: 0.0) < (distrustUntil ?: Double.NEGATIVE_INFINITY)

    /** Höhe für Steigraten: im Barometer-Modus das Barometer selbst, sonst die GPS-Höhe des Filters. */
    fun trendHeight(time: Double): Double? = when (mode) {
        AltitudeSource.BAROMETER -> rel
        AltitudeSource.GPS -> {
            val h = kfH
            val t = kfTime
            if (h == null || t == null) absoluteStart else h + kfV * max(0.0, min(time - t, 30.0))
        }
        null -> null
    }

    val gpsHeight: Double? get() = kfH ?: lastRawGPS

    val gpsClimbRate: Double? get() = if (kfH == null) null else kfV

    private val currentTransition: Double
        get() {
            val start = transitionStart ?: return 0.0
            val now = lastTime ?: return 0.0
            if (transitionOffset == 0.0) return 0.0
            return transitionOffset * exp(-max(0.0, now - start) / max(transitionTau, 1.0))
        }

    fun addBarometer(raw: Double, at: Time, tuning: VerticalTuning) {
        val t = at
        tick(t)
        if (!tuning.usesBarometer) return dropBarometer(t, tuning)
        val relative = withoutJump(raw, t, tuning)
        if (!hasBarometer) {
            hasBarometer = true
            altitude?.let { offset = it - relative }
            startFixes = mutableListOf()
            offsetFinal = false
            // Startzustand plausibel, außer es fiel zuletzt aus
            setMode(if (tuning.barometerSuspect) AltitudeSource.GPS else AltitudeSource.BAROMETER, t, null, tuning)
        }
        rel = relative
        if (offset == null) (gpsHeight ?: absoluteStart)?.let { offset = it - relative }
        baroHistory.add(Sample(t, relative))
        val keep = tuning.checkWindow + 240
        val first = baroHistory.firstOrNull()
        if (first != null && t - first.t > keep + 30) baroHistory.removeAll { t - it.t > keep }
    }

    /** Rechnet unmögliche Sprünge des Barometers heraus; danach geht es auf der alten Höhe weiter. */
    private fun withoutJump(raw: Double, t: Double, tuning: VerticalTuning): Double {
        val last = rel
        val dt = t - (lastBarometer ?: Double.NEGATIVE_INFINITY)
        lastBarometer = t
        if (last != null && dt >= 0 && dt <= tuning.maxBarometerJumpGap &&
            abs(raw + barometerShift - last) > tuning.maxVerticalSpeed * dt + tuning.barometerJumpMargin
        ) barometerShift = last - raw
        return raw + barometerShift
    }

    fun addAbsolute(altitude: Double, accuracy: Double, at: Time, maxAccuracy: Double) {
        if (accuracy < 0 || accuracy > maxAccuracy || !altitude.isFinite()) return
        tick(at)
        if (kfH != null) return
        absoluteStart = altitude
        if (mode == null) mode = if (hasBarometer) AltitudeSource.BAROMETER else null
        val r = rel
        if (hasBarometer && !offsetFinal && r != null) offset = altitude - r
    }

    fun addGPS(altitude: Double?, verticalAccuracy: Double?, speed: Double? = null, at: Time, tuning: VerticalTuning) {
        val z = altitude ?: return
        if (!z.isFinite()) return
        val t = at
        // Höhe vor diesem Fix: Daran schließt ein Moduswechsel an, sonst ginge das Rauschen des Fixes als Sprung ein
        val before = this.altitude
        tick(t)
        if (!tuning.usesBarometer) dropBarometer(t, tuning)
        if (kfH == null) lastRawGPS = z
        if (mode == null) setMode(if (hasBarometer && !tuning.barometerSuspect) AltitudeSource.BAROMETER else AltitudeSource.GPS, t, null, tuning)
        if (!tuning.isReliable(verticalAccuracy) || verticalAccuracy == null) return addPoorGPS(z, verticalAccuracy, speed, t, tuning)
        val vAcc = verticalAccuracy
        lastReliable = t
        lastFixMoving = tuning.isMoving(speed)
        val accepted = filterGPS(z, vAcc, t, tuning)

        val r = rel
        if (hasBarometer && !offsetFinal && r != null) {
            startFixes.add(z - r)
            offset = median(startFixes)
            if (startFixes.size >= tuning.startFixes) { offsetFinal = true; lastOffsetUpdate = t }
        }

        val h = kfH
        val current = offset
        if (mode == AltitudeSource.BAROMETER && offsetFinal && r != null && h != null && current != null && !isDistrusted) {
            val dt = min(max(t - (lastOffsetUpdate ?: t), 0.0), 10.0)
            val gain = min(1.0, tuning.offsetGainPerSecond * max(dt, 1.0))
            offset = current + gain * ((h - r) - current)
            lastOffsetUpdate = t
        }

        if (!accepted) return
        recentFixes.add(Fix(t, z, vAcc, tuning.isMoving(speed)))
        if (recentFixes.size > tuning.referenceFixes) repeat(recentFixes.size - tuning.referenceFixes) { recentFixes.removeAt(0) }
        if (!hasBarometer) return
        val window = recentFixes.filter { t - it.t <= tuning.maxReferenceSpan }
        if (window.size < tuning.minReferenceFixes) return
        val center = window[window.size / 2]
        pairs.removeAll { center.t - it.t > tuning.checkWindow }
        if (!center.moving) return
        val b = baroValue(center.t) ?: return
        pairs.add(
            Pair(
                center.t, median(window.map { it.h }), b,
                tuning.referenceNoise(window.map { it.accuracy }, window.size),
            ),
        )
        check(t, before, tuning)
    }

    /** Ungenauer Fix: hält im GPS-Modus die Höhe am Laufen, geht aber nicht in Versatz oder Prüfung des Barometers ein. */
    private fun addPoorGPS(z: Double, verticalAccuracy: Double?, speed: Double?, t: Double, tuning: VerticalTuning) {
        if (mode != AltitudeSource.GPS) return
        val accuracy = tuning.usableAccuracy(verticalAccuracy) ?: return
        if (t - (lastReliable ?: Double.NEGATIVE_INFINITY) < tuning.poorFixDelay) return
        filterGPS(z, accuracy, t, tuning)
        lastFixMoving = tuning.isMoving(speed)
    }

    /**
     * Die App wurde während der Aufnahme neu gestartet: Das Barometer zählt wieder ab 0. Bis zum ersten neuen Wert gilt
     * die GPS-Höhe, dann schließt es dort an und der Versatz wird wie am Anfang neu bestimmt.
     */
    fun restartBarometer() {
        if (!hasBarometer) return
        forgetBarometer()
        if (mode == AltitudeSource.BAROMETER) modeChanges += 1   // neuer Höhenverlauf für Höhenmeter und Steigrate
    }

    /**
     * Barometer in den Einstellungen ausgeschaltet: ohne Sprung auf GPS-Höhe wechseln und alles vergessen, was vom
     * Barometer kommt. Wird es wieder eingeschaltet, beginnt es wie beim ersten Wert.
     */
    private fun dropBarometer(t: Double, tuning: VerticalTuning) {
        if (!hasBarometer) return
        if (mode == AltitudeSource.BAROMETER) setMode(AltitudeSource.GPS, t, altitude, tuning)
        hasBarometer = false
        forgetBarometer()
    }

    private fun forgetBarometer() {
        rel = null
        barometerShift = 0.0
        lastBarometer = null
        offset = null
        offsetFinal = false
        lastOffsetUpdate = null
        startFixes = mutableListOf()
        baroHistory = mutableListOf()
        pairs = mutableListOf()
        pendingSince = null
        lastCheck = null
    }

    private fun tick(t: Double) {
        lastTime = max(lastTime ?: t, t)
    }

    /** false: Der Wert ist ein Ausreißer und zählt nicht. */
    private fun filterGPS(z: Double, accuracy: Double, t: Double, tuning: VerticalTuning): Boolean {
        val r = tuning.gpsVariance(accuracy)
        val jumped = lastFix?.let { tuning.isJump(z - it.h, t - it.t, it.accuracy, accuracy) } ?: false
        lastFix = Fix(t, z, accuracy, true)
        val h = kfH
        val t0 = kfTime
        if (h == null || t0 == null) {
            kfH = z; kfV = 0.0; p00 = r; p01 = 0.0; p11 = 1.0; kfTime = t; acceptedFixes = 1
            return true
        }
        val dt = max(0.0, t - t0)
        val hp = h + kfV * dt
        val a00 = p00 + 2 * dt * p01 + dt * dt * p11 + tuning.processNoiseHeight * dt
        val a01 = p01 + dt * p11
        val a11 = p11 + tuning.processNoiseClimb * dt
        kfTime = t
        val y = z - hp
        val s = a00 + r
        if (y * y / s > tuning.outlierChi2 && outliers < tuning.maxConsecutiveOutliers) {
            outlierJump = jumped || outliers > 0 && outlierJump
            outliers += 1
            kfH = hp; p00 = a00; p01 = a01; p11 = a11
            return false
        }
        if (outliers >= tuning.maxConsecutiveOutliers) {
            if (outlierJump) startAfterJump(t, tuning) else kfV = 0.0
            kfH = z; p00 = r; p01 = 0.0; p11 = 1.0; outliers = 0; acceptedFixes = 1
            return true
        }
        outliers = 0
        acceptedFixes += 1
        val k0 = a00 / s
        val k1 = a01 / s
        kfH = hp + k0 * y
        kfV += k1 * y
        p00 = (1 - k0) * a00
        p01 = (1 - k0) * a01
        p11 = a11 - k1 * a01
        return true
    }

    /** Die GPS-Höhe geht nach einem unmöglichen Sprung woanders weiter: Der Sprung zählt keine Höhenmeter und belegt keinen Fehler des Barometers. */
    private fun startAfterJump(t: Double, tuning: VerticalTuning) {
        distrustUntil = t + tuning.altitudeJumpDistrust
        recentFixes.clear()
        pairs.clear()
        pendingSince = null
        if (mode == AltitudeSource.GPS) modeChanges += 1   // neuer Höhenverlauf für Höhenmeter und Steigrate
    }

    private fun baroValue(t: Double): Double? {
        val first = baroHistory.firstOrNull() ?: return null
        val last = baroHistory.last()
        if (t < first.t - 1 || t > last.t + 1) return null
        val j = baroHistory.indexOfFirst { it.t >= t }
        if (j < 0) return last.h
        if (j == 0) return first.h
        val a = baroHistory[j - 1]
        val b = baroHistory[j]
        val f = if (b.t > a.t) (t - a.t) / (b.t - a.t) else 0.0
        return a.h + (b.h - a.h) * f
    }

    private fun check(t: Double, previous: Double?, tuning: VerticalTuning) {
        val result = BaroCheck.evaluate(
            pairs.map { it.t }, pairs.map { it.reference }, pairs.map { it.barometer }, tuning,
            median(pairs.mapNotNull { it.noise }),
        ) ?: return
        lastCheck = result
        val target = when {
            mode == AltitudeSource.BAROMETER && result.isImplausible(tuning) -> AltitudeSource.GPS
            mode == AltitudeSource.GPS && result.isPlausible(tuning) -> AltitudeSource.BAROMETER
            else -> null
        }
        if (target == null) { pendingSince = null; return }
        val since = pendingSince ?: t
        pendingSince = since
        if (t - since >= tuning.confirmTime) {
            pendingSince = null
            setMode(target, t, previous ?: altitude, tuning)
        }
    }

    private fun setMode(new: AltitudeSource, t: Double, previous: Double?, tuning: VerticalTuning) {
        if (mode == new) return
        val old = mode
        mode = new
        if (old == null) return
        modeChanges += 1
        when (new) {
            AltitudeSource.GPS -> {
                val g = gpsHeight
                if (previous != null && g != null) {
                    transitionOffset = previous - g; transitionStart = t; transitionTau = tuning.transitionTime
                }
            }
            AltitudeSource.BAROMETER -> {
                val r = rel
                if (previous != null && r != null) { offset = previous - r; offsetFinal = true; lastOffsetUpdate = t }
                transitionOffset = 0.0; transitionStart = null
            }
        }
    }

    companion object {
        /** So viele übernommene Fixes, bis die GPS-Höhe als eingeschwungen gilt. */
        const val SETTLED_FIXES = 10

        fun median(v: List<Double>): Double {
            if (v.isEmpty()) return 0.0
            val s = v.sorted()
            return if (s.size % 2 == 1) s[s.size / 2] else (s[s.size / 2 - 1] + s[s.size / 2]) / 2
        }
    }
}
