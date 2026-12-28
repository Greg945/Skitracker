package com.greg.skitracker.core.band

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.File
import java.net.InetSocketAddress
import java.net.Socket

/**
 * Verbindung zu „Gadgetbridge IMU“ auf demselben Handy (127.0.0.1, ohne WLAN). Läuft, solange aufgezeichnet wird oder die
 * Ansicht offen ist, und verbindet sich nach einem Abbruch von selbst neu. Das Band misst nur, solange jemand verbunden ist.
 */
class BandLink(
    private val scope: CoroutineScope,
    private val host: String = "127.0.0.1",
    private val port: Int = PORT,
    private val retryDelay: Long = 2_000,
    private val clock: () -> Long = System::currentTimeMillis,
    private val log: (String) -> Unit = {},
) {
    enum class Phase { OFF, CONNECTING, NO_SERVER, WAITING, STREAMING }

    data class Status(
        val phase: Phase = Phase.OFF,
        /** Messungen je Sekunde, über die letzten Sekunden. */
        val accelerationRate: Double = 0.0,
        val gyroscopeRate: Double = 0.0,
        /** Pakete in unbekanntem Format seit dem Verbinden. */
        val unreadable: Int = 0,
        /** Name der laufenden Aufnahme. */
        val recording: String? = null,
        val recordedPackets: Int = 0,
        /** Abbrüche während der laufenden Aufnahme. */
        val drops: Int = 0,
    )

    private val lock = Any()
    private val _status = MutableStateFlow(Status())
    val status: StateFlow<Status> = _status.asStateFlow()

    private var watching = false
    private var writer: BandFileWriter? = null
    private var job: Job? = null
    private var socket: Socket? = null
    private val recent = ArrayDeque<Triple<Long, Int, Int>>()

    /** Ansicht offen: verbinden und Werte zeigen, auch ohne Aufnahme. */
    fun setWatching(on: Boolean) = synchronized(lock) { watching = on; refresh() }

    fun startRecording(file: File) = synchronized(lock) {
        writer?.close()
        writer = runCatching { BandFileWriter(file) }.onFailure { log("Datei nicht angelegt: ${it.message}") }.getOrNull()
        if (writer != null) log("Aufnahme mit Band: ${file.name}")
        _status.value = _status.value.copy(recording = writer?.file?.name, recordedPackets = 0, drops = 0)
        refresh()
    }

    fun stopRecording() = synchronized(lock) {
        val w = writer ?: return@synchronized
        runCatching { w.close() }.onFailure { log("Datei nicht beendet: ${it.message}") }
        writer = null
        log("Band-Aufnahme beendet, ${_status.value.recordedPackets} Pakete, ${_status.value.drops} Abbrüche")
        _status.value = _status.value.copy(recording = null)
        refresh()
    }

    val currentFile: File? get() = synchronized(lock) { writer?.file }

    private fun refresh() {
        val wanted = watching || writer != null
        if (wanted && job == null) job = scope.launch(Dispatchers.IO) { run() }
        if (!wanted && job != null) {
            job?.cancel()
            job = null
            runCatching { socket?.close() }   // weckt das blockierende Lesen
            socket = null
            recent.clear()
            _status.value = _status.value.copy(phase = Phase.OFF, accelerationRate = 0.0, gyroscopeRate = 0.0, unreadable = 0)
        }
    }

    private suspend fun CoroutineScope.run() {
        while (isActive) {
            val s = Socket()
            val mine = coroutineContext[Job]
            /** Nur solange dieser Durchlauf der aktuelle ist: Nach dem Trennen darf nichts mehr am Zustand ändern. */
            fun ifCurrent(body: () -> Unit) = synchronized(lock) { if (job === mine) body() }
            var connected = false
            try {
                ifCurrent { socket = s; phase(if (_status.value.phase == Phase.NO_SERVER) Phase.NO_SERVER else Phase.CONNECTING) }
                if (!isActive) return
                s.connect(InetSocketAddress(host, port), 3_000)
                s.soTimeout = READ_TIMEOUT   // der Server schickt ohne Daten alle 2 s einen Ping
                connected = true
                ifCurrent { phase(Phase.WAITING); _status.value = _status.value.copy(unreadable = 0); event("verbunden") }
                val reader = s.getInputStream().bufferedReader()
                while (isActive) {
                    val line = reader.readLine() ?: break
                    val message = BandStreamParser.parse(line, clock()) ?: continue
                    ifCurrent { handle(message) }
                }
            } catch (_: java.io.IOException) {
                // keine Verbindung oder abgebrochen: unten neu versuchen
            } finally {
                runCatching { s.close() }
            }
            ifCurrent {
                if (connected) {
                    event("getrennt")
                    if (writer != null) _status.value = _status.value.copy(drops = _status.value.drops + 1)
                }
                recent.clear()
                _status.value = _status.value.copy(phase = Phase.NO_SERVER, accelerationRate = 0.0, gyroscopeRate = 0.0)
            }
            delay(retryDelay)
        }
    }

    private fun phase(p: Phase) { _status.value = _status.value.copy(phase = p) }

    private fun event(text: String) {
        val w = writer ?: return
        log(text)
        runCatching { w.event(clock(), text) }.onFailure { log("Schreiben fehlgeschlagen: ${it.message}") }
    }

    private fun handle(m: BandMessage) {
        val now = clock()
        while (recent.isNotEmpty() && now - recent.first().first > RATE_WINDOW) recent.removeFirst()
        when (m) {
            is BandMessage.Data -> {
                val p = m.packet
                recent.addLast(Triple(now, p.sensor, p.count))
                writer?.let { w ->
                    val ok = runCatching { w.packet(p) }.onFailure { log("Schreiben fehlgeschlagen: ${it.message}") }.isSuccess
                    if (ok) _status.value = _status.value.copy(recordedPackets = _status.value.recordedPackets + 1)
                }
            }
            BandMessage.Unreadable -> _status.value = _status.value.copy(unreadable = _status.value.unreadable + 1)
            is BandMessage.Info -> writer?.let { runCatching { it.event(now, m.text) } }
            BandMessage.Ping -> {}
        }
        fun rate(sensor: Int): Double {
            val list = recent.filter { it.second == sensor }
            val span = (list.lastOrNull()?.first ?: 0) - (list.firstOrNull()?.first ?: 0)
            return if (span < 500) 0.0 else list.drop(1).sumOf { it.third } * 1000.0 / span
        }
        _status.value = _status.value.copy(
            phase = if (recent.isEmpty()) Phase.WAITING else Phase.STREAMING,
            accelerationRate = rate(BandSensor.ACCELERATION), gyroscopeRate = rate(BandSensor.GYROSCOPE),
        )
    }

    companion object {
        const val PORT = 8765
        private const val READ_TIMEOUT = 8_000
        private const val RATE_WINDOW = 5_000L
    }
}
