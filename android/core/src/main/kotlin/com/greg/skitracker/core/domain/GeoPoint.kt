package com.greg.skitracker.core.domain

/**
 * Ein Punkt auf der Erde (WGS84). Gegenstück zu `ios/Skitracker/Core/Domain/GeoPoint.swift`.
 * Core nutzt eigene Typen statt `android.location.Location`, damit die Logik ohne Android testbar ist.
 */
data class GeoPoint(
    val latitude: Double,
    val longitude: Double,
)
