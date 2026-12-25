package com.greg.skitracker.core.routing

import com.greg.skitracker.core.domain.Time
import com.greg.skitracker.core.status.LiftHours
import com.greg.skitracker.core.status.ResortStatus
import com.greg.skitracker.core.sun.SunService
import java.time.Instant
import java.time.LocalDate
import java.util.Locale
import kotlin.math.roundToInt

/** Wann man auf einer Route wo ist, und welcher Lift bis dahin schon zu sein könnte (wie `RouteTimetable.swift`, iOS 4.73). Reine Fahrzeit, ohne Anstehen. */
data class RouteTimetable(
    /** Ankunft am Ziel, Sekunden ab Mitternacht. */
    val arrival: Double,
    /** Der erste Lift, der knapp wird; danach stimmt die Route ohnehin nicht mehr. */
    val risk: Risk?,
) {
    data class Tuning(
        /** Für die Warnung (nicht für die Ankunft) dauert alles außer Liftfahrten so viel länger: Pausen, Stürze, Suchen. */
        val timeFactor: Double = 1.3,
        /** So viel früher muss man am Lift sein, s. */
        val margin: Double = 5 * 60.0,
    )

    /** Ein Lift der Route, der bis dahin zu oder fast zu ist. Zeiten in Sekunden ab Mitternacht. */
    data class Risk(
        val key: String,
        val title: String,
        val closes: Double,
        /** Voraussichtlich dort, ohne Reserve. */
        val reached: Double,
    ) {
        /** Auch ohne Reserve zu spät. */
        val isTooLate: Boolean get() = reached > closes
    }

    val riskText: String?
        get() = risk?.let { r ->
            val closes = clock(r.closes, exact = true)
            val reached = clock(r.reached)
            if (r.isTooLate) "${r.title} schließt um $closes. Du wärst erst gegen $reached dort."
            else "Knapp: ${r.title} schließt um $closes, du bist gegen $reached dort, ohne Anstehen."
        }

    companion object {
        /** 7 bis 17 Uhr. Am Abend und in der Nacht plant man für einen anderen Tag. */
        private const val OPENS = 7 * 3600.0
        private const val ENDS = 17 * 3600.0

        /**
         * [along]: schon gefahrene Strecke der Route, m. [now]: Sekunden ab Mitternacht. [closing]: Betriebsschluss je Lift in Minuten ab
         * Mitternacht; 0 (heute zu) und fehlende Lifte bleiben außen vor, darum kümmert sich die Planung. [goalKey]: Ziel der Route; ist
         * es ein Lift, endet sie an seiner Talstation, und er muss dann noch fahren.
         */
        fun of(
            route: SkiRoute, along: Double = 0.0, goalKey: String? = null, now: Double, closing: Map<String, Int>, tuning: Tuning = Tuning(),
        ): RouteTimetable {
            var time = now
            var careful = now
            var risk: Risk? = null
            fun check(key: String?, title: String) {
                val minutes = closing[key ?: return] ?: return
                if (risk == null && minutes > 0 && careful + tuning.margin > minutes * 60.0) risk = Risk(key, title, minutes * 60.0, time)
            }
            for (step in route.steps) {
                val done = if (step.distance > 0) ((along - step.offset) / step.distance).coerceIn(0.0, 1.0) else if (along > step.offset) 1.0 else 0.0
                if (done >= 1) continue
                val isLift = step.kind == SkiRoute.Step.Kind.Lift
                // Wer schon im Lift sitzt, kommt auch oben an.
                if (isLift && done < 0.05) check(step.key, step.title)
                val left = step.time * (1 - done)
                time += left
                careful += if (isLift) left else left * tuning.timeFactor
            }
            check(goalKey, route.goalTitle)
            return RouteTimetable(time, risk)
        }

        /** Ab jetzt, mit den heutigen Betriebszeiten. null am Abend und in der Nacht. */
        fun today(route: SkiRoute, along: Double = 0.0, goalKey: String?, at: Time, hours: LiftHours?, status: ResortStatus?): RouteTimetable? {
            fun day(t: Time): LocalDate = Instant.ofEpochSecond(t.toLong()).atZone(SunService.ZONE).toLocalDate()
            val seconds = at - day(at).atStartOfDay(SunService.ZONE).toEpochSecond()
            if (seconds < OPENS || seconds >= ENDS) return null
            val live = status?.takeIf { day(it.asOf) == day(at) }
            return of(route, along, goalKey, seconds, hours?.updated(live) ?: emptyMap())
        }

        /** Uhrzeit wie „14:05“, auf 5 Minuten gerundet, weil die Fahrzeit nur geschätzt ist. */
        fun clock(seconds: Double, exact: Boolean = false): String {
            val minutes = if (exact) (seconds / 60).toInt() else (seconds / 300).roundToInt() * 5
            return String.format(Locale.ROOT, "%d:%02d", minutes / 60 % 24, minutes % 60)
        }
    }
}
