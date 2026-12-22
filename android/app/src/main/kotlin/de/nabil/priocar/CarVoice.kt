package de.nabil.priocar

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

/** Session-only navigation prompts. One instance per surface, on the main thread. */
internal class CarVoice(context: Context, private val onError: (String) -> Unit = {}) {
    private val app = context.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val audio = app.getSystemService(AudioManager::class.java)
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
    private var engine: TextToSpeech? = null
    private var focus: AudioFocusRequest? = null
    private var ready = false
    private var closed = false
    private var generation = 0L
    private var sequence = 0L
    private var utterance: String? = null
    private var previous: CarTurn? = null
    private var announced = false
    private var manual: (() -> Unit)? = null

    var enabled = false
        private set

    private val loadTimeout = Runnable { if (enabled && !ready) unavailable() }
    private val manualStartTimeout = Runnable { silence() }
    private val stale = Runnable { silence() }
    private val speechTimeout = Runnable { silence() }

    fun toggle() {
        if (closed) return
        if (enabled) {
            disable()
            return
        }
        enabled = true
        val attempt = ++generation
        main.postDelayed(loadTimeout, 10_000)
        engine = runCatching {
            TextToSpeech(app) { status ->
                // Some engines report failure before their constructor returns.
                main.post {
                    if (generation == attempt && enabled) initialize(status)
                }
            }
        }.getOrNull()
        if (engine == null) unavailable()
    }

    private fun initialize(status: Int) {
        main.removeCallbacks(loadTimeout)
        val tts = engine ?: return unavailable()
        ready = status == TextToSpeech.SUCCESS && runCatching {
            val voice = tts.voices.orEmpty().filter {
                it.locale.language == Locale.GERMAN.language &&
                    !it.isNetworkConnectionRequired &&
                    TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
            }.maxWithOrNull(compareBy({ it.locale.country == "DE" }, { it.quality }))
                ?: return@runCatching false
            tts.setVoice(voice) == TextToSpeech.SUCCESS &&
                tts.setAudioAttributes(attributes) == TextToSpeech.SUCCESS &&
                tts.setOnUtteranceProgressListener(listener) == TextToSpeech.SUCCESS
        }.getOrDefault(false)
        if (!ready) return unavailable()
        // Automatic guidance still waits for the next current frame. The phone
        // can request one prompt while loading, subject to a fresh validity check.
        val pending = manual
        manual = null
        pending?.invoke()
    }

    fun repeat(phrase: String, current: () -> Boolean) {
        if (closed) return
        silence()
        if (!enabled) toggle()
        if (!enabled) return
        // A slow voice can acknowledge speak() well before audio actually
        // starts. Drop a queued phrase if that delay makes it stale.
        main.postDelayed(manualStartTimeout, 1800)
        val play: () -> Unit = { if (current()) speak(phrase) }
        if (ready) play() else manual = play
    }

    private val listener = object : UtteranceProgressListener() {
        override fun onStart(id: String?) {
            main.post { if (id != null && id == utterance) main.removeCallbacks(manualStartTimeout) }
        }
        override fun onDone(id: String?) {
            main.post { if (id != null && id == utterance) release() }
        }
        @Deprecated("Required by UtteranceProgressListener")
        override fun onError(id: String?) {
            main.post { if (id != null && id == utterance) unavailable() }
        }
        override fun onStop(id: String?, interrupted: Boolean) = onDone(id)
    }

    fun update(turn: CarTurn?) {
        if (!ready) return
        if (turn == null || turn.offRoute || turn.next <= 0 || turn.cue.isBlank()) {
            silence()
            return
        }
        // Distance decreases monotonically on a step. An increase can also
        // distinguish two consecutive identical turns on an unnamed road.
        val old = previous
        if (old == null || old.destination != turn.destination || old.kind != turn.kind ||
            old.cue != turn.cue || turn.next > old.next) {
            silence()
            announced = false
        }
        previous = turn
        if (!announced && turn.next in 25..160) {
            announced = true
            // Only the locally generated maneuver, never arbitrary place names.
            val action = turn.cue.substringBefore(" · ").replaceFirstChar { it.lowercase(Locale.GERMAN) }
            val phrase = if (turn.cue.startsWith("Ziel")) "Das Ziel liegt in ${turn.next} Metern."
                else "In ${turn.next} Metern $action."
            speak(phrase)
        }
        if (utterance != null) {
            main.removeCallbacks(stale)
            main.postDelayed(stale, 2200)
        }
    }

    private fun speak(phrase: String) {
        val tts = engine ?: return
        val manager = audio ?: return unavailable()
        val id = "turn-${++sequence}"
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener({ change ->
                if (change < 0 && utterance == id) silence()
            }, main)
            .build()
        if (runCatching { manager.requestAudioFocus(request) }.getOrNull() !=
            AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return
        focus = request
        utterance = id
        main.postDelayed(speechTimeout, 6500)
        if (runCatching { tts.speak(phrase, TextToSpeech.QUEUE_FLUSH, null, id) }
                .getOrNull() != TextToSpeech.SUCCESS) unavailable()
    }

    private fun release() {
        main.removeCallbacks(manualStartTimeout)
        main.removeCallbacks(stale)
        main.removeCallbacks(speechTimeout)
        utterance = null
        focus?.let { runCatching { audio?.abandonAudioFocusRequest(it) } }
        focus = null
    }

    private fun silence() {
        manual = null
        if (utterance != null) runCatching { engine?.stop() }
        release()
    }

    private fun unavailable() {
        disable()
        if (!closed) onError("Deutsche Offline-Sprachausgabe nicht verfügbar")
    }

    private fun disable() {
        generation++
        main.removeCallbacks(loadTimeout)
        enabled = false
        ready = false
        previous = null
        announced = false
        silence()
        runCatching { engine?.shutdown() }
        engine = null
    }

    fun close() {
        closed = true
        disable()
    }
}
