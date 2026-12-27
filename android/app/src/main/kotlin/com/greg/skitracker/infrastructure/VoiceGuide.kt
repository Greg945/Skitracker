package com.greg.skitracker.infrastructure

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger

/**
 * Spricht die Ansagen der Navigation (wie `VoiceGuide.swift`): deutsche Stimme des Systems. Musik läuft währenddessen leiser weiter
 * und danach wieder normal. Startet die Sprachausgabe erst beim ersten Satz.
 * DEVICE-VERIFY: Ansage mit Musik und Kopfhörern, auch bei gesperrtem Bildschirm.
 */
class VoiceGuide(private val context: Context) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: String? = null

    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK).setAudioAttributes(attributes).build()
    /** Nummer der neuesten Ansage: Erst wenn sie zu Ende ist, wird die Musik wieder laut. */
    private val newest = AtomicInteger()

    /** [interrupts] false: erst nach der laufenden Ansage sprechen. */
    fun say(text: String, interrupts: Boolean = true) {
        val t = tts
        if (t == null) {
            pending = text
            tts = TextToSpeech(context.applicationContext) { status ->
                ready = status == TextToSpeech.SUCCESS
                if (ready) {
                    tts?.language = Locale.GERMAN
                    tts?.setAudioAttributes(attributes)
                    tts?.setOnUtteranceProgressListener(listener)
                    pending?.let { speakNow(it) }
                }
                pending = null
            }
            return
        }
        if (ready) speakNow(text, interrupts) else pending = if (interrupts) text else listOfNotNull(pending, text).joinToString(" ")
    }

    private fun speakNow(text: String, interrupts: Boolean = true) {
        val id = newest.incrementAndGet().toString()
        audio.requestAudioFocus(focus)
        val result = tts?.speak(text, if (interrupts) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, id)
        if (result != TextToSpeech.SUCCESS) release()
    }

    fun stop() {
        pending = null
        tts?.stop()
        release()
    }

    private fun release() { audio.abandonAudioFocusRequest(focus) }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(id: String?) {}
        override fun onDone(id: String?) = ended(id)
        override fun onStop(id: String?, interrupted: Boolean) = ended(id)
        override fun onError(id: String?, errorCode: Int) = ended(id)
        @Deprecated("Deprecated in Java")
        override fun onError(id: String?) = ended(id)

        private fun ended(id: String?) { if (id == newest.get().toString()) release() }
    }
}
