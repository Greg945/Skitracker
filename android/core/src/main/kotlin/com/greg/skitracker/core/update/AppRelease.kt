package com.greg.skitracker.core.update

import com.greg.skitracker.core.domain.Time
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.longOrNull
import java.net.URI
import java.time.Instant

/**
 * Eine veröffentlichte Version auf GitHub (Repo der App, „Releases“), wie `AppRelease.swift`. Das Etikett heißt
 * `android-<build>.<patch>`, z. B. `android-153.0`; die Datei ist das APK. Seit Build 153 ist der Patch immer 0. Der Punkt steht immer dabei: Versionen bis
 * 143.5 verglichen den Patch nicht und überspringen solche Etiketten, statt dauernd ein Update anzuzeigen.
 */
data class AppRelease(
    val build: Int,
    val patch: Int,
    /** „0.9“ */
    val number: String,
    val notes: List<String>,
    val published: Time?,
    val download: String,
    val page: String,
    /** Größe in Byte. */
    val size: Long?,
) {
    /** Wie `versionCode`: Build × 100 + Patch. */
    val code: Int get() = code(build, patch)

    companion object {
        const val TAG_PREFIX = "android-"
        const val FEED = "https://api.github.com/repos/Greg945/Skitracker/releases?per_page=100"
        private val tagPattern = Regex(Regex.escape(TAG_PREFIX) + "(\\d{1,6})\\.(\\d{1,2})")
        private val numberPattern = Regex("\\d+(\\.\\d+)+")

        fun code(build: Int, patch: Int) = build * 100 + patch

        /** Neueste Android-Version aus der Antwort von GitHub; null, wenn es noch keine gibt. */
        fun latest(text: String): AppRelease? =
            (Json.parseToJsonElement(text) as? JsonArray)?.mapNotNull { (it as? JsonObject)?.let(::of) }?.maxByOrNull { it.code }

        private fun JsonObject.str(k: String) = (this[k] as? JsonPrimitive)?.takeIf { it.isString }?.content

        private fun of(raw: JsonObject): AppRelease? {
            if ((raw["draft"] as? JsonPrimitive)?.booleanOrNull == true) return null
            if ((raw["prerelease"] as? JsonPrimitive)?.booleanOrNull == true) return null
            val tag = raw.str("tag_name") ?: return null
            val (build, patch) = tagPattern.matchEntire(tag)?.destructured?.let { (b, p) -> b.toInt() to p.toInt() } ?: return null
            // Nur Dateien aus dem eigenen Repo
            val asset = (raw["assets"] as? JsonArray)?.mapNotNull { it as? JsonObject }?.firstOrNull { a ->
                val url = a.str("browser_download_url") ?: return@firstOrNull false
                (a.str("name") ?: "").endsWith(".apk") && runCatching { URI(url).host == "github.com" && url.startsWith("https://") }.getOrDefault(false)
            } ?: return null
            val notes = (raw.str("body") ?: "").lines().mapNotNull { line ->
                val t = line.trim()
                if (t.startsWith("- ") || t.startsWith("* ")) t.drop(2) else null
            }
            return AppRelease(
                build = build,
                patch = patch,
                number = raw.str("name")?.let { numberPattern.find(it)?.value } ?: "Build $build",
                notes = notes,
                published = raw.str("published_at")?.let { runCatching { Instant.parse(it).epochSecond.toDouble() }.getOrNull() },
                download = asset.str("browser_download_url")!!,
                page = raw.str("html_url") ?: "",
                size = (asset["size"] as? JsonPrimitive)?.longOrNull,
            )
        }
    }
}
