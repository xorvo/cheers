package com.xorvo.cheers.feedback

import android.content.Context
import android.content.SharedPreferences
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.xorvo.cheers.R
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

data class GestureFeedbackPreferences(
  val hapticsEnabled: Boolean = true,
  val soundsEnabled: Boolean = true,
  val volume: Float = GestureFeedback.DEFAULT_VOLUME,
)

/**
 * Feedback belongs to intentional actions. Sync, screen appearance and alert
 * routing never trigger it. Mirrors ios/App/GestureFeedback.swift.
 */
class GestureFeedback(context: Context) {
  data class Tap(
    val timeSeconds: Double,
    val intensity: Float,
    val sharpness: Float,
  )

  enum class Event(
    val soundName: String,
    val title: String,
    val rawResId: Int,
    val taps: List<Tap>,
  ) {
    OPEN(
      soundName = "Felt",
      title = "Open",
      rawResId = R.raw.gesture_felt,
      taps = listOf(Tap(0.0, 0.39f, 0.35f)),
    ),
    DISMISS(
      soundName = "Octave",
      title = "Dismiss",
      rawResId = R.raw.gesture_octave,
      taps = listOf(Tap(0.0, 0.51f, 0.19f)),
    ),
    RESTORE(
      soundName = "Lift",
      title = "Restore",
      rawResId = R.raw.gesture_lift,
      taps = listOf(
        Tap(0.0, 0.24f, 0.18f),
        Tap(0.082, 0.39f, 0.45f),
      ),
    ),
    REVEAL(
      soundName = "Drop",
      title = "Reveal filters",
      rawResId = R.raw.gesture_drop,
      taps = listOf(
        Tap(0.0, 0.19f, 0.48f),
        Tap(0.081, 0.32f, 0.17f),
      ),
    ),
    FILTER(
      soundName = "SoftC",
      title = "Change filter",
      rawResId = R.raw.gesture_softc,
      taps = listOf(Tap(0.0, 0.30f, 0.31f)),
    ),
    ACTION(
      soundName = "Pulse",
      title = "Read, save, mute",
      rawResId = R.raw.gesture_pulse,
      taps = listOf(Tap(0.0, 0.22f, 0.20f)),
    );

    val displaySoundName: String
      get() = if (this == FILTER) "Soft C" else soundName
  }

  private val prefs: SharedPreferences =
    context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
  private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
  private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
    (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
  } else {
    @Suppress("DEPRECATION")
    context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
  }

  private val soundPool: SoundPool = SoundPool.Builder()
    .setMaxStreams(4)
    .setAudioAttributes(
      AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()
    )
    .build()

  private val soundIds: Map<Event, Int> = Event.entries.associateWith { event ->
    soundPool.load(context, event.rawResId, 1)
  }

  private val _preferences = MutableStateFlow(readPrefs())
  val preferences: StateFlow<GestureFeedbackPreferences> = _preferences.asStateFlow()

  private fun readPrefs(): GestureFeedbackPreferences = GestureFeedbackPreferences(
    hapticsEnabled = prefs.getBoolean(HAPTICS_KEY, true),
    soundsEnabled = prefs.getBoolean(SOUNDS_KEY, true),
    volume = clampVolume(prefs.getFloat(VOLUME_KEY, DEFAULT_VOLUME)),
  )

  fun setHapticsEnabled(enabled: Boolean) {
    prefs.edit().putBoolean(HAPTICS_KEY, enabled).apply()
    _preferences.value = readPrefs()
    if (enabled) previewHaptic()
  }

  fun setSoundsEnabled(enabled: Boolean) {
    prefs.edit().putBoolean(SOUNDS_KEY, enabled).apply()
    _preferences.value = readPrefs()
    if (enabled) playSound(Event.OPEN)
  }

  fun setVolume(volume: Float) {
    val clamped = clampVolume(volume)
    prefs.edit().putFloat(VOLUME_KEY, clamped).apply()
    _preferences.value = readPrefs()
  }

  fun play(event: Event) {
    val current = _preferences.value
    val level = effectiveSoundLevel(current.soundsEnabled, current.volume)
    play(event, level = level, haptics = current.hapticsEnabled)
  }

  fun previewHaptic() {
    play(Event.OPEN, level = 0f, haptics = true)
  }

  fun playSound(event: Event) {
    val current = _preferences.value
    play(event, level = effectiveSoundLevel(current.soundsEnabled, current.volume), haptics = false)
  }

  fun swipeThreshold() {
    if (!_preferences.value.hapticsEnabled) return
    val vib = vibrator ?: return
    if (!vib.hasVibrator()) return
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      vib.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK))
    } else {
      vib.vibrate(VibrationEffect.createOneShot(12, 80))
    }
  }

  private fun play(event: Event, level: Float, haptics: Boolean) {
    if (level <= 0f && !haptics) return
    if (haptics) playHaptics(event)
    if (level > 0f && audioManager.ringerMode == AudioManager.RINGER_MODE_NORMAL) {
      val id = soundIds[event] ?: return
      soundPool.play(id, level, level, 1, 0, 1.0f)
    }
  }

  private fun playHaptics(event: Event) {
    val vib = vibrator ?: return
    if (!vib.hasVibrator()) return
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
      vib.areAllPrimitivesSupported(
        VibrationEffect.Composition.PRIMITIVE_CLICK,
        VibrationEffect.Composition.PRIMITIVE_THUD,
      )
    ) {
      val composition = VibrationEffect.startComposition()
      var lastMs = 0
      for (tap in event.taps) {
        val targetMs = (tap.timeSeconds * 1000.0).roundToInt()
        val delayMs = (targetMs - lastMs).coerceAtLeast(0)
        val primitive = if (tap.sharpness >= 0.30f) {
          VibrationEffect.Composition.PRIMITIVE_CLICK
        } else {
          VibrationEffect.Composition.PRIMITIVE_THUD
        }
        composition.addPrimitive(primitive, tap.intensity.coerceIn(0.1f, 1f), delayMs)
        lastMs = targetMs
      }
      vib.vibrate(composition.compose())
      return
    }
    // Fallback timed waveform for Android 8–10 or devices without primitive composition.
    val timings = mutableListOf<Long>()
    val amplitudes = mutableListOf<Int>()
    var cursorMs = 0L
    for (tap in event.taps) {
      val startMs = (tap.timeSeconds * 1000.0).roundToInt().toLong()
      val gap = (startMs - cursorMs).coerceAtLeast(0L)
      timings.add(gap)
      amplitudes.add(0)
      val pulseMs = if (tap.sharpness >= 0.30f) 14L else 22L
      timings.add(pulseMs)
      amplitudes.add((tap.intensity * 255f).roundToInt().coerceIn(30, 255))
      cursorMs = startMs + pulseMs
    }
    vib.vibrate(VibrationEffect.createWaveform(timings.toLongArray(), amplitudes.toIntArray(), -1))
  }

  fun release() {
    soundPool.release()
  }

  companion object {
    const val PREFS_NAME = "cheers_gesture_feedback"
    const val HAPTICS_KEY = "gestureHaptics"
    const val SOUNDS_KEY = "gestureSounds"
    const val VOLUME_KEY = "gestureVolume"
    const val DEFAULT_VOLUME = 0.80f

    fun clampVolume(level: Float): Float = level.coerceIn(0f, 1f)

    fun effectiveSoundLevel(soundsEnabled: Boolean, volume: Float): Float =
      if (!soundsEnabled) 0f else clampVolume(volume)
  }
}
