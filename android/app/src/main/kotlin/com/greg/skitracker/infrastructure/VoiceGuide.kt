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

    fun say(text: String) {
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
        if (ready) speakNow(text) else pending = text
    }

    private fun speakNow(text: String) {
        tts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, "nav")
    }

    fun stop() {
        pending = null
        tts?.stop()
    }
}
