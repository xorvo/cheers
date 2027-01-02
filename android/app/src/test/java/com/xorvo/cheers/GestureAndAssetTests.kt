package com.xorvo.cheers

import com.xorvo.cheers.data.CheersJson
import com.xorvo.cheers.data.PushMode
import com.xorvo.cheers.data.PushSettings
import com.xorvo.cheers.data.PushSound
import com.xorvo.cheers.design.CheersDesign
import com.xorvo.cheers.feedback.GestureFeedback
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GestureAndAssetTests {
  @Test
  fun volumeRespectsOptOutAndClampsRange() {
    assertEquals(0.80f, GestureFeedback.effectiveSoundLevel(true, GestureFeedback.DEFAULT_VOLUME), 0.001f)
    assertEquals(0f, GestureFeedback.effectiveSoundLevel(false, 0.35f), 0.001f)
    assertEquals(0.35f, GestureFeedback.effectiveSoundLevel(true, 0.35f), 0.001f)
    assertEquals(1f, GestureFeedback.effectiveSoundLevel(true, 2.0f), 0.001f)
    assertEquals(0f, GestureFeedback.effectiveSoundLevel(true, -0.5f), 0.001f)
  }

  @Test
  fun hapticsFollowRecordedKeyContacts() {
    for (event in GestureFeedback.Event.entries) {
      val expectedTimes = when (event) {
        GestureFeedback.Event.RESTORE -> listOf(0.0, 0.082)
        GestureFeedback.Event.REVEAL -> listOf(0.0, 0.081)
        else -> listOf(0.0)
      }
      assertEquals(expectedTimes, event.taps.map { it.timeSeconds })
      for (tap in event.taps) {
        assertTrue(tap.intensity in 0.1f..0.6f)
        assertTrue(tap.sharpness in 0f..1f)
      }
    }
    assertTrue(GestureFeedback.Event.RESTORE.taps[0].sharpness < GestureFeedback.Event.RESTORE.taps[1].sharpness)
    assertTrue(GestureFeedback.Event.REVEAL.taps[0].sharpness > GestureFeedback.Event.REVEAL.taps[1].sharpness)
    assertTrue(GestureFeedback.Event.DISMISS.taps[0].intensity > GestureFeedback.Event.OPEN.taps[0].intensity)
    assertTrue(GestureFeedback.Event.ACTION.taps[0].intensity < GestureFeedback.Event.FILTER.taps[0].intensity)
  }

  @Test
  fun pushSettingsWireCompatibilityWithLegacyCache() {
    val legacy = """{"mode":"all","sound":"silent","privatePreview":true,"sourceSounds":{"CI":"Clink"},"mutedDevices":[]}"""
    val decoded = CheersJson.decodeFromString(PushSettings.serializer(), legacy)
    assertEquals(PushMode.ALL, decoded.mode)
    assertEquals(PushSound.SILENT, decoded.sound)
    assertEquals(mapOf("CI" to PushSound.CLINK), decoded.sourceSounds)
    assertTrue(decoded.mutedSources.isEmpty())
    assertTrue(decoded.liveBackgroundSync)

    val withMutes = decoded.copy(mutedSources = listOf("CI", "Build box"))
    val encodedWithMutes = CheersJson.encodeToString(PushSettings.serializer(), withMutes)
    assertTrue(encodedWithMutes.contains("mutedSources"))
    assertEquals(withMutes, CheersJson.decodeFromString(PushSettings.serializer(), encodedWithMutes))

    val encodedWithoutMutes = CheersJson.encodeToString(PushSettings.serializer(), decoded)
    assertFalse(encodedWithoutMutes.contains("mutedSources"))
  }

  @Test
  fun bundledDesignTokensSoundsAndIconsArePresent() {
    assertEquals(0xFFC1FC4CL, CheersDesign.Color.accent)
    assertEquals(0xFF080908L, CheersDesign.Color.canvas)

    val resDir = File("src/main/res")
    assertTrue("Expected res dir at ${resDir.absolutePath}", resDir.isDirectory)

    // All 8 alert WAVs + 6 gesture WAVs
    val rawDir = File(resDir, "raw")
    val expectedRaw = listOf(
      "alert_bloom", "alert_clink", "alert_drift", "alert_failure",
      "alert_knock", "alert_pebble", "alert_pop", "alert_success",
      "gesture_drop", "gesture_felt", "gesture_lift", "gesture_octave",
      "gesture_pulse", "gesture_softc",
    )
    for (name in expectedRaw) {
      val wav = File(rawDir, "$name.wav")
      assertTrue("Missing raw audio $name.wav", wav.isFile && wav.length() > 44)
      val header = wav.inputStream().use { it.readNBytes(12) }.toString(Charsets.US_ASCII)
      assertTrue("Expected RIFF WAVE header for $name.wav", header.startsWith("RIFF") && header.endsWith("WAVE"))
    }

    // All 16 Soft vector drawables + Cue & status vectors
    val drawableDir = File(resDir, "drawable")
    val expectedDrawables = listOf(
      "ic_welcome_mark", "ic_launcher_background", "ic_launcher_foreground", "ic_launcher_monochrome",
      "ic_status_idle", "ic_status_unread", "ic_status_attention",
      "ic_soft_attention", "ic_soft_close", "ic_soft_copy", "ic_soft_dismiss",
      "ic_soft_done", "ic_soft_filter", "ic_soft_inbox", "ic_soft_link",
      "ic_soft_mute", "ic_soft_paired", "ic_soft_read", "ic_soft_restore",
      "ic_soft_save", "ic_soft_search", "ic_soft_sync", "ic_soft_unread",
    )
    for (name in expectedDrawables) {
      val xml = File(drawableDir, "$name.xml")
      assertTrue("Missing vector drawable $name.xml", xml.isFile && xml.length() > 50)
    }
  }
}
