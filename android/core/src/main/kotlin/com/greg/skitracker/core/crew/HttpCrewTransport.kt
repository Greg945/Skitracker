package com.greg.skitracker.core.crew

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.HttpURLConnection
import java.net.URI

/** Spricht mit dem Crew-Server. Im Funkloch schnell aufgeben, der nächste Versuch kommt ohnehin. */
class HttpCrewTransport(private val server: String = CrewServer.URL) : CrewTransport {
    override suspend fun send(method: String, path: String, authorization: String, body: String?) = withContext(Dispatchers.IO) {
        val c = URI("$server/$path").toURL().openConnection() as HttpURLConnection
        try {
            c.requestMethod = method
            c.connectTimeout = 12_000
            c.readTimeout = 12_000
            c.useCaches = false
            c.instanceFollowRedirects = false
            c.setRequestProperty("Authorization", authorization)
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                c.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = c.responseCode
            val text = (if (status < 400) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            CrewTransport.Reply(status, text)
        } finally {
            c.disconnect()
        }
    }
}
