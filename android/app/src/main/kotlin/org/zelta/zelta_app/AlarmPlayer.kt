package org.zelta.zelta_app

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import kotlin.math.PI
import kotlin.math.sin

/** Synthesizes alarm tones on USAGE_ALARM so they cut through silent mode. */
class AlarmPlayer(context: Context) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val vibrator: Vibrator = if (Build.VERSION.SDK_INT >= 31) {
        context.getSystemService(VibratorManager::class.java).defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
    }
    private val main = Handler(Looper.getMainLooper())
    private var track: AudioTrack? = null
    private var playingKey: String = "IDLE"
    private var stopTestRunnable: Runnable? = null

    fun isVolumeLow(): Boolean {
        val min = if (Build.VERSION.SDK_INT >= 28) {
            audio.getStreamMinVolume(AudioManager.STREAM_ALARM)
        } else {
            0
        }
        return audio.getStreamVolume(AudioManager.STREAM_ALARM) <= min
    }

    fun play(level: String, soundEnabled: Boolean = true, vibrationEnabled: Boolean = true) {
        cancelTestStop()
        val key = "$level|$soundEnabled|$vibrationEnabled"
        if (key == playingKey) return
        stop()
        if (level == "IDLE" || level == "CLEAR" || (!soundEnabled && !vibrationEnabled)) {
            playingKey = "IDLE"
            return
        }
        playingKey = key
        when (level) {
            "WARNING" -> start(
                tones(1.0, 0.5) { t -> if (t % 0.4 < 0.2 && t < 0.8) 660.0 else 0.0 },
                loop = false,
                vibration = longArrayOf(0, 200, 200, 200),
                soundEnabled = soundEnabled,
                vibrationEnabled = vibrationEnabled,
            )
            "DANGER" -> start(
                tones(0.6, 1.0) { t -> if (t < 0.3) 950.0 else 1400.0 },
                loop = true,
                vibration = longArrayOf(0, 500, 100),
                soundEnabled = soundEnabled,
                vibrationEnabled = vibrationEnabled,
            )
            "FAULT" -> start(
                tones(3.0, 0.8) { t -> if (t < 0.6 && t % 0.3 < 0.2) 520.0 else 0.0 },
                loop = true,
                vibration = longArrayOf(0, 300, 2700),
                soundEnabled = soundEnabled,
                vibrationEnabled = vibrationEnabled,
            )
            else -> playingKey = "IDLE"
        }
    }

    fun playTest(level: String = "DANGER", soundEnabled: Boolean = true, vibrationEnabled: Boolean = true) {
        stop()
        playingKey = "TEST_$level"
        when (level) {
            "WARNING" -> start(
                tones(1.0, 0.5) { t -> if (t % 0.4 < 0.2 && t < 0.8) 660.0 else 0.0 },
                loop = false,
                vibration = longArrayOf(0, 200, 200, 200),
                soundEnabled = soundEnabled,
                vibrationEnabled = vibrationEnabled,
            )
            "FAULT" -> start(
                tones(1.2, 0.8) { t -> if (t < 0.6 && t % 0.3 < 0.2) 520.0 else 0.0 },
                loop = false,
                vibration = longArrayOf(0, 250, 150, 250),
                soundEnabled = soundEnabled,
                vibrationEnabled = vibrationEnabled,
            )
            else -> start(
                tones(0.8, 0.85) { t -> if (t < 0.4) 880.0 else 1280.0 },
                loop = true,
                vibration = longArrayOf(0, 350, 150),
                soundEnabled = soundEnabled,
                vibrationEnabled = vibrationEnabled,
            )
        }
        val r = Runnable { stop() }
        stopTestRunnable = r
        main.postDelayed(r, 1800)
    }

    fun stop() {
        cancelTestStop()
        track?.let {
            runCatching { it.stop() }
            it.release()
        }
        track = null
        runCatching { vibrator.cancel() }
        playingKey = "IDLE"
    }

    private fun cancelTestStop() {
        stopTestRunnable?.let { main.removeCallbacks(it) }
        stopTestRunnable = null
    }

    private fun start(
        samples: ShortArray,
        loop: Boolean,
        vibration: LongArray,
        soundEnabled: Boolean,
        vibrationEnabled: Boolean,
    ) {
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        if (soundEnabled) {
            val format = AudioFormat.Builder()
                .setSampleRate(SAMPLE_RATE)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .build()
            val t = AudioTrack.Builder()
                .setAudioAttributes(attrs)
                .setAudioFormat(format)
                .setBufferSizeInBytes(samples.size * 2)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .build()
            t.write(samples, 0, samples.size)
            if (loop) t.setLoopPoints(0, samples.size, -1)
            t.play()
            track = t
        }
        if (vibrationEnabled) {
            val effect = VibrationEffect.createWaveform(vibration, if (loop) 0 else -1)
            runCatching { vibrator.vibrate(effect, attrs) }
        }
    }

    private fun tones(seconds: Double, loudness: Double, frequencyAt: (Double) -> Double): ShortArray {
        val count = (SAMPLE_RATE * seconds).toInt()
        val out = ShortArray(count)
        var phase = 0.0
        for (i in 0 until count) {
            val f = frequencyAt(i.toDouble() / SAMPLE_RATE)
            phase += 2.0 * PI * f / SAMPLE_RATE
            out[i] = if (f <= 0.0) 0 else (sin(phase) * loudness * Short.MAX_VALUE * 0.7).toInt().toShort()
        }
        return out
    }

    companion object {
        private const val SAMPLE_RATE = 16000
    }
}
