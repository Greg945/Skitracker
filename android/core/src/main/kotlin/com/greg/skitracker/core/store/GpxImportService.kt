package com.greg.skitracker.core.store

import com.greg.skitracker.core.analysis.GpxImport
import com.greg.skitracker.core.domain.SegmentKind
import com.greg.skitracker.core.sensors.LocationReading
import com.greg.skitracker.core.sensors.SensorEvent
import com.greg.skitracker.core.tracking.TrackingEngine
import com.greg.skitracker.core.tracking.TrackingMode

/** Übernimmt Skitage aus GPX-Dateien: dieselbe Kette wie bei einer Aufzeichnung (Filter, Erkennung, Zuordnung). Vorhandene Tage bleiben. */
class GpxImportService(private val store: DayStore) {
    class Source(val name: String, val read: () -> ByteArray)

    data class Outcome(
        val imported: Int = 0,
        /** Zu dieser Zeit gibt es schon einen Skitag. */
        val known: Int = 0,
        /** Keine Abfahrt darin. */
        val withoutRuns: Int = 0,
        /** Dateien, die nicht gingen, mit Grund. */
        val failed: List<String> = emptyList(),
    ) {
        val text: String
            get() = buildList {
                if (imported > 0) add(if (imported == 1) "1 Skitag übernommen." else "$imported Skitage übernommen.")
                if (known > 0) add(if (known == 1) "1 Tag war schon da." else "$known Tage waren schon da.")
                if (withoutRuns > 0) add(if (withoutRuns == 1) "1 Tag ohne Abfahrt ausgelassen." else "$withoutRuns Tage ohne Abfahrt ausgelassen.")
                addAll(failed)
            }.joinToString(" ")
    }

    /** Rechnet lange, nicht im UI-Thread aufrufen. */
    fun importFiles(files: List<Source>): Outcome {
        var outcome = Outcome()
        for (file in files) {
            try {
                for (readings in GpxImport.days(GpxImport.read(file.read()).readings)) outcome = add(readings, outcome)
            } catch (e: Exception) {
                outcome = outcome.copy(failed = outcome.failed + "${file.name}: ${e.message ?: "nicht lesbar"}")
            }
        }
        return outcome
    }

    private fun add(readings: List<LocationReading>, outcome: Outcome): Outcome {
        val start = readings.first().timestamp
        val end = readings.last().timestamp
        if (store.allDays().any { it.startDate < end && (it.endDate ?: Double.POSITIVE_INFINITY) > start }) return outcome.copy(known = outcome.known + 1)
        val engine = TrackingEngine()
        for (r in readings) engine.process(SensorEvent.Location(r))
        val points = engine.drainPoints()
        val hasRuns = points.size > 1 && store.analyzer(TrackingMode.SKI).analyze(points).segments.any { it.kind == SegmentKind.RUN }
        if (!hasRuns) return outcome.copy(withoutRuns = outcome.withoutRuns + 1)
        store.addFinished(start, engine, points)
        return outcome.copy(imported = outcome.imported + 1)
    }
}
