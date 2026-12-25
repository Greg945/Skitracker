package com.greg.skitracker.infrastructure

import android.content.Context
import android.media.AudioAttributes
import android.speech.tts.TextToSpeech
import java.util.Locale

/**
 * Spricht die Ansagen der Navigation (wie `VoiceGuide.swift`): deutsche Stimme des Systems, über Musik gelegt.
 * Startet die Sprachausgabe erst beim ersten Satz.
 */
class VoiceGuide(private val context: Context) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: String? = null

    /** [interrupts] false: erst nach der laufenden Ansage sprechen. */
    fun say(text: String, interrupts: Boolean = true) {
        val t = tts
        if (t == null) {
            pending = text
            tts = TextToSpeech(context.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                if (ready) {
                    tts?.language = Locale.GERMAN
                    tts?.setAudioAttributes(
                        AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build(),
                    )
                    pending?.let { speakNow(it) }
                }
                pending = null
            }
            return
        }
        if (ready) speakNow(text, interrupts) else pending = if (interrupts) text else listOfNotNull(pending, text).joinToString(" ")
    }

    private fun speakNow(text: String, interrupts: Boolean = true) {
        tts?.speak(text, if (interrupts) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "nav")
    }

    fun stop() {
        pending = null
        tts?.stop()
    }
}
