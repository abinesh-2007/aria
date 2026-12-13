package com.aicompanion.app.ai_companion.voice

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.os.Bundle
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import android.util.Log
import java.io.File
import java.util.Locale

/**
 * Native Android Text-to-Speech manager wrapping [android.speech.tts.TextToSpeech].
 * Provides fully offline, local speech synthesis with zero cloud transmission,
 * audio focus management, offline voice preference, and support for Tamil (ta-IN),
 * Hindi (hi-IN), English (en-US / en-IN), and other device locales.
 */
@Suppress("DEPRECATION")
class NativeAndroidTts(private val context: Context) :
    TextToSpeech.OnInitListener,
    AudioManager.OnAudioFocusChangeListener {

    companion object {
        private const val TAG = "NativeAndroidTts"
    }

    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
    private var audioFocusRequest: AudioFocusRequest? = null
    private var tts: TextToSpeech? = null
    @Volatile
    private var activeUtteranceId: String? = null
    var isInitialized: Boolean = false
        private set

    var onStart: ((utteranceId: String) -> Unit)? = null
    var onDone: ((utteranceId: String) -> Unit)? = null
    var onError: ((utteranceId: String, error: String) -> Unit)? = null

    private var pendingInitCallback: ((Boolean) -> Unit)? = null

    fun initialize(onReady: ((Boolean) -> Unit)? = null) {
        if (isInitialized && tts != null) {
            onReady?.invoke(true)
            return
        }
        pendingInitCallback = onReady
        tts = TextToSpeech(context, this)
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            isInitialized = true
            setupProgressListener()
            Log.i(TAG, "Native Android TextToSpeech initialized successfully.")
            pendingInitCallback?.invoke(true)
        } else {
            isInitialized = false
            Log.e(TAG, "Native Android TextToSpeech initialization failed with status $status.")
            pendingInitCallback?.invoke(false)
        }
        pendingInitCallback = null
    }

    private fun setupProgressListener() {
        tts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {
                utteranceId?.let {
                    if (it == activeUtteranceId) {
                        onStart?.invoke(it)
                    }
                }
            }

            override fun onDone(utteranceId: String?) {
                utteranceId?.let {
                    if (it == activeUtteranceId) {
                        activeUtteranceId = null
                        abandonAudioFocus()
                        onDone?.invoke(it)
                    }
                }
            }

            @Deprecated("Deprecated in Java")
            override fun onError(utteranceId: String?) {
                utteranceId?.let {
                    if (it == activeUtteranceId) {
                        activeUtteranceId = null
                        abandonAudioFocus()
                        onError?.invoke(it, "TTS synthesis failed")
                    }
                }
            }

            override fun onError(utteranceId: String?, errorCode: Int) {
                utteranceId?.let {
                    if (it == activeUtteranceId) {
                        activeUtteranceId = null
                        abandonAudioFocus()
                        onError?.invoke(it, "TTS error code: $errorCode")
                    }
                }
            }
        })
    }

    /**
     * Resolves a language code (e.g. 'ta', 'ta-IN', 'hi', 'en') to a [Locale].
     */
    fun resolveLocale(languageCode: String): Locale {
        val clean = languageCode.trim().lowercase()
        return when {
            clean.startsWith("ta") -> Locale("ta", "IN")
            clean.startsWith("hi") -> Locale("hi", "IN")
            clean.startsWith("en_in") || clean == "en-in" -> Locale("en", "IN")
            clean.startsWith("en") -> Locale.US
            clean.contains("-") -> {
                val parts = clean.split("-")
                Locale(parts[0], parts[1].uppercase())
            }
            clean.contains("_") -> {
                val parts = clean.split("_")
                Locale(parts[0], parts[1].uppercase())
            }
            else -> Locale(clean)
        }
    }

    /**
     * Selects the highest-quality local offline voice matching [locale] if available.
     * Strictly filters out network-dependent voices to preserve offline privacy.
     */
    private fun selectBestOfflineVoice(locale: Locale) {
        try {
            val voices = tts?.voices ?: return
            val offlineMatches = voices.filter { v ->
                !v.isNetworkConnectionRequired &&
                    v.locale.language.equals(locale.language, ignoreCase = true)
            }
            if (offlineMatches.isEmpty()) return

            val bestVoice = offlineMatches.maxWithOrNull(
                compareBy<Voice>(
                    { it.locale.country.equals(locale.country, ignoreCase = true) },
                    { it.quality },
                    { -it.latency }
                )
            )
            if (bestVoice != null) {
                tts?.voice = bestVoice
            }
        } catch (e: Exception) {
            Log.w(TAG, "Non-fatal error selecting offline voice: ${e.message}")
        }
    }

    /**
     * Synthesizes and speaks text directly through the Android audio system offline.
     */
    fun speak(
        text: String,
        utteranceId: String,
        speed: Float = 1.0f,
        pitch: Float = 1.0f,
        language: String = "en"
    ): Boolean {
        if (!isInitialized || tts == null) {
            Log.w(TAG, "Cannot speak: TTS not initialized")
            return false
        }

        if (!requestAudioFocus()) {
            Log.w(TAG, "Audio focus not granted for native TTS playback")
        }

        val locale = resolveLocale(language)
        val langResult = tts?.setLanguage(locale)
        if (langResult == TextToSpeech.LANG_MISSING_DATA || langResult == TextToSpeech.LANG_NOT_SUPPORTED) {
            Log.w(TAG, "Locale $locale not directly supported, falling back to default")
        }
        selectBestOfflineVoice(locale)

        tts?.setSpeechRate(speed.coerceIn(0.5f, 2.0f))
        tts?.setPitch(pitch.coerceIn(0.5f, 2.0f))

        // Force strictly offline local synthesis (no cloud API)
        val params = Bundle().apply {
            putString(TextToSpeech.Engine.KEY_FEATURE_NETWORK_SYNTHESIS, "false")
        }

        activeUtteranceId = utteranceId
        val result = tts?.speak(text, TextToSpeech.QUEUE_FLUSH, params, utteranceId)
        if (result != TextToSpeech.SUCCESS) {
            activeUtteranceId = null
            abandonAudioFocus()
            return false
        }
        return true
    }

    /**
     * Synthesizes speech to an offline WAV file for inspection or cached playback.
     */
    fun synthesizeToFile(
        text: String,
        outputPath: String,
        utteranceId: String,
        speed: Float = 1.0f,
        pitch: Float = 1.0f,
        language: String = "en"
    ): Boolean {
        if (!isInitialized || tts == null) {
            Log.w(TAG, "Cannot synthesize to file: TTS not initialized")
            return false
        }

        val locale = resolveLocale(language)
        tts?.setLanguage(locale)
        selectBestOfflineVoice(locale)
        tts?.setSpeechRate(speed.coerceIn(0.5f, 2.0f))
        tts?.setPitch(pitch.coerceIn(0.5f, 2.0f))

        val outputFile = File(outputPath)
        outputFile.parentFile?.mkdirs()

        val params = Bundle().apply {
            putString(TextToSpeech.Engine.KEY_FEATURE_NETWORK_SYNTHESIS, "false")
        }

        activeUtteranceId = utteranceId
        val result = tts?.synthesizeToFile(text, params, outputFile, utteranceId)
        return result == TextToSpeech.SUCCESS
    }

    /**
     * Checks if a language is available offline on the device.
     */
    fun isLanguageAvailable(languageCode: String): Boolean {
        if (!isInitialized || tts == null) return false
        val locale = resolveLocale(languageCode)
        val status = tts?.isLanguageAvailable(locale) ?: TextToSpeech.LANG_NOT_SUPPORTED
        return status >= TextToSpeech.LANG_AVAILABLE
    }

    /**
     * Lists available system voices with metadata.
     */
    fun getAvailableVoices(): List<Map<String, Any>> {
        if (!isInitialized || tts == null) return emptyList()
        val voiceList = mutableListOf<Map<String, Any>>()
        try {
            val voices: Set<Voice>? = tts?.voices
            voices?.forEach { v ->
                // Filter out network-only voices to guarantee offline compliance
                if (!v.isNetworkConnectionRequired) {
                    voiceList.add(
                        mapOf(
                            "name" to v.name,
                            "locale" to v.locale.toLanguageTag(),
                            "language" to v.locale.language,
                            "country" to v.locale.country,
                            "latency" to v.latency,
                            "quality" to v.quality,
                            "isNetwork" to v.isNetworkConnectionRequired
                        )
                    )
                }
            }
        } catch (e: Exception) {
            Log.w(TAG, "Error querying system voices: ${e.message}")
        }
        return voiceList
    }

    fun stop() {
        activeUtteranceId = null
        try {
            tts?.stop()
        } catch (e: Exception) {
            Log.w(TAG, "Error stopping TTS: ${e.message}")
        } finally {
            abandonAudioFocus()
        }
    }

    fun release() {
        activeUtteranceId = null
        try {
            tts?.stop()
            tts?.shutdown()
            tts = null
            isInitialized = false
        } catch (e: Exception) {
            Log.w(TAG, "Error shutting down TTS: ${e.message}")
        } finally {
            abandonAudioFocus()
        }
    }

    private fun requestAudioFocus(): Boolean {
        val am = audioManager ?: return true
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                .setOnAudioFocusChangeListener(this)
                .build()
            audioFocusRequest = request
            am.requestAudioFocus(request) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            am.requestAudioFocus(
                this,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonAudioFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let {
                am.abandonAudioFocusRequest(it)
                audioFocusRequest = null
            }
        } else {
            am.abandonAudioFocus(this)
        }
    }

    override fun onAudioFocusChange(focusChange: Int) {
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                Log.w(TAG, "Audio focus lost ($focusChange). Stopping native TTS.")
                stop()
            }
        }
    }
}
