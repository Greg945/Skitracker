package com.greg.skitracker.core.coach

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.util.Base64

/** Schickt Video, Diagramm und Messwerte an Gemini Helium. Der Schlüssel steht nur im Kopf der Anfrage, nie in der Adresse. */
class HeliumClient(private val key: String, private val base: String = Helium.BASE) {
    @Volatile private var open: HttpURLConnection? = null

    /** Bricht die laufende Anfrage ab; ohne das hinge ein abgebrochener Auftrag bis zur Antwort. */
    fun abort() { open?.disconnect() }

    enum class Step { UPLOAD, PROCESSING, THINKING }

    suspend fun analyze(video: File, chart: ByteArray?, data: RideData, context: CoachContext, duration: Double, onStep: (Step) -> Unit): CoachReport = withContext(Dispatchers.IO) {
        try {
            onStep(Step.UPLOAD)
            var file = upload(video)
            val name = file.text("name") ?: throw HeliumException("Google hat das Video nicht angenommen.")
            try {
                onStep(Step.PROCESSING)
                val started = System.nanoTime()
                while (file.text("state") != "ACTIVE") {
                    if (file.text("state") == "FAILED") throw HeliumException("Google konnte das Video nicht lesen.")
                    if (System.nanoTime() - started > 180e9) throw HeliumException("Google braucht zu lange für das Video. Versuch es später noch einmal.")
                    delay(2000)
                    file = parse(call("GET", "$base/v1beta/$name").second)
                }
                onStep(Step.THINKING)
                val uri = file.text("uri") ?: throw HeliumException("Google hat das Video nicht angenommen.")
                val body = Helium.request(uri, chart?.let { Base64.getEncoder().encodeToString(it) }, Helium.prompt(data, context, duration), context.snowboard)
                Helium.parse(call("POST", "$base/v1beta/interactions", body.toByteArray(), mapOf("Content-Type" to "application/json"), readTimeout = 420_000).second, duration)
            } finally {
                // Das Video nicht die vollen 48 Stunden bei Google liegen lassen
                withContext(NonCancellable) { runCatching { call("DELETE", "$base/v1beta/$name") } }
            }
        } catch (e: IOException) {
            throw HeliumException("Keine Verbindung zu Google. Prüf das Internet und versuch es noch einmal.")
        }
    }

    private fun upload(video: File): JsonObject {
        val start = call(
            "POST", "$base/upload/v1beta/files", """{"file":{"display_name":"clip"}}""".toByteArray(),
            mapOf(
                "Content-Type" to "application/json", "X-Goog-Upload-Protocol" to "resumable", "X-Goog-Upload-Command" to "start",
                "X-Goog-Upload-Header-Content-Length" to video.length().toString(), "X-Goog-Upload-Header-Content-Type" to "video/mp4",
            ),
        )
        val target = start.first ?: throw HeliumException("Google hat das Video nicht angenommen.")
        val reply = call("POST", target, null, mapOf("X-Goog-Upload-Offset" to "0", "X-Goog-Upload-Command" to "upload, finalize"), file = video, readTimeout = 120_000)
        return parse(reply.second)["file"]?.jsonObject ?: throw HeliumException("Google hat das Video nicht angenommen.")
    }

    /** Antwort: Upload-Adresse (nur beim Start) und Text. */
    private fun call(method: String, url: String, body: ByteArray? = null, headers: Map<String, String> = emptyMap(), file: File? = null, readTimeout: Int = 30_000): Pair<String?, String> {
        val c = URI(url).toURL().openConnection() as HttpURLConnection
        open = c
        try {
            c.requestMethod = method
            c.connectTimeout = 20_000
            c.readTimeout = readTimeout
            c.useCaches = false
            c.instanceFollowRedirects = false
            c.setRequestProperty("x-goog-api-key", key)
            headers.forEach { (k, v) -> c.setRequestProperty(k, v) }
            if (body != null) { c.doOutput = true; c.setFixedLengthStreamingMode(body.size); c.outputStream.use { it.write(body) } }
            if (file != null) { c.doOutput = true; c.setFixedLengthStreamingMode(file.length()); c.outputStream.use { out -> file.inputStream().use { it.copyTo(out, 1 shl 16) } } }
            val status = c.responseCode
            val text = (if (status < 400) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            if (status !in 200..299) throw HeliumException(Helium.failure(status, text))
            return c.getHeaderField("X-Goog-Upload-URL") to text
        } finally {
            open = null
            c.disconnect()
        }
    }

    private fun parse(text: String): JsonObject = runCatching { Json.parseToJsonElement(text).jsonObject }.getOrElse { throw HeliumException("Die Antwort von Google war nicht lesbar.") }
    private fun JsonObject.text(key: String): String? = runCatching { get(key)?.jsonPrimitive?.contentOrNull }.getOrNull()
}
