package com.xorvo.cheers.alerts

import com.xorvo.cheers.data.PushMode
import com.xorvo.cheers.data.PushSettings
import com.xorvo.cheers.data.PushSound
import com.xorvo.cheers.data.SharedItem

data class EvaluatedAlert(
  val itemID: String,
  val title: String,
  val subtitle: String,
  val body: String,
  val sound: PushSound,
  val attention: Boolean,
)

/**
 * Evaluates incoming shared items against the phone's local notification settings.
 * Mirrors server/src/push.rs filtering, TTL, preview truncation, and sound selection rules.
 */
object AlertEvaluator {
  const val TTL_SECONDS: Double = 900.0

  fun evaluate(
    knownItemIDs: Set<String>,
    myDeviceID: String,
    settings: PushSettings,
    incomingItems: List<SharedItem>,
    nowEpochSeconds: Double,
  ): List<EvaluatedAlert> {
    if (settings.mode == PushMode.OFF) return emptyList()
    val mutedDevicesLower = settings.mutedDevices.mapTo(HashSet()) { it.lowercase() }
    val mutedSources = settings.mutedSources.toHashSet()
    val alerts = mutableListOf<EvaluatedAlert>()

    // Iterate oldest-to-newest among newly arrived items so alerts arrive in order.
    for (item in incomingItems.asReversed()) {
      if (item.id in knownItemIDs) continue
      if (item.deviceID.equals(myDeviceID, ignoreCase = true)) continue
      if (item.read) continue
      if (item.date < nowEpochSeconds - TTL_SECONDS) continue
      if (!item.attention && item.progress != null && item.progress < 100) continue
      if (item.deviceID != null && item.deviceID.lowercase() in mutedDevicesLower) continue
      if (item.source in mutedSources) continue
      if (settings.mode == PushMode.ATTENTION && !item.attention) continue

      val sound = settings.sourceSounds[item.source] ?: settings.sound
      val (title, subtitle, body) = if (settings.privatePreview) {
        Triple("Cheers", "", "You have a new notification.")
      } else {
        val contextParts = mutableListOf<String>()
        val candidates = listOf(
          preview(item.source.trim(), 80, multiline = false),
          preview((item.deviceName ?: "").trim(), 100, multiline = false),
          item.progress?.let { "$it%" }.orEmpty(),
          preview((item.subtitle ?: "").trim(), 120, multiline = false),
        )
        for (field in candidates) {
          if (field.isNotEmpty() && field !in contextParts) {
            contextParts.add(field)
          }
        }
        Triple(
          preview(item.title, 120, multiline = false).ifEmpty { "Cheers" },
          contextParts.joinToString(" · "),
          preview(item.message, 440, multiline = true),
        )
      }

      alerts.add(
        EvaluatedAlert(
          itemID = item.id,
          title = title,
          subtitle = subtitle,
          body = body,
          sound = sound,
          attention = item.attention,
        )
      )
    }
    return alerts
  }

  internal fun preview(text: String, max: Int, multiline: Boolean): String {
    val sb = StringBuilder()
    var count = 0
    var truncated = false
    var i = 0
    while (i < text.length) {
      val cp = text.codePointAt(i)
      val charCount = Character.charCount(cp)
      if (count >= max) {
        truncated = true
        break
      }
      if (Character.isISOControl(cp) && !(multiline && cp == '\n'.code)) {
        sb.append(' ')
      } else {
        sb.appendCodePoint(cp)
      }
      count++
      i += charCount
    }
    if (truncated) sb.append('…')
    return sb.toString()
  }
}
