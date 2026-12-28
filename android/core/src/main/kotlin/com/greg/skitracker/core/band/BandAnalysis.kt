package com.greg.skitracker.core.band

import com.greg.skitracker.core.sensors.ImuBatch
import com.greg.skitracker.core.sensors.ImuFileCodec
import com.greg.skitracker.core.sensors.QuaternionConvention
import com.greg.skitracker.core.sensors.Vector3
import java.io.DataInputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Schwellwerte des Band-Tests. */
data class BandTuning(
    /** Raster, auf dem beide Geräte verglichen werden, Hz. */
    val rate: Double = 100.0,
    /** Ab dieser Lücke zwischen zwei Paketen gilt das als Aussetzer, s. */
    val gap: Double = 0.1,
    /** So weit wird die Verzögerung des schnellsten Pakets gesucht, s. */
    val minDelay: Double = -0.3,
    val maxDelay: Double = 6.0,
    val syncWindow: Double = 20.0,
    val syncWindows: Int = 40,
    /** So viel Bewegung (g, quadratisches Mittel) braucht ein Fenster zum Abgleichen. */
    val syncEnergy: Double = 0.03,
    val syncCorrelation: Double = 0.25,
    /** Vorsprung vor der zweitbesten Verschiebung. */
    val syncMargin: Double = 0.05,
    /** Bein ab hier nach vorne oder hinten geneigt, Grad. */
    val leanAngle: Double = 8.0,
    /** Oberkörper gegen Bein: So schnell vergisst die Verdrehung alte Drehung (gegen das Weglaufen der Gyroskope), s. */
    val twistMemory: Double = 5.0,
    /** So viel der Kippbewegung muss um eine einzige Achse gehen, um daran zu erkennen, wo am Bein vorne ist. */
    val mountShare: Double = 0.7,
    /** So stark muss das Bein dafür insgesamt kippen, °/s (quadratisches Mittel). */
    val mountMotion: Double = 5.0,
    /** Genauer wird der Zeitabgleich nicht: Ein Stoß kommt am Bein früher an als an der Brust, s. */
    val syncFloor: Double = 0.05,
    /** Mindest-Ähnlichkeit der Drehungen, um zu sagen, wer zuerst dreht. */
    val leadCorrelation: Double = 0.4,
)

/** Eine Reihe auf dem gemeinsamen Raster; fehlende Werte sind `NaN`. */
class BandSignals(
    /** Beginn, Sekunden seit 1970 (Uhr des Handys). */
    val start: Double,
    val rate: Double,
    /** Gesamtbeschleunigung, g. */
    val phoneG: FloatArray,
    val bandG: FloatArray,
    /** Drehung um die Senkrechte, °/s, positiv = nach links. */
    val phoneTurn: FloatArray,
    val bandTurn: FloatArray,
    /** Neigung des Beins nach vorne, Grad gegen den Stand (positiv = Richtung Zehen, wenn das Display eher nach vorne als nach hinten zeigt). */
    val lean: FloatArray,
    /** Oberkörper gegen Bein verdreht, Grad, positiv = Oberkörper weiter links. */
    val twist: FloatArray,
) {
    val size: Int get() = phoneG.size
    val duration: Double get() = size / rate
}

data class BandReport(
    val duration: Double,
    val accelerationRate: Double,
    val gyroscopeRate: Double,
    /** Fehlende Zeit, Anteil 0–1, und die längsten Aussetzer. */
    val missing: Double,
    val gaps: List<Gap>,
    /** Pakete, die laut Zähler fehlen; null = kein Zähler lesbar. */
    val lostPackets: Int?,
    val packets: Int,
    val reconnects: Int,
    /** Schwankung der Übertragung gegenüber dem schnellsten Paket, s. */
    val jitterMedian: Double,
    val jitterP95: Double,
    /** So viel laufen die beiden Uhren je Stunde auseinander, s; null = Aufnahme zu kurz. */
    val clockDrift: Double?,
    /** Die Uhr des Bands ist unterwegs gesprungen: Der Abgleich stimmt dann nur für einen Teil. */
    val clockJumps: Int,
    val sync: Sync?,
    /** Rohdaten vom Handy vorhanden. */
    val hasPhone: Boolean,
    /** Beschleunigung des Bands in Ruhe, g (soll 1). */
    val restG: Double?,
    /** Es gab einen ruhigen Stand als Nullpunkt der Neigung. */
    val hasNeutral: Boolean,
    /** So weit liegen die ruhigen Stände (erste drei Minuten) auseinander, Grad; null = weniger als zwei. */
    val neutralSpread: Double?,
    /** Wie gut Gyroskop und Beschleunigung des Bands zusammenpassen, −1…1; null = zu wenig gekippt. Negativ = Drehsinn war umgekehrt und wurde gedreht. */
    val axisAgreement: Double?,
    /** So weit ist das Display aus der Fahrtrichtung des Knies zur Seite gedreht, Grad (−90…90); null = zu wenig gekippt, dann gilt 0. */
    val mountAngle: Double?,
) {
    /** Die Drehachsen des Bands stimmen nicht mit der Beschleunigung überein: Neigung und Drehung sind dann unbrauchbar. */
    val axesDisagree: Boolean get() = axisAgreement?.let { abs(it) < 0.4 } ?: false

    /** Der Nullpunkt schwankt so stark wie die Neigung, ab der Zehen oder Fersen zählen. */
    val neutralUnsure: Boolean get() = !hasNeutral || (neutralSpread ?: 0.0) >= BandTuning().leanAngle

    data class Gap(/** Sekunden seit 1970 (Handy). */ val time: Double, val length: Double)

    data class Sync(
        /** Ähnlichkeit der Stöße, 0–1. */
        val correlation: Double,
        /** Streuung zwischen den Abschnitten, s. */
        val spread: Double,
        val reliable: Boolean,
        /** Zeit von der Bewegung bis zum Handy, s: Mitte und 95 %. Nur aussagekräftig, wenn [reliable]. */
        val delayMedian: Double,
        val delayP95: Double,
        val windows: Int,
    )

    enum class Grade { GOOD, FAIR, POOR }

    val rateGrade: Grade get() = min(accelerationRate, gyroscopeRate).let { if (it >= 45) Grade.GOOD else if (it >= 25) Grade.FAIR else Grade.POOR }
    val gapGrade: Grade get() = if (missing <= 0.01) Grade.GOOD else if (missing <= 0.05) Grade.FAIR else Grade.POOR
    val syncGrade: Grade
        get() {
            val s = sync ?: return Grade.POOR
            return if (!s.reliable || clockJumps > 0) Grade.POOR else if (s.spread <= 0.03) Grade.GOOD else if (s.spread <= 0.06) Grade.FAIR else Grade.POOR
        }
    val overall: Grade get() = maxOf(rateGrade, gapGrade, syncGrade)
}

/** Was in einem Abschnitt (Abfahrt oder ganze Aufnahme) zusammen zu sehen ist. */
data class BandSection(
    /** Zeit mit Daten von beiden Geräten, s. */
    val covered: Double,
    /** Anteile der Zeit, 0–1. */
    val forwardShare: Double,
    val backwardShare: Double,
    val leanChanges: Int,
    /** 95 % der Zeit ist der Oberkörper höchstens so weit gegen das Bein verdreht, Grad. */
    val twistP95: Double?,
    /** So viel früher als das Bein dreht der Oberkörper, s (negativ = später); null = Drehungen zu verschieden. */
    val upperBodyLead: Double?,
    val turnCorrelation: Double?,
    /** Stärkste Stöße (99 %), g. */
    val phonePeakG: Double?,
    val bandPeakG: Double?,
    /** Rütteln am Bein im Verhältnis zur Brust. */
    val shakeRatio: Double?,
)

class BandResult(val report: BandReport, val signals: BandSignals)

/**
 * Bringt Handy (Brust) und Band (Bein) auf eine gemeinsame Zeit und misst, wie gut die Banddaten sind.
 *
 * Zeit: Ein Paket trägt nur die Uhr des Bands. Die schnellsten Pakete ergeben den Gang beider Uhren, der feste Rest (Laufzeit)
 * kommt aus dem Vergleich der Stöße, die beide Geräte im selben Moment spüren.
 */
class BandAnalyzer(private val tuning: BandTuning = BandTuning()) {

    fun analyze(bandFile: File, imuFile: File?): BandResult? {
        val acc = Track(BandSensor.ACCELERATION)
        val gyro = Track(BandSensor.GYROSCOPE)
        var reconnects = -1
        BandFile.read(bandFile, onEvent = { if (it.text == "verbunden") reconnects++ }) { p ->
            when (p.sensor) { BandSensor.ACCELERATION -> acc.add(p); BandSensor.GYROSCOPE -> gyro.add(p) }
        }
        return analyze(acc, gyro, max(0, reconnects), imuFile?.takeIf { it.exists() })
    }

    /** Alle Pakete eines Sensors, Messungen am Stück. */
    private class Track(val sensor: Int) {
        val band = LongList(); val phone = LongList(); val counter = LongList()
        val first = LongList(); val count = LongList()
        var values = ShortArray(3 * 4096); var size = 0
        var jumps = 0

        fun add(p: BandPacket) {
            val last = if (band.size > 0) band[band.size - 1] else null
            if (last != null && p.bandTime <= last) {
                if (last - p.bandTime < 2_000) return   // doppelt oder überholt
                jumps++
            } else if (last != null && abs((p.bandTime - last) - (p.phoneTime - phone[phone.size - 1])) > 10_000) jumps++
            band.add(p.bandTime); phone.add(p.phoneTime); counter.add(p.counter ?: -1)
            first.add((size / 3).toLong()); count.add(p.count.toLong())
            if (size + p.values.size > values.size) values = values.copyOf(max(values.size * 2, size + p.values.size))
            p.values.copyInto(values, size); size += p.values.size
        }

        val packets get() = band.size

        /** Abstand zweier Messungen, s: aus den Paketen, die lückenlos aufeinander folgen. */
        val step: Double by lazy {
            val each = (1 until packets).filter { count[it] > 0 }.map { (band[it] - band[it - 1]).toDouble() / count[it] }.filter { it > 0 && it < 200 }
            if (each.isEmpty()) return@lazy 0.01
            val m = percentile(each, 0.5)
            var time = 0.0; var n = 0L
            for (i in 1 until packets) {
                val d = (band[i] - band[i - 1]).toDouble()
                if (count[i] > 0 && d / count[i] in m * 0.8..m * 1.25) { time += d; n += count[i] }
            }
            if (n > 0) time / n / 1000 else m / 1000
        }
    }

    private fun analyze(acc: Track, gyro: Track, reconnects: Int, imuFile: File?): BandResult? {
        if (acc.packets < 5) return null
        val clock = clock(acc)
        // Ohne Laufzeit: Zeitpunkt, zu dem das schnellste Paket angekommen wäre.
        fun arrival(ms: Long) = ms / 1000.0 + clock.at(ms)
        val phone = imuFile?.let { readPhone(it) }
        val from = phone?.start ?: (arrival(acc.band[0]) - 1)
        val until = phone?.let { it.start + it.g.size / tuning.rate } ?: (arrival(acc.band[acc.packets - 1]) + 1)
        val n = ((until - from) * tuning.rate).toInt()
        if (n < tuning.rate || n > 16 * 3600 * tuning.rate) return null

        val coarse = FloatArray(n) { Float.NaN }
        resample(acc, from, n, BandSensor.ACCELERATION_G, { arrival(it) }) { i, x, y, z -> coarse[i] = sqrt(x * x + y * y + z * z).toFloat() }
        val found = phone?.let { sync(it.g, coarse) }
        val delay = found?.delay ?: 0.0
        fun time(ms: Long) = arrival(ms) - delay

        val excess = (0 until acc.packets).map { (acc.phone[it] - acc.band[it]) / 1000.0 - clock.at(acc.band[it]) }.sorted()
        val sync = found?.let {
            BandReport.Sync(it.correlation, it.spread, it.reliable, percentile(excess, 0.5, sorted = true) + delay, percentile(excess, 0.95, sorted = true) + delay, it.windows)
        }

        val gaps = ArrayList<BandReport.Gap>()
        for (i in 1 until acc.packets) {
            val hole = (acc.band[i] - acc.band[i - 1]) / 1000.0 - acc.count[i] * acc.step
            if (hole > tuning.gap) gaps += BandReport.Gap(time(acc.band[i - 1]), hole)
        }
        val span = max((acc.band[acc.packets - 1] - acc.band[0]) / 1000.0, 1e-3)
        val signals = signals(acc, gyro, phone, from, n, ::time)
        return BandResult(
            BandReport(
                duration = span,
                accelerationRate = 1 / acc.step, gyroscopeRate = if (gyro.packets < 5) 0.0 else 1 / gyro.step,
                missing = (gaps.sumOf { it.length } / span).coerceIn(0.0, 1.0), gaps = gaps.sortedByDescending { it.length },
                lostPackets = lost(acc), packets = acc.packets + gyro.packets, reconnects = reconnects,
                jitterMedian = percentile(excess, 0.5, sorted = true), jitterP95 = percentile(excess, 0.95, sorted = true),
                clockDrift = clock.slope?.times(3600), clockJumps = acc.jumps, sync = sync, hasPhone = phone != null,
                restG = signals.restG, hasNeutral = signals.hasNeutral, neutralSpread = signals.neutralSpread, axisAgreement = signals.agreement, mountAngle = signals.mount?.let { it * 180 / PI },
            ),
            signals.curves,
        )
    }

    /** Handyzeit minus Bandzeit der schnellsten Pakete, als Gerade über die Aufnahme (die Uhren laufen verschieden schnell). */
    private class Clock(val origin: Long, val base: Double, val slope: Double?) {
        fun at(ms: Long): Double = base + (slope ?: 0.0) * (ms - origin) / 1000.0
    }

    private fun clock(t: Track): Clock {
        val origin = t.band[0]
        fun offset(i: Int) = (t.phone[i] - t.band[i]) / 1000.0
        // Schnellstes Paket je 30 s
        val points = ArrayList<Pair<Double, Double>>()
        var window = -1L
        for (i in 0 until t.packets) {
            val w = Math.floorDiv(t.band[i] - origin, 30_000L)
            val x = (t.band[i] - origin) / 1000.0
            if (w != window) { window = w; points += x to offset(i) } else if (offset(i) < points.last().second) points[points.lastIndex] = x to offset(i)
        }
        val slope = if (t.jumps == 0 && points.last().first >= 180) {
            val some = if (points.size <= 300) points else points.filterIndexed { i, _ -> i % (points.size / 300 + 1) == 0 }
            val slopes = ArrayList<Double>()
            for (i in some.indices) for (j in i + 1 until some.size) if (some[j].first - some[i].first >= 60) slopes += (some[j].second - some[i].second) / (some[j].first - some[i].first)
            slopes.takeIf { it.isNotEmpty() }?.let { percentile(it, 0.5) }
        } else null
        return Clock(origin, points.minOf { it.second - (slope ?: 0.0) * it.first }, slope)
    }

    private fun lost(t: Track): Int? {
        val steps = (1 until t.packets).mapNotNull { i -> if (t.counter[i] < 0 || t.counter[i - 1] < 0) null else t.counter[i] - t.counter[i - 1] }.filter { it > 0 }
        if (steps.size < 5) return null
        val usual = steps.sorted()[steps.size / 2]
        return steps.sumOf { s -> Math.round(s.toDouble() / usual).let { if (it in 2..1000) it - 1 else 0 } }.toInt()
    }

    /** Verteilt die Messungen jedes Pakets rückwärts vom Zeitstempel und rechnet sie linear auf das Raster um. */
    private inline fun resample(t: Track, from: Double, n: Int, scale: Double, time: (Long) -> Double, put: (Int, Double, Double, Double) -> Unit) {
        var lastT = Double.NaN; var lx = 0.0; var ly = 0.0; var lz = 0.0
        for (p in 0 until t.packets) {
            val end = time(t.band[p])
            val c = t.count[p].toInt()
            for (k in 0 until c) {
                val o = ((t.first[p].toInt() + k) * 3)
                if (!BandSensor.isValid(t.values[o], t.values[o + 1], t.values[o + 2])) continue
                val at = end - (c - 1 - k) * t.step
                val x = t.values[o] * scale; val y = t.values[o + 1] * scale; val z = t.values[o + 2] * scale
                if (!lastT.isNaN() && at > lastT) {
                    if (at - lastT <= max(0.05, 2.5 * t.step)) {
                        var i = kotlin.math.ceil((lastT - from) * tuning.rate).toInt()
                        while (i <= (at - from) * tuning.rate) {
                            if (i in 0 until n) {
                                val f = ((from + i / tuning.rate - lastT) / (at - lastT)).coerceIn(0.0, 1.0)
                                put(i, lx + (x - lx) * f, ly + (y - ly) * f, lz + (z - lz) * f)
                            }
                            i++
                        }
                    }
                } else if (!lastT.isNaN() && lastT - at < 1) continue   // Zeitstempel ruckeln: nie rückwärts
                lastT = at; lx = x; ly = y; lz = z
            }
        }
    }

    // Handy

    private class Phone(val start: Double, val g: FloatArray, val turn: FloatArray)

    private fun readPhone(file: File): Phone? {
        val head = ArrayList<ImuBatch>()
        var first = Double.NaN; var last = Double.NaN
        forEachBatch(file) { b ->
            if (b.samples.isEmpty()) return@forEachBatch
            if (first.isNaN()) first = b.date(b.samples.first())
            last = b.date(b.samples.last())
            if (head.size < 60) head += b
        }
        if (first.isNaN() || last - first < 2 || last - first > 16 * 3600) return null
        val convention = QuaternionConvention.detect(head.flatMap { it.samples })
        val n = ((last - first) * tuning.rate).toInt() + 1
        val g = FloatArray(n) { Float.NaN }
        val turn = FloatArray(n) { Float.NaN }
        var lt = Double.NaN; var lg = 0.0; var lw = 0.0
        forEachBatch(file) { b ->
            for (s in b.samples) {
                val at = b.date(s)
                val a = s.f.length
                val w = -s.w.dot(convention.gravity(s.q)) * 180 / PI
                if (!lt.isNaN() && at > lt && at - lt <= 0.1) {
                    var i = kotlin.math.ceil((lt - first) * tuning.rate).toInt()
                    while (i <= (at - first) * tuning.rate) {
                        if (i in 0 until n) {
                            val f = ((first + i / tuning.rate - lt) / (at - lt)).coerceIn(0.0, 1.0)
                            g[i] = (lg + (a - lg) * f).toFloat(); turn[i] = (lw + (w - lw) * f).toFloat()
                        }
                        i++
                    }
                }
                if (lt.isNaN() || at > lt) { lt = at; lg = a; lw = w }
            }
        }
        return Phone(first, g, turn)
    }

    /** Liest `.skimotion` blockweise: Ein ganzer Skitag mit 100 Hz sind über 90 MB. */
    private fun forEachBatch(file: File, body: (ImuBatch) -> Unit) {
        DataInputStream(file.inputStream().buffered(1 shl 16)).use { input ->
            val header = ByteArray(ImuFileCodec.HEADER_SIZE)
            if (input.readNBytesCompat(header) < header.size) return
            val intro = ByteArray(5)
            while (input.readNBytesCompat(intro) == 5) {
                val length = ByteBuffer.wrap(intro, 1, 4).order(ByteOrder.LITTLE_ENDIAN).int
                if (length < 20 || length > 5_000_000) return
                val block = ByteArray(header.size + 5 + length)
                header.copyInto(block); intro.copyInto(block, header.size)
                val payload = ByteArray(length)
                if (input.readNBytesCompat(payload) < length) return
                payload.copyInto(block, header.size + 5)
                ImuFileCodec.forEachBlock(block) { body(it); true }
            }
        }
    }

    /** `readNBytes` gibt es auf Android erst ab API 33. */
    private fun DataInputStream.readNBytesCompat(into: ByteArray): Int {
        var n = 0
        while (n < into.size) { val r = read(into, n, into.size - n); if (r < 0) break; n += r }
        return n
    }

    // Zeitabgleich

    private class Found(val delay: Double, val correlation: Double, val spread: Double, val reliable: Boolean, val windows: Int)

    /** Sucht die Verschiebung, bei der die Stöße beider Geräte am besten zusammenfallen. */
    private fun sync(phone: FloatArray, band: FloatArray): Found? {
        val p = shocks(phone); val b = shocks(band)
        val len = (tuning.syncWindow * tuning.rate).toInt()
        val lo = (tuning.minDelay * tuning.rate).toInt(); val hi = (tuning.maxDelay * tuning.rate).toInt()
        val candidates = ArrayList<Pair<Int, Double>>()
        var s = max(0, -lo)
        while (s + len + hi <= p.size) {
            if (coverage(phone, s, len) > 0.95 && coverage(band, s, len + hi) > 0.95) {
                val e = min(rms(p, s, len), rms(b, s, len))
                if (e >= tuning.syncEnergy) candidates += s to e
            }
            s += len / 2
        }
        if (candidates.isEmpty()) return null
        val chosen = candidates.sortedByDescending { it.second }.take(tuning.syncWindows).map { it.first }
        val curves = chosen.map { w -> DoubleArray(hi - lo + 1) { k -> pearson(p, w, b, w + lo + k, len) } }
        val mean = DoubleArray(hi - lo + 1) { k -> curves.sumOf { it[k] } / curves.size }
        val best = mean.indices.maxBy { mean[it] }
        val near = (0.15 * tuning.rate).toInt()
        val second = mean.indices.filter { abs(it - best) > near }.maxOfOrNull { mean[it] } ?: 0.0
        val local = (0.1 * tuning.rate).toInt()
        val each = curves.map { c -> (max(0, best - local)..min(c.lastIndex, best + local)).maxBy { c[it] } }
        val spread = percentile(each.map { abs(it - best).toDouble() }, 0.5) / tuning.rate
        // Zwischen zwei Rasterpunkten: Scheitel der Parabel
        val fine = if (best in 1 until mean.lastIndex) {
            val d = mean[best - 1] - 2 * mean[best] + mean[best + 1]
            if (d < 0) (0.5 * (mean[best - 1] - mean[best + 1]) / d).coerceIn(-0.5, 0.5) else 0.0
        } else 0.0
        val edge = best == 0 || best == mean.lastIndex
        val reliable = !edge && mean[best] >= tuning.syncCorrelation && mean[best] - second >= tuning.syncMargin
        return Found((lo + best + fine) / tuning.rate, mean[best], spread, reliable, chosen.size)
    }

    /** Abweichung von 1 g, gekappt (ein Sturz soll nicht alles entscheiden) und über 50 ms geglättet. */
    private fun shocks(g: FloatArray): FloatArray {
        val x = FloatArray(g.size) { if (g[it].isNaN()) 0f else (g[it] - 1f).coerceIn(-1f, 2f) }
        val out = FloatArray(x.size)
        for (i in x.indices) { var sum = 0f; var n = 0; for (k in max(0, i - 2)..min(x.lastIndex, i + 2)) { sum += x[k]; n++ }; out[i] = sum / n }
        return out
    }

    // Gemeinsame Kurven

    private class Curves(val curves: BandSignals, val restG: Double?, val hasNeutral: Boolean, val neutralSpread: Double?, val agreement: Double?, val mount: Double?)

    private fun signals(acc: Track, gyro: Track, phone: Phone?, from: Double, n: Int, time: (Long) -> Double): Curves {
        fun empty() = FloatArray(n) { Float.NaN }
        val ax = empty(); val ay = empty(); val az = empty(); val wx = empty(); val wy = empty(); val wz = empty()
        resample(acc, from, n, BandSensor.ACCELERATION_G, time) { i, x, y, z -> ax[i] = x.toFloat(); ay[i] = y.toFloat(); az[i] = z.toFloat() }
        resample(gyro, from, n, BandSensor.GYROSCOPE_RAD, time) { i, x, y, z -> wx[i] = x.toFloat(); wy[i] = y.toFloat(); wz[i] = z.toFloat() }
        val agreement = axisAgreement(ax, ay, az, wx, wy, wz)
        if (agreement != null && agreement < -0.4) for (i in 0 until n) { wx[i] = -wx[i]; wy[i] = -wy[i]; wz[i] = -wz[i] }
        val uy = empty(); val uz = empty()   // Senkrechte in den Achsen des Bands
        val g = empty(); val turn = empty(); val lean = empty(); val twist = empty()
        val dt = 1 / tuning.rate
        var up: Vector3? = null
        var bias = Vector3.ZERO
        var quiet = 0
        val rest = ArrayList<Double>(); val still = ArrayList<Int>()
        for (i in 0 until n) {
            if (ax[i].isNaN()) { up = null; quiet = 0; continue }
            val a = Vector3(ax[i].toDouble(), ay[i].toDouble(), az[i].toDouble())
            val size = a.length
            g[i] = size.toFloat()
            if (wx[i].isNaN() || size < 1e-3) { up = null; quiet = 0; continue }
            val raw = Vector3(wx[i].toDouble(), wy[i].toDouble(), wz[i].toDouble())
            val calm = abs(size - 1) < 0.06 && raw.length < 0.12
            quiet = if (calm) quiet + 1 else 0
            if (quiet > tuning.rate / 2) {
                bias += (raw - bias) * (dt / 3)   // Nullpunkt des Gyroskops im Stand nachführen
                if (rest.size < 20_000) rest += size
            }
            val w = raw - bias
            // Senkrechte im Band: mit dem Gyroskop mitdrehen, langsam zur gemessenen Schwerkraft ziehen
            var u = up ?: (a * (1 / size))
            u += u.cross(w) * dt
            if (abs(size - 1) < 0.15) u += (a * (1 / size) - u) * (dt / 2)
            u *= 1 / u.length
            up = u
            turn[i] = (w.dot(u) * 180 / PI).toFloat()
            uy[i] = u.y.toFloat(); uz[i] = u.z.toFloat()
            // Nullpunkt: ruhiger Stand mit dem Unterschenkel senkrecht (x = Längsachse), in den ersten drei Minuten
            if (quiet > tuning.rate && abs(u.x) > 0.8 && i < 180 * tuning.rate) still += i
        }
        val mount = mount(uy, uz)
        val fy = sin(mount ?: 0.0); val fz = cos(mount ?: 0.0)   // vorne, in den Achsen des Bands
        for (i in 0 until n) if (!uy[i].isNaN()) lean[i] = (-asin((uy[i] * fy + uz[i] * fz).coerceIn(-1.0, 1.0)) * 180 / PI).toFloat()
        // Jeder Stand zählt gleich viel: Ein langer, durchgestreckter am Anfang würde sonst alles Weitere zu „Zehen“ machen.
        val stands = ArrayList<ArrayList<Double>>()
        for ((k, i) in still.withIndex()) {
            if (k == 0 || still[k - 1] != i - 1) stands += ArrayList<Double>()
            stands.last() += lean[i].toDouble()
        }
        val middles = stands.filter { it.size >= tuning.rate / 4 }.map { percentile(it, 0.5) }
        val hasNeutral = middles.isNotEmpty() && still.size >= 2 * tuning.rate
        val neutralSpread = if (hasNeutral && middles.size >= 2) middles.max() - middles.min() else null
        val neutral = if (hasNeutral) percentile(middles, 0.5) else percentile(lean.filter { !it.isNaN() }.map { it.toDouble() }, 0.5)
        for (i in 0 until n) lean[i] -= neutral.toFloat()
        val pg = phone?.g ?: empty(); val pt = phone?.turn ?: empty()
        var angle = 0.0
        for (i in 0 until n) {
            if (pt.getOrElse(i) { Float.NaN }.isNaN() || turn[i].isNaN()) { angle = 0.0; continue }
            angle += (pt[i] - turn[i]) * dt - angle * dt / tuning.twistMemory
            twist[i] = angle.toFloat()
        }
        return Curves(BandSignals(from, tuning.rate, pg.copyOf(n), g, pt.copyOf(n), turn, lean, twist), if (rest.isEmpty()) null else percentile(rest, 0.5), hasNeutral, neutralSpread, agreement, mount)
    }

    /**
     * Ein Unterschenkel kippt fast nur nach vorne und hinten. Aus der Richtung, in die die Senkrechte im Band dabei wandert, folgt, wo
     * vorne ist, egal wie weit das Band zur Seite gedreht sitzt. Ob das Display eher nach vorne oder nach hinten zeigt, bleibt offen;
     * angenommen wird vorne.
     */
    private fun mount(uy: FloatArray, uz: FloatArray): Double? {
        val each = (tuning.rate / 10).toInt().coerceAtLeast(1)
        var n = 0; var yy = 0.0; var zz = 0.0; var yz = 0.0
        for (i in each until uy.size step each) {
            val y = (uy[i] - uy[i - each]).toDouble(); val z = (uz[i] - uz[i - each]).toDouble()
            if (y.isNaN() || z.isNaN()) continue
            n++; yy += y * y; zz += z * z; yz += y * z
        }
        if (n < 100 || sqrt((yy + zz) / n) * tuning.rate / each * 180 / PI < tuning.mountMotion) return null
        val apart = sqrt((yy - zz) * (yy - zz) + 4 * yz * yz)
        if ((1 + apart / (yy + zz)) / 2 < tuning.mountShare) return null
        return atan2(2 * yz, zz - yy) / 2   // von der Displaynormalen aus, −90…90°
    }

    /**
     * Dreht sich das Band, muss die Schwerkraft in seinen Achsen so wandern, wie es das Gyroskop sagt. Vergleicht beides über je
     * eine halbe Sekunde: Achsen und Drehsinn des Bands sind nirgends dokumentiert.
     */
    private fun axisAgreement(ax: FloatArray, ay: FloatArray, az: FloatArray, wx: FloatArray, wy: FloatArray, wz: FloatArray): Double? {
        val half = (tuning.rate / 2).toInt()
        var ss = 0.0; var pp = 0.0; var sp = 0.0; var used = 0
        fun direction(i: Int): Vector3? {
            val a = Vector3(ax[i].toDouble(), ay[i].toDouble(), az[i].toDouble())
            return if (abs(a.length - 1) < 0.08) a * (1 / a.length) else null   // NaN fällt hier auch heraus
        }
        var i = 0
        while (i + half < ax.size) {
            val u = direction(i); val v = direction(i + half)
            if (u != null && v != null) {
                var p = u
                for (k in i until i + half) p += p.cross(Vector3(wx[k].toDouble(), wy[k].toDouble(), wz[k].toDouble())) * (1 / tuning.rate)
                val seen = v - u; val said = p - u
                if (said.length.let { it > 0.07 && it < 1.5 }) { ss += seen.dot(seen); pp += said.dot(said); sp += seen.dot(said); used++ }
            }
            i += half
        }
        return if (used < 10 || ss <= 0) null else sp / sqrt(ss * pp)
    }

    /** Kennzahlen eines Abschnitts. [from] und [to] in Sekunden seit 1970. */
    fun section(s: BandSignals, from: Double, to: Double, flipped: Boolean = false): BandSection {
        val a = ((from - s.start) * s.rate).toInt().coerceIn(0, s.size)
        val b = ((to - s.start) * s.rate).toInt().coerceIn(a, s.size)
        var forward = 0; var backward = 0; var known = 0; var both = 0; var changes = 0; var side = 0
        for (i in a until b) {
            if (!s.twist[i].isNaN()) both++
            val v = s.lean[i] * (if (flipped) -1 else 1)
            if (v.isNaN()) continue
            known++
            if (v > tuning.leanAngle) { forward++; if (side == -1) changes++; side = 1 }
            if (v < -tuning.leanAngle) { backward++; if (side == 1) changes++; side = -1 }
        }
        val twists = (a until b).mapNotNull { s.twist[it].takeIf { v -> !v.isNaN() }?.let { v -> abs(v).toDouble() } }
        val lead = lead(s, a, b)
        val shakePhone = shake(s.phoneG, a, b); val shakeBand = shake(s.bandG, a, b)
        return BandSection(
            covered = both / s.rate,
            forwardShare = forward.toDouble() / max(known, 1), backwardShare = backward.toDouble() / max(known, 1), leanChanges = changes,
            twistP95 = if (twists.size < s.rate * 5) null else percentile(twists, 0.95),
            upperBodyLead = lead?.first?.takeIf { lead.second >= tuning.leadCorrelation }, turnCorrelation = lead?.second,
            phonePeakG = peak(s.phoneG, a, b), bandPeakG = peak(s.bandG, a, b),
            shakeRatio = if (shakePhone != null && shakeBand != null && shakePhone > 1e-3) shakeBand / shakePhone else null,
        )
    }

    /** Verschiebung (s) und Ähnlichkeit der beiden Drehungen; positiv = Oberkörper zuerst. Auf 20 Hz, das reicht für Kurven. */
    private fun lead(s: BandSignals, a: Int, b: Int): Pair<Double, Double>? {
        val each = (s.rate / 20).toInt().coerceAtLeast(1)
        val m = (b - a) / each
        if (m < 200) return null
        fun slow(x: FloatArray) = FloatArray(m) { i ->
            var sum = 0f; var n = 0
            for (k in a + i * each until a + (i + 1) * each) if (!x[k].isNaN()) { sum += x[k]; n++ }
            if (n == 0) 0f else sum / n
        }
        val p = slow(s.phoneTurn); val q = slow(s.bandTurn)
        val reach = 20   // ± 1 s
        val len = m - 2 * reach
        val best = (-reach..reach).map { it to pearson(p, reach, q, reach + it, len) }.maxBy { it.second }
        return best.first / 20.0 to best.second
    }

    private fun peak(x: FloatArray, a: Int, b: Int): Double? {
        val v = (a until b).mapNotNull { x[it].takeIf { f -> !f.isNaN() }?.toDouble() }
        return if (v.size < 100) null else percentile(v, 0.99)
    }

    /** Schnelle Anteile der Beschleunigung (Unterschied zur vorigen Messung), g. */
    private fun shake(x: FloatArray, a: Int, b: Int): Double? {
        var sum = 0.0; var n = 0
        for (i in a + 1 until b) { val d = x[i] - x[i - 1]; if (!d.isNaN()) { sum += d * d; n++ } }
        return if (n < 100) null else sqrt(sum / n)
    }

    private fun coverage(x: FloatArray, from: Int, len: Int): Double {
        if (from < 0 || from + len > x.size) return 0.0
        var n = 0
        for (i in from until from + len) if (!x[i].isNaN()) n++
        return n.toDouble() / len
    }

    private fun rms(x: FloatArray, from: Int, len: Int): Double {
        var s = 0.0; var q = 0.0
        for (i in from until from + len) { s += x[i]; q += x[i] * x[i] }
        return sqrt(max(0.0, q / len - (s / len) * (s / len)))
    }

    private fun pearson(x: FloatArray, xo: Int, y: FloatArray, yo: Int, len: Int): Double {
        if (xo < 0 || yo < 0 || xo + len > x.size || yo + len > y.size) return 0.0
        var sx = 0.0; var sy = 0.0; var xx = 0.0; var yy = 0.0; var xy = 0.0
        for (i in 0 until len) {
            val u = x[xo + i].toDouble(); val v = y[yo + i].toDouble()
            sx += u; sy += v; xx += u * u; yy += v * v; xy += u * v
        }
        val vx = xx - sx * sx / len; val vy = yy - sy * sy / len
        return if (vx <= 1e-9 || vy <= 1e-9) 0.0 else (xy - sx * sy / len) / sqrt(vx * vy)
    }
}

internal class LongList {
    private var data = LongArray(1024)
    var size = 0
        private set
    fun add(v: Long) { if (size == data.size) data = data.copyOf(size * 2); data[size++] = v }
    operator fun get(i: Int): Long = data[i]
}

internal fun percentile(values: List<Double>, p: Double, sorted: Boolean = false): Double {
    if (values.isEmpty()) return 0.0
    val v = if (sorted) values else values.sorted()
    val x = p * (v.size - 1)
    val i = x.toInt()
    return if (i + 1 >= v.size) v.last() else v[i] + (v[i + 1] - v[i]) * (x - i)
}
