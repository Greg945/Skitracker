package com.greg.skitracker.core.sensors

import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.Locale

/** Ein Punkt einer Kurve: Zeit (s seit Messbeginn) und Wert. */
data class ChartPoint(val t: Double, val v: Double)

/** Laufende Statistik eines Kanals (über die ganze Messung). */
data class ChannelStats(val min: Double = Double.POSITIVE_INFINITY, val max: Double = Double.NEGATIVE_INFINITY, val sum: Double = 0.0, val count: Int = 0) {
    val mean: Double? get() = if (count > 0) sum / count else null
    val range: Pair<Double, Double>? get() = if (count > 0) min to max else null
}

/**
 * Messreihe mehrerer Kanäle für das Sensor-Labor (wie `SensorSeries.swift`): speichert alle Messungen (bis [capacity]), liefert
 * ausgedünnte Kurven fürs Diagramm und CSV zum Teilen. Fehlende Werte sind `NaN`. Nicht threadsicher.
 */
class SensorSeries(
    val channelCount: Int,
    /** Höchstens so viele Messungen; darüber fällt die ältere Hälfte weg (≈ 30 min bei 100 Hz). */
    val capacity: Int = 200_000,
) {
    /** Wachsendes Feld ohne ein Objekt je Zahl: Bei 100 Hz kommen schnell Hunderttausende zusammen. */
    private class Column {
        var data = DoubleArray(256)
        var size = 0
        fun add(v: Double) {
            if (size == data.size) data = data.copyOf(size * 2)
            data[size++] = v
        }
        fun dropFirst(n: Int) {
            data.copyInto(data, 0, n, size)
            size -= n
        }
    }

    private val time = Column()
    private val values = List(channelCount) { Column() }
    private val lows = DoubleArray(channelCount) { Double.POSITIVE_INFINITY }
    private val highs = DoubleArray(channelCount) { Double.NEGATIVE_INFINITY }
    private val sums = DoubleArray(channelCount)
    private val counts = IntArray(channelCount)

    var dropped = 0
        private set
    val count: Int get() = time.size
    val firstTime: Double? get() = if (count > 0) time.data[0] else null
    val lastTime: Double? get() = if (count > 0) time.data[count - 1] else null
    val duration: Double get() = (lastTime ?: 0.0) - (firstTime ?: 0.0)
    val latest: List<Double> get() = values.map { if (it.size > 0) it.data[it.size - 1] else Double.NaN }
    val stats: List<ChannelStats> get() = List(channelCount) { ChannelStats(lows[it], highs[it], sums[it], counts[it]) }

    /** Messungen pro Sekunde, aus den letzten bis zu 100 Messungen. */
    val rate: Double?
        get() {
            val n = minOf(count, 100)
            if (n < 2) return null
            val span = time.data[count - 1] - time.data[count - n]
            return if (span > 0) (n - 1) / span else null
        }

    fun append(at: Double, new: List<Double>) {
        time.add(at)
        for (i in 0 until channelCount) {
            val v = new.getOrElse(i) { Double.NaN }
            values[i].add(v)
            if (!v.isFinite()) continue
            lows[i] = minOf(lows[i], v)
            highs[i] = maxOf(highs[i], v)
            sums[i] += v
            counts[i]++
        }
        if (count > capacity) {
            val cut = count / 2
            time.dropFirst(cut)
            values.forEach { it.dropFirst(cut) }
            dropped += cut
        }
    }

    /**
     * Die letzten [seconds] Sekunden eines Kanals, auf höchstens [maxPoints] Punkte ausgedünnt. Je Abschnitt bleiben Minimum und
     * Maximum erhalten, damit kurze Spitzen (Stöße) sichtbar bleiben.
     */
    fun window(channel: Int, seconds: Double, maxPoints: Int = 300): List<ChartPoint> {
        val end = lastTime ?: return emptyList()
        if (channel >= channelCount) return emptyList()
        val t = time.data
        val column = values[channel].data
        val first = firstIndex(end - seconds)
        val n = count - first
        if (n <= maxPoints) return (first until count).filter { column[it].isFinite() }.map { ChartPoint(t[it], column[it]) }
        val buckets = maxOf(1, maxPoints / 2)
        val out = ArrayList<ChartPoint>(buckets * 2)
        for (b in 0 until buckets) {
            var low = -1
            var high = -1
            for (i in first + (n.toLong() * b / buckets).toInt() until first + (n.toLong() * (b + 1) / buckets).toInt()) {
                if (!column[i].isFinite()) continue
                if (low < 0 || column[i] < column[low]) low = i
                if (high < 0 || column[i] > column[high]) high = i
            }
            if (low < 0) continue
            for (i in if (low == high) listOf(low) else listOf(minOf(low, high), maxOf(low, high))) out += ChartPoint(t[i], column[i])
        }
        return out
    }

    /** CSV mit Semikolon (Excel in Deutschland) und Punkt als Dezimaltrennzeichen. [startDate]: Sekunden seit 1970. */
    fun csv(channels: List<LabChannel>, startDate: Double): String = buildString {
        append("# Skitracker Sensor-Labor, Start ").append(Instant.ofEpochSecond(startDate.toLong()).truncatedTo(ChronoUnit.SECONDS)).append('\n')
        append((listOf("Zeit (s)") + channels.take(channelCount).map { "${it.name} (${it.unit})" }).joinToString(";")).append('\n')
        val formats = List(channelCount) { "%.${channels.getOrNull(it)?.let { c -> maxOf(c.digits, 3) } ?: 4}f" }
        for (i in 0 until count) {
            append(String.format(Locale.ROOT, "%.4f", time.data[i]))
            for (c in 0 until channelCount) {
                val v = values[c].data[i]
                append(';')
                if (v.isFinite()) append(String.format(Locale.ROOT, formats[c], v))
            }
            append('\n')
        }
    }

    private fun firstIndex(atOrAfter: Double): Int {
        var lo = 0
        var hi = count
        while (lo < hi) {
            val mid = (lo + hi) / 2
            if (time.data[mid] < atOrAfter) lo = mid + 1 else hi = mid
        }
        return lo
    }
}
