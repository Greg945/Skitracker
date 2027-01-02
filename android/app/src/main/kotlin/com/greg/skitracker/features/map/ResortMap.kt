package com.greg.skitracker.features.map

import android.annotation.SuppressLint
import android.content.ComponentCallbacks
import android.content.Context
import android.content.res.Configuration
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.greg.skitracker.app.container
import com.greg.skitracker.core.domain.GeoPoint
import com.greg.skitracker.core.domain.Resort
import com.greg.skitracker.core.domain.ResortPlace
import com.greg.skitracker.core.map.MapHighlight
import com.greg.skitracker.core.map.MapStyle
import com.greg.skitracker.core.map.MapTrack
import com.greg.skitracker.core.map.MapOverlays
import com.greg.skitracker.core.map.PlacePins
import com.greg.skitracker.core.matching.ElementPicker
import com.greg.skitracker.core.matching.MapSelection
import com.greg.skitracker.infrastructure.HeadingSensor
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.sources.GeoJsonSource

/** Was die Karte mit dem eigenen Standort macht: nichts, mitwandern, mitwandern und mit der Blickrichtung drehen. */
enum class FollowMode {
    OFF, FOLLOW, HEADING;

    val next: FollowMode get() = entries[(ordinal + 1) % entries.size]
}

/**
 * Offline-Karte eines Skigebiets (MapLibre) mit Pisten, Liften und optional einem Track, wie `ResortMapView.swift`.
 * Einzige Stelle, die MapLibre kennt. Der Stil kommt fertig aus `:core` ([MapStyle]); hier werden nur die
 * Track-Quellen befüllt, die Kamera gesetzt und Tipps auf Pisten und Lifte erkannt.
 *
 * `embedded`: Karte in einer scrollbaren Liste; Gesten auf der Karte sperren dann das Scrollen der Liste.
 */
@SuppressLint("ClickableViewAccessibility")
@Composable
fun ResortMap(
    resort: Resort,
    modifier: Modifier = Modifier,
    track: MapTrack? = null,
    fitToTrack: Boolean = false,
    /** Anteil der Höhe, den eine Tafel unten verdeckt. Der erste Ausschnitt liegt darüber. */
    coveredBottom: Float = 0f,
    /** Erster Ausschnitt um diese Punkte statt ums ganze Skigebiet. */
    area: List<GeoPoint> = emptyList(),
    marker: GeoPoint? = null,
    /** Text an der Markierung, z. B. das Tempo an dieser Stelle. */
    markerLabel: String? = null,
    embedded: Boolean = false,
    follow: FollowMode? = null,
    onFollowChange: (FollowMode) -> Unit = {},
    /** Route (Navigation) und Freunde. */
    overlays: MapOverlays = MapOverlays.NONE,
    onSelect: (MapSelection) -> Unit = {},
    /** Hütte oder WC angetippt (`overlays.places`). */
    onPlace: (ResortPlace) -> Unit = {},
    /** Gesetzt: Jeder Tipp meldet nur den Punkt auf der Karte, nichts wird ausgewählt. */
    onTap: ((GeoPoint) -> Unit)? = null,
    /** Kompass oben rechts, sobald die Karte gedreht ist. */
    showsCompass: Boolean = true,
    /** Liegen oben Knöpfe über der Karte: So weit reichen sie herunter (Pixel), der Kompass steht darunter. */
    compassTop: Int = 0,
    /** false: Die Karte bleibt fertig geladen, ist aber versteckt und angehalten (kein Standort, kein Zeichnen, keine Tipps). */
    active: Boolean = true,
) {
    val context = LocalContext.current
    val c = context.container
    val online by produceState(c.settings.source.value.mapOnlineDetail, c) {
        c.settings.source.collect { value = it.mapOnlineDetail }
    }
    val styleJson by produceState<String?>(null, resort.id, online) {
        value = withContext(Dispatchers.IO) { runCatching { c.assets.mapStyle(resort, online) }.getOrNull() }
    }
    val holder = remember { MapHolder(resort) }
    holder.onSelect = onSelect
    holder.onPlace = onPlace
    holder.onTap = onTap
    holder.area = area
    holder.onFollowChange = onFollowChange

    val me = if (follow != null && active) rememberMyLocation(context) else null

    // Ohne Umweg über Compose: Der Kompass meldet sich mehrmals je Sekunde, neu zu zeichnen ist nur der Kegel.
    if (follow != null && active) LifecycleResumeEffect(holder) {
        val sensor = HeadingSensor(context, { holder.me }) { holder.heading = it; holder.refreshMe() }
        sensor.start()
        onPauseOrDispose { sensor.stop() }
    }

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle, holder) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> holder.lifecycle = Lifecycle.State.STARTED
                Lifecycle.Event.ON_RESUME -> holder.lifecycle = Lifecycle.State.RESUMED
                Lifecycle.Event.ON_PAUSE -> holder.lifecycle = Lifecycle.State.STARTED
                Lifecycle.Event.ON_STOP -> holder.lifecycle = Lifecycle.State.CREATED
                else -> return@LifecycleEventObserver
            }
            holder.applyState()
        }
        lifecycle.addObserver(observer)
        // Wird der Arbeitsspeicher knapp, wirft MapLibre geladene Kacheln weg.
        val memory = object : ComponentCallbacks {
            override fun onConfigurationChanged(newConfig: Configuration) {}
            @Deprecated("Deprecated in Java") override fun onLowMemory() { holder.view?.onLowMemory() }
        }
        context.applicationContext.registerComponentCallbacks(memory)
        onDispose {
            context.applicationContext.unregisterComponentCallbacks(memory)
            lifecycle.removeObserver(observer)
            holder.destroy()
        }
    }

    Box(modifier) {
        AndroidView(
            modifier = Modifier.fillMaxSize(),
            factory = { ctx ->
                MapLibre.getInstance(ctx)
                MapView(ctx).also { view ->
                    holder.view = view
                    view.onCreate(Bundle())
                    holder.active = active
                    holder.lifecycle = lifecycle.currentState
                    holder.applyState()
                    if (embedded) {
                        // Während die Karte bewegt wird, darf die Liste nicht mitscrollen.
                        view.setOnTouchListener { v, e ->
                            when (e.actionMasked) {
                                MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE -> v.parent?.requestDisallowInterceptTouchEvent(true)
                                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> v.parent?.requestDisallowInterceptTouchEvent(false)
                            }
                            false
                        }
                    }
                    view.getMapAsync { map -> holder.attach(map) }
                }
            },
            update = update@{
                holder.active = active
                holder.applyState()
                if (!active) return@update
                holder.track = track
                holder.fitToTrack = fitToTrack
                holder.coveredBottom = coveredBottom
                holder.showsMe = follow != null
                // Hier und nicht außerhalb: Sonst zeichnet ein neuer Standort allein die Karte nicht neu.
                holder.me = me
                holder.follow = follow ?: FollowMode.OFF
                holder.marker = marker
                holder.markerLabel = markerLabel
                holder.overlays = overlays
                holder.showsCompass = showsCompass
                holder.compassTop = compassTop
                holder.setStyle(styleJson)
                holder.refresh()
            },
        )
    }
}

/** Hält MapLibre-Objekte zwischen Neuzeichnungen von Compose. */
private class MapHolder(val resort: Resort) {
    var view: MapView? = null
    var map: MapLibreMap? = null
    var style: Style? = null
    var area: List<GeoPoint> = emptyList()

    /** Sichtbar? Sonst versteckt und angehalten. */
    var active = true
    var lifecycle = Lifecycle.State.CREATED
    private var isStarted = false
    private var isResumed = false

    /**
     * Bringt die Karte in den Zustand aus [active] und [lifecycle]. Versteckt wird auch die Zeichenfläche selbst: Sie gibt dann ihren
     * Bildspeicher frei, die geladenen Kacheln bleiben aber erhalten. Aus dem Fenster nehmen darf man die Karte nicht, dabei wirft
     * MapLibre alles weg.
     */
    fun applyState() {
        val v = view ?: return
        val visibility = if (active) View.VISIBLE else View.INVISIBLE
        if (v.visibility != visibility) {
            v.visibility = visibility
            v.renderView.visibility = visibility
        }
        val start = active && lifecycle.isAtLeast(Lifecycle.State.STARTED)
        val resume = active && lifecycle.isAtLeast(Lifecycle.State.RESUMED)
        if (start && !isStarted) { isStarted = true; v.onStart() }
        if (resume && !isResumed) { isResumed = true; v.onResume() }
        if (!resume && isResumed) { isResumed = false; v.onPause() }
        if (!start && isStarted) { isStarted = false; v.onStop() }
    }

    fun destroy() {
        lifecycle = Lifecycle.State.CREATED
        applyState()
        view?.onDestroy()
        view = null
    }

    private var appliedStyle: String? = null
    var track: MapTrack? = null
    var fitToTrack = false
    var coveredBottom = 0f
    /** Hauptkarte auf „Heute“: oben liegen Knöpfe und Navigation. */
    var showsMe = false
    var marker: GeoPoint? = null
    var markerLabel: String? = null
    private var shownMarkerLabel: String? = null
    var overlays = MapOverlays.NONE
    private var shownOverlays: MapOverlays? = null
    var me: GeoPoint? = null
    /** Blickrichtung in Grad ab Nord, null = noch unbekannt oder kein Kompass. */
    var heading: Double? = null
    var follow = FollowMode.OFF
    var onSelect: (MapSelection) -> Unit = {}
    var onPlace: (ResortPlace) -> Unit = {}
    var onTap: ((GeoPoint) -> Unit)? = null
    var showsCompass = true
        set(value) { field = value; map?.uiSettings?.isCompassEnabled = value }
    var compassTop = 0
        set(value) { if (field != value) { field = value; placeCompass() } }

    private fun placeCompass() {
        val density = view?.resources?.displayMetrics?.density ?: return
        map?.uiSettings?.setCompassMargins(0, compassTop + (8 * density).toInt(), (16 * density).toInt(), 0)
    }

    private var pins = PlacePins.NONE
    private var shownPlace: String? = null
    var onFollowChange: (FollowMode) -> Unit = {}
    private var shownTrack: MapTrack? = null
    private var shownMarker: GeoPoint? = null
    private var shownMe: GeoPoint? = null
    private var shownHeading: Double? = null
    private var shownFollow = FollowMode.OFF
    private var shownHighlight: MapHighlight? = null
    private var didFit = false
    private val picker by lazy { ElementPicker(resort) }

    fun attach(m: MapLibreMap) {
        map = m
        m.uiSettings.isLogoEnabled = false
        m.uiSettings.isAttributionEnabled = false
        m.uiSettings.isCompassEnabled = showsCompass
        view?.context?.let { m.uiSettings.setCompassImage(CompassImage.drawable(it)) }
        placeCompass()
        m.setMinZoomPreference(1.0)
        m.setMaxZoomPreference(17.5)
        m.cameraPosition = CameraPosition.Builder()
            .target(LatLng(resort.manifest.center[1], resort.manifest.center[0]))
            .zoom(resort.manifest.zoom)
            .build()
        m.addOnMapClickListener { latLng ->
            onTap?.let { it(GeoPoint(latLng.latitude, latLng.longitude)); return@addOnMapClickListener true }
            // 22 dp Fangradius wie auf dem iPhone (Finger, dünne Linien).
            val density = view?.resources?.displayMetrics?.density ?: 2f
            pickPlace(m, latLng, density.toDouble())?.let { onPlace(it); return@addOnMapClickListener true }
            val radius = 22 * density * m.projection.getMetersPerPixelAtLatitude(latLng.latitude)
            picker.pick(GeoPoint(latLng.latitude, latLng.longitude), radius)?.let { onSelect(it); true } ?: false
        }
        // Verschieben mit dem Finger beendet das Folgen.
        m.addOnMoveListener(object : MapLibreMap.OnMoveListener {
            override fun onMoveBegin(detector: org.maplibre.android.gestures.MoveGestureDetector) {
                if (follow != FollowMode.OFF) stopFollowing()
            }
            override fun onMove(detector: org.maplibre.android.gestures.MoveGestureDetector) {}
            override fun onMoveEnd(detector: org.maplibre.android.gestures.MoveGestureDetector) {}
        })
        // Von Hand drehen passt nicht zum Mitdrehen.
        m.addOnRotateListener(object : MapLibreMap.OnRotateListener {
            override fun onRotateBegin(detector: org.maplibre.android.gestures.RotateGestureDetector) {
                if (follow == FollowMode.HEADING) stopFollowing()
            }
            override fun onRotate(detector: org.maplibre.android.gestures.RotateGestureDetector) {}
            override fun onRotateEnd(detector: org.maplibre.android.gestures.RotateGestureDetector) {}
        })
        val pending = appliedStyle
        appliedStyle = null
        setStyle(pending)
    }

    fun setStyle(json: String?) {
        val m = map
        if (json == null) return
        if (m == null) { appliedStyle = json; return }
        if (json == appliedStyle) return
        appliedStyle = json
        style = null
        m.setStyle(Style.Builder().fromJson(json)) { s ->
            style = s
            shownTrack = null
            shownKey = null
            shownDone = null
            shownMarker = null
            shownMe = null
            shownOverlays = null
            shownHighlight = null
            pins = PlacePins.NONE
            shownPlace = null
            view?.context?.let { PlaceImages.add(it, s); s.addImage(MapStyle.ME_CONE_IMAGE, MeCone.bitmap(it)) }
            refresh()
        }
    }

    /** Wie auf iOS: Ein Track gilt als gleich, wenn Revision, Länge, Hervorhebung und Start gleich sind. */
    private fun key(t: MapTrack?) = t?.let { listOf(it.revision, it.points.size, it.highlight, it.heatmap, it.points.firstOrNull()?.timestamp) }
    private var shownKey: Any? = null
    /** Beginn des Tages und die fertigen Stücke, die gerade auf der Karte liegen. */
    private var shownDone: Pair<Double?, List<MapTrack.Part>?>? = null

    fun refresh() {
        val s = style ?: return
        val m = map ?: return
        val t = track
        val k = key(t)
        val trackChanged = k != shownKey || (t == null) != (shownTrack == null)
        var parts: MapTrack.Parts? = null
        if (trackChanged) {
            shownKey = k
            shownTrack = t
            parts = t?.parts()
            val (done, open) = if (t != null && parts != null) t.split(parts) else null to emptyList()
            val finished = t?.points?.firstOrNull()?.timestamp to done
            // Laufende Aufnahme: Fertige Stücke bleiben liegen, nur das Ende kommt neu.
            if (t?.isLive != true || finished != shownDone) {
                shownDone = finished
                s.getSourceAs<GeoJsonSource>(MapStyle.TRACK_SOURCE)?.setGeoJson(
                    if (t != null && parts != null && done != null) t.lineGeoJson(parts.copy(segments = done)) else EMPTY,
                )
            }
            s.getSourceAs<GeoJsonSource>(MapStyle.TRACK_OPEN_SOURCE)?.setGeoJson(
                if (t != null && open.isNotEmpty()) t.lineGeoJson(MapTrack.Parts(open)) else EMPTY,
            )
        }
        if (!didFit) fitOnce()
        if (trackChanged || shownMarker != marker || shownMarkerLabel != markerLabel) {
            shownMarker = marker
            shownMarkerLabel = markerLabel
            val json = if (t != null) t.pointsGeoJson(parts ?: t.parts(), marker, markerLabel)
            else MapTrack(emptyList(), emptyList()).pointsGeoJson(MapTrack.Parts(), marker, markerLabel)
            s.getSourceAs<GeoJsonSource>(MapStyle.TRACK_POINTS_SOURCE)?.setGeoJson(json)
        }
        if (overlays != shownOverlays) {
            shownOverlays = overlays
            s.getSourceAs<GeoJsonSource>(MapStyle.ROUTE_SOURCE)?.setGeoJson(MapTrack.routeGeoJson(overlays.route))
            s.getSourceAs<GeoJsonSource>(MapStyle.FRIENDS_SOURCE)?.setGeoJson(MapTrack.friendsGeoJson(overlays.friends))
            s.getSourceAs<GeoJsonSource>(MapStyle.SUN_SOURCE)?.setGeoJson(MapTrack.linesGeoJson(overlays.sun?.lit ?: emptyList()))
            s.getSourceAs<GeoJsonSource>(MapStyle.FADED_SOURCE)?.setGeoJson(MapTrack.linesGeoJson(overlays.faded))
        }
        val highlight = overlays.highlight
        val newPins = PlacePins.of(overlays.places)
        val selectedPlace = highlight?.takeIf { it.point != null }?.id
        if (newPins != pins || selectedPlace != shownPlace) {
            pins = newPins
            shownPlace = selectedPlace
            s.getSourceAs<GeoJsonSource>(MapStyle.PLACES_SOURCE)?.setGeoJson(MapTrack.placesGeoJson(newPins, selectedPlace))
        }
        if (highlight != shownHighlight) {
            val isNew = highlight?.id != shownHighlight?.id
            shownHighlight = highlight
            s.getSourceAs<GeoJsonSource>(MapStyle.HIGHLIGHT_SOURCE)?.setGeoJson(MapTrack.highlightGeoJson(highlight))
            if (isNew && highlight != null) view?.post { reveal(highlight) }
        }
        refreshMe()
    }

    /** Sofort und nicht erst beim nächsten Zeichnen: Sonst holt die nächste Blickrichtung die Karte unter dem Finger zurück. */
    private fun stopFollowing() {
        follow = FollowMode.OFF
        onFollowChange(FollowMode.OFF)
    }

    /** Punkt, Kegel und Folgen; auch allein, wenn sich nur die Blickrichtung ändert. */
    fun refreshMe() {
        val s = style ?: return
        val m = map ?: return
        if (!active) return
        val p = me
        val moved = p != shownMe
        val turned = heading != shownHeading
        if (moved || turned) {
            shownMe = p
            shownHeading = heading
            s.getSourceAs<GeoJsonSource>(MapStyle.ME_SOURCE)?.setGeoJson(MapTrack.meGeoJson(p, heading))
        }
        // Auch beim Einschalten: Liegt das Handy still, kommt danach kein neuer Standort mehr.
        val switched = shownFollow != follow
        if (p != null && follow != FollowMode.OFF && (moved || switched || (turned && follow == FollowMode.HEADING))) {
            val camera = CameraPosition.Builder().target(LatLng(p.latitude, p.longitude)).zoom(maxOf(m.cameraPosition.zoom, 14.0))
            if (follow == FollowMode.HEADING) heading?.let { camera.bearing(it) }
            m.animateCamera(CameraUpdateFactory.newCameraPosition(camera.build()))
        }
        shownFollow = follow
    }

    /** Hütte oder WC unter dem Finger; geht vor Piste und Lift. */
    private fun pickPlace(m: MapLibreMap, tap: LatLng, density: Double): ResortPlace? {
        val zoom = m.cameraPosition.zoom
        if (zoom < PlacePins.MINIMUM_ZOOM || pins.pins.isEmpty()) return null
        fun spot(p: LatLng) = m.projection.toScreenLocation(p).let { PlacePins.Spot(it.x / density, it.y / density) }
        return pins.pick(spot(tap), PlacePins.scale(zoom)) { spot(LatLng(it.latitude, it.longitude)) }
    }

    /** Erster Ausschnitt: die Spur, sonst das ganze Skigebiet, jeweils im freien Teil der Karte. */
    private fun fitOnce() {
        val v = view ?: return
        if (v.height == 0) { v.post { if (!didFit && v.height > 0 && view != null) fitOnce() }; return }
        val t = track
        val points = when {
            fitToTrack -> if (t != null && t.points.size >= 2) (t.highlight ?: t.points.indices).mapNotNull { t.points.getOrNull(it)?.coordinate } else return
            overlays.highlight != null || follow != FollowMode.OFF -> return
            area.isNotEmpty() -> area
            else -> resort.pistes.flatMap { it.line } + resort.lifts.flatMap { it.line }
        }
        didFit = true
        if (points.size < 2) return
        val density = v.resources.displayMetrics.density
        val isCovered = coveredBottom > 0
        val side = (if (isCovered) 24 else 40) * density
        val top = (if (showsMe) 170 else if (isCovered) 110 else 40) * density
        val bottom = if (isCovered) v.height * coveredBottom + 24 * density else 40 * density
        val bounds = LatLngBounds.Builder().apply { points.forEach { include(LatLng(it.latitude, it.longitude)) } }.build()
        runCatching { map?.moveCamera(CameraUpdateFactory.newLatLngBounds(bounds, side.toInt(), top.toInt(), side.toInt(), bottom.toInt())) }
    }

    /** Rückt die Piste über das Blatt, falls sie nicht schon ganz im freien Teil der Karte liegt. */
    private fun reveal(highlight: MapHighlight) {
        val v = view ?: return
        val m = map ?: return
        val points = highlight.lines.flatten()
        if (shownHighlight?.id != highlight.id || v.height == 0 || (highlight.point == null && points.size < 2)) return
        val density = v.resources.displayMetrics.density
        val side = 32 * density
        val top = 120 * density
        val bottom = v.height * MapHighlight.SHEET_FRACTION + 24 * density
        highlight.point?.let { p ->
            // Nur verschieben, der Zoom bleibt.
            val at = m.projection.toScreenLocation(LatLng(p.latitude, p.longitude))
            if (at.x in side..v.width - side && at.y in top..v.height - bottom) return
            if (follow != FollowMode.OFF) stopFollowing()
            val center = android.graphics.PointF(at.x, v.height / 2f + at.y - (top + v.height - bottom) / 2)
            m.animateCamera(CameraUpdateFactory.newLatLng(m.projection.fromScreenLocation(center)))
            return
        }
        val shown = points.map { m.projection.toScreenLocation(LatLng(it.latitude, it.longitude)) }
        val xs = shown.map { it.x }
        val ys = shown.map { it.y }
        val isFree = xs.min() >= side && xs.max() <= v.width - side && ys.min() >= top && ys.max() <= v.height - bottom
        if (isFree && maxOf(xs.max() - xs.min(), ys.max() - ys.min()) >= 60 * density) return
        if (follow != FollowMode.OFF) stopFollowing()
        val bounds = LatLngBounds.Builder().apply { points.forEach { include(LatLng(it.latitude, it.longitude)) } }.build()
        runCatching { m.animateCamera(CameraUpdateFactory.newLatLngBounds(bounds, side.toInt(), top.toInt(), side.toInt(), bottom.toInt())) }
    }

    companion object {
        const val EMPTY = """{"type":"FeatureCollection","features":[]}"""
    }
}

/** Eigener Standort, solange die Karte sichtbar ist (GPS alle 2 s, wie die Karte auf iOS). */
@SuppressLint("MissingPermission")
@Composable
fun rememberMyLocation(context: Context): GeoPoint? {
    var point by remember { mutableStateOf<GeoPoint?>(null) }
    val c = context.container
    // Während der Aufzeichnung kommt der Standort von dort (kein zweiter GPS-Abruf).
    val live by produceState(c.tracking.live.value, c) { c.tracking.live.collect { value = it } }
    val recording = live.isRecording
    LaunchedEffect(live.sensors.location, recording) {
        if (recording) live.sensors.location?.coordinate?.let { point = it }
    }
    DisposableEffect(recording) {
        if (recording) return@DisposableEffect onDispose {}
        val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val listener = LocationListener { loc -> point = GeoPoint(loc.latitude, loc.longitude) }
        runCatching {
            // Drinnen kommt oft kein GPS: Ist dessen letzter Ort alt, zählt ein neuerer aus dem Netz.
            val gps = lm.getLastKnownLocation(LocationManager.GPS_PROVIDER)
            val recent = gps != null && SystemClock.elapsedRealtimeNanos() - gps.elapsedRealtimeNanos < 600e9
            val network = if (recent) null else runCatching { lm.getLastKnownLocation(LocationManager.NETWORK_PROVIDER) }.getOrNull()
            listOfNotNull(gps, network).maxByOrNull { it.elapsedRealtimeNanos }?.let { point = GeoPoint(it.latitude, it.longitude) }
            lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2_000L, 2f, listener, Looper.getMainLooper())
        }
        onDispose { lm.removeUpdates(listener) }
    }
    return point
}

/**
 * Eigener Standort von jetzt: aus der Aufnahme, sonst misst das Handy hier kurz (höchstens [timeout] ms). null ohne
 * Erlaubnis oder ohne Empfang.
 */
@SuppressLint("MissingPermission")
suspend fun currentLocation(context: Context, timeout: Long = 5_000): GeoPoint? {
    context.container.tracking.latestLocation()?.first?.coordinate?.let { return it }
    val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    val providers = listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
    fun fresh() = providers.mapNotNull { runCatching { lm.getLastKnownLocation(it) }.getOrNull() }
        .filter { (SystemClock.elapsedRealtimeNanos() - it.elapsedRealtimeNanos) / 1e9 < 60 }.minByOrNull { it.accuracy }
    fresh()?.let { return GeoPoint(it.latitude, it.longitude) }
    // Das GPS entscheidet sofort; der ungenauere Ort aus Mobilfunk und WLAN gilt erst, wenn die Zeit um ist.
    val gps = CompletableDeferred<Location>()
    var rough: Location? = null
    val listener = LocationListener { if (it.provider == LocationManager.GPS_PROVIDER) gps.complete(it) else rough = it }
    val listening = providers.count { runCatching { lm.requestLocationUpdates(it, 500L, 0f, listener, Looper.getMainLooper()) }.isSuccess }
    if (listening == 0) return null
    val found = try { withTimeoutOrNull(timeout) { gps.await() } ?: rough } finally { lm.removeUpdates(listener) }
    return found?.let { GeoPoint(it.latitude, it.longitude) }
}
