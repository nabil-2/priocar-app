package de.nabil.priocar

import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin

/** Short notification sound. Does not start a MediaSession or change device volume. */
internal class GreenTone(private val context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private var track: AudioTrack? = null
    private val release = Runnable { close() }

    // One softly damped note with a short attack to avoid clicks.
    private val waveform by lazy {
        ShortArray(RATE / 4) { i ->
            val t = i.toDouble() / RATE
            val envelope = min(1.0, t * 100) * exp(-20 * t) * min(1.0, (.25 - t) * 100)
            (5200 * envelope * sin(2 * PI * 784 * t)).toInt().toShort()
        }
    }

    fun play(deadline: Long) {
        if (track != null || deadline - System.currentTimeMillis() !in 1L..500L) return
        try {
            val audio = context.getSystemService(AudioManager::class.java)
            val notices = context.getSystemService(NotificationManager::class.java)
            if (audio.mode != AudioManager.MODE_NORMAL ||
                audio.ringerMode != AudioManager.RINGER_MODE_NORMAL ||
                audio.getStreamVolume(AudioManager.STREAM_NOTIFICATION) == 0 ||
                notices.currentInterruptionFilter != NotificationManager.INTERRUPTION_FILTER_ALL) return
            val samples = waveform
            val player = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                .setAudioFormat(AudioFormat.Builder().setSampleRate(RATE)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                .setTransferMode(AudioTrack.MODE_STATIC)
                .setBufferSizeInBytes(samples.size * 2)
                .build()
            track = player
            if (player.write(samples, 0, samples.size) != samples.size ||
                deadline <= System.currentTimeMillis()) return close()
            player.play()
            handler.postDelayed(release, 650L)
        } catch (_: RuntimeException) {
            close()
        }
    }

    fun close() {
        handler.removeCallbacks(release)
        runCatching { track?.release() }
        track = null
    }

    private companion object { const val RATE = 24000 }
}
