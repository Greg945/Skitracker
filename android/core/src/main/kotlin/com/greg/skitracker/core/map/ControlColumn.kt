package com.greg.skitracker.core.map

/** Maße der Knopfleiste auf der Karte, in dp (wie `ControlColumn.swift`). */
object ControlColumn {
    const val BUTTON_HEIGHT = 52.0
    const val SEPARATOR = 1.0

    /** Wie viele Knöpfe in dieser Höhe ganz zu sehen sind, mindestens einer. */
    fun capacity(height: Double): Int =
        if (height.isInfinite() || height.isNaN()) Int.MAX_VALUE
        else ((height + SEPARATOR) / (BUTTON_HEIGHT + SEPARATOR)).toInt().coerceAtLeast(1)
}
