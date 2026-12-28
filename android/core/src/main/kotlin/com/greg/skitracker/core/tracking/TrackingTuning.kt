package com.greg.skitracker.core.tracking

import com.greg.skitracker.core.power.PowerPolicy
import com.greg.skitracker.core.sensors.MotionTuning
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Alle Schwellwerte für Filter und Fusion an einer Stelle (Werte aus iOS `TrackingTuning`).
 * Wird mit dem Engine-Zustand gespeichert; fehlende Felder bekommen beim Lesen den Standardwert.
 */
@Serializable
data class TrackingTuning(
    /** GPS-Punkte mit schlechterer Genauigkeit (m) werden verworfen. */
    val maxHorizontalAccuracy: Double = 25.0,
    /**
     * Bis hier zählt ein grober Ort, m, wenn so lange kein besserer kam, s, und das Doppler-Tempo verlässlich ist. Sonst ginge bei
     * dauernd schlechtem Empfang (tief in der Jacke, Gondel, Wald) der ganze Tag verloren.
     * DEVICE-VERIFY: bisher nur mit künstlich verschlechterten Replays geprüft.
     */
    val maxCoarseAccuracy: Double = 60.0,
    val coarseAfter: Double = 3.0,
    /** Schneller als das (m/s) zwischen zwei Punkten = Sprung/Ausreißer. */
    val maxPlausibleSpeed: Double = 45.0,
    /** Unter dieser Geschwindigkeit (m/s) gilt man als stehend. */
    val stationarySpeed: Double = 1.0,
    /** Doppler-Geschwindigkeit nur nutzen, wenn ihre Genauigkeit besser ist (m/s). */
    val maxSpeedAccuracy: Double = 2.0,
    /** So stark (m/s²) kann man beim Skifahren höchstens beschleunigen bzw. bremsen ([SpeedGate]). Beschleunigen begrenzt
     *  die Schwerkraft (45° ≈ 7 m/s²); beim Bremsen lässt der Wert auch harte Stürze durch. */
    val maxAcceleration: Double = 8.0,
    val maxDeceleration: Double = 25.0,
    /** Ein unmöglicher Tempo-Sprung zählt erst, wenn so viele Messungen hintereinander zueinander passen. */
    val speedOutlierConfirmations: Int = 3,
    /** Nach einer längeren Lücke (s) lässt sich ein Sprung nicht mehr beurteilen. */
    val maxSpeedCheckGap: Double = 5.0,
    /** Kommt so lange (s) kein GPS-Punkt, bleibt der Tacho nicht auf dem letzten Wert stehen: Weiter als
     *  [speedHoldDistance] (m) ist man in der Zeit nicht gekommen, sonst gäbe es einen Punkt. */
    val speedHoldTime: Double = 4.0,
    val speedHoldDistance: Double = 20.0,
    /** Ohne Doppler: Tempo aus den Positionen über so viele Sekunden, sonst wird GPS-Zittern zu Tempo und Strecke. */
    val positionSpeedWindow: Double = 10.0,
    /** Höchstgeschwindigkeit zählt erst nach so vielen Punkten in Folge. */
    val maxSpeedConsecutiveSamples: Int = 3,
    /** Glättung der angezeigten Geschwindigkeit (0…1). */
    /**
     * Wie schnell sich das Tempo beim Skifahren von selbst ändert (m/s je √s): Gewicht der neuen Messung gegen die alten
     * (`SpeedEstimator`). 1,5 trifft in den Fusions-Replays das wahre Tempo bei gutem Empfang auf 0,15 m/s.
     */
    val speedProcessNoise: Double = 1.5,
    /** Genauigkeit des Tempos aus Positionen statt Doppler, m/s. */
    val positionSpeedAccuracy: Double = 1.5,
    /** Ein Ort nach einem „unmöglichen“ Sprung gilt, wenn so viele Punkte hintereinander zueinander passen. */
    val jumpConfirmations: Int = 3,
    /**
     * War der alte Ort gut belegt (so viele Punkte seit dem letzten Sprung), muss der neue zusätzlich so lange (s) halten:
     * Eine Reflexion dauert oft nur Sekunden und machte sonst Zacken quer über die Karte.
     */
    val establishedFixes: Int = 60,
    val jumpConfirmTime: Double = 10.0,
    /** Nach einem Sprung gilt der Weg zurück zum alten Ort sofort, höchstens so lange (s) danach. */
    val jumpReturnTime: Double = 300.0,
    /**
     * Kleiner Ortssprung: Der Ort bewegt sich in höchstens [hopMaxStep] s weiter als [hopSpeedFactor] × Doppler-Tempo + [hopMargin] m
     * (plus beide Ungenauigkeiten). Höchstens [maxHops] Punkte in Folge fallen weg: Bleibt der neue Ort, gilt er.
     */
    val hopMaxStep: Double = 3.0,
    val hopSpeedFactor: Double = 1.5,
    val hopMargin: Double = 10.0,
    val maxHops: Int = 1,
    /** Doppler-Tempo gegen den Weg der letzten Sekunden ([DopplerCheck]): Fenster (s), größter Abstand zweier Punkte (s) und
     *  erlaubter Unterschied (m/s). In den Replays liegen beide höchstens 1,3 m/s auseinander. */
    val dopplerCheckWindow: Double = 4.0,
    val dopplerCheckMaxStep: Double = 2.5,
    val dopplerCheckTolerance: Double = 6.0,
    /** Höhenmeter erst zählen, wenn sich die Höhe so weit (m) bewegt hat (Barometer-Modus; GPS-Modus: `vertical.gpsHysteresis`). */
    val altitudeHysteresis: Double = 2.0,
    /** Lücke (s), ab der zwei Punkte nicht mehr verbunden werden. */
    val maxGapForDistance: Double = 120.0,
    /** Absolute Höhe nur als Startwert ohne GPS nutzen, wenn ihre Genauigkeit besser ist (m). */
    val maxAbsoluteAltitudeAccuracy: Double = 20.0,
    /** Höhe: Barometer-Prüfung und GPS-Höhenfilter ([VerticalEstimator]). */
    val vertical: VerticalTuning = VerticalTuning(),
    /** Punkte, die beim Eintreffen älter sind als das (s), werden bis zum ersten frischen Punkt verworfen. */
    val maxLocationAgeAtStart: Double = 10.0,
    /** Technik-Erkennung aus den Bewegungssensoren. */
    val motion: MotionTuning = MotionTuning(),
    /** Sensorfusion je Abfahrt. */
    val fusion: com.greg.skitracker.core.fusion.FusionTuning = com.greg.skitracker.core.fusion.FusionTuning(),
    /** Schwunganalyse aus der fusionierten Bahn. */
    val turns: com.greg.skitracker.core.analysis.TurnTuning = com.greg.skitracker.core.analysis.TurnTuning(),
) {
    companion object {
        val standard = TrackingTuning()
    }
}

/** Wofür ein Tag aufgezeichnet wird. Bestimmt alle Schwellwerte und wird am Tag gespeichert. */
@Serializable
enum class TrackingMode(val raw: String) {
    /** Normaler Skitag. */
    @SerialName("ski") SKI("ski"),

    /** Testmodus zu Fuß: bergab/flach = „Abfahrt“, bergauf = „Liftfahrt“. Zählt nicht in die Statistik. */
    @SerialName("walkingTest") WALKING_TEST("walkingTest");

    val trackingTuning: TrackingTuning
        get() = when (this) {
            SKI -> TrackingTuning()
            WALKING_TEST -> TrackingTuning(
                stationarySpeed = 0.3,
                maxHorizontalAccuracy = 35.0,
                motion = MotionTuning(minLeanSpeed = 1.0),
            )
        }

    val segmentTuning: SegmentTuning
        get() = when (this) {
            SKI -> SegmentTuning()
            WALKING_TEST -> SegmentTuning(
                verticalWindow = 15.0,
                stationarySpeed = 0.35,
                liftClimbRate = 0.06,
                runSinkRate = 0.05,
                flatRunSpeed = 0.7,
                minSegmentDuration = 10.0,
                maxRunInterruption = 45.0,
                minLiftAscent = 4.0,
                minLiftDuration = 20.0,
                minRunDescent = 0.0,
                minRunMaxSpeed = 0.7,
                maxQueueDuration = 10 * 60.0,
                altitudeHysteresis = 1.0,
            )
        }

    val powerTuning: PowerPolicy.Tuning
        get() = when (this) {
            SKI -> PowerPolicy.Tuning()
            WALKING_TEST -> PowerPolicy.Tuning(
                stationarySpeed = 0.3,
                wakeSpeed = 0.6,
                wakeAltitudeChange = 2.0,
                liftClimbRate = 0.1,
                liftExitClimbRate = 0.03,
                // Zu Fuß reicht schon leichtes Bergauf (oder GPS-Rauschen) für „Lift“; gedrosselt fehlten dann ~35 s Weg
                allowsLiftThrottle = false,
            )
        }

    /** Ab diesem Tempo gilt man für den Auto-Stopp als „in Bewegung“, m/s. */
    val movementSpeed: Double get() = if (this == SKI) 1.5 else 0.5

    /** Sturz-Hinweis und „Skigebiet verlassen“ ergeben nur beim Skifahren Sinn. */
    val usesSkiSafetyRules: Boolean get() = this == SKI

    companion object {
        fun fromRaw(v: String?) = entries.firstOrNull { it.raw == v }
    }
}
