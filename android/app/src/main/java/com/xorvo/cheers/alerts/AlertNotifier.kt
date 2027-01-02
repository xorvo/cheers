package com.xorvo.cheers.alerts

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.xorvo.cheers.MainActivity
import com.xorvo.cheers.R
import com.xorvo.cheers.data.AlertSink
import com.xorvo.cheers.data.Pairing
import com.xorvo.cheers.data.PushMode
import com.xorvo.cheers.data.PushSettings
import com.xorvo.cheers.data.PushSound
import com.xorvo.cheers.design.CheersDesign

class AlertNotifier(private val context: Context) : AlertSink {
  private val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
  private var previewPlayer: MediaPlayer? = null

  fun ensureChannels() {
    val channels = mutableListOf<NotificationChannel>()

    // Low-priority silent channel for optional live LAN/VPN background sync status.
    channels.add(
      NotificationChannel(
        CHANNEL_SYNC_SERVICE,
        "Background sync",
        NotificationManager.IMPORTANCE_MIN,
      ).apply {
        description = "Keeps Cheers connected to your private server for instant alerts."
        setShowBadge(false)
        setSound(null, null)
        enableVibration(false)
      }
    )

    val audioAttrs = AudioAttributes.Builder()
      .setUsage(AudioAttributes.USAGE_NOTIFICATION)
      .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
      .build()

    // One channel per sound choice so Android natively plays per-source Cheers sounds.
    for (sound in PushSound.entries) {
      val importance = if (sound == PushSound.SILENT) {
        NotificationManager.IMPORTANCE_DEFAULT
      } else {
        NotificationManager.IMPORTANCE_HIGH
      }
      val channel = NotificationChannel(
        channelIdFor(sound),
        "Alerts · ${sound.title}",
        importance,
      ).apply {
        description = "Cheers notifications using ${sound.title} sound."
        when (sound) {
          PushSound.SILENT -> setSound(null, null)
          PushSound.SYSTEM -> Unit // Use system default notification sound.
          else -> {
            val uri = soundUri(sound)
            if (uri != null) setSound(uri, audioAttrs)
          }
        }
      }
      channels.add(channel)
    }

    manager.createNotificationChannels(channels)
  }

  fun hasNotificationPermission(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
    return ContextCompat.checkSelfPermission(
      context,
      Manifest.permission.POST_NOTIFICATIONS,
    ) == PackageManager.PERMISSION_GRANTED
  }

  override fun postAlerts(alerts: List<EvaluatedAlert>) {
    if (alerts.isEmpty() || !hasNotificationPermission()) return
    ensureChannels()
    val compat = NotificationManagerCompat.from(context)
    for (alert in alerts) {
      val intent = Intent(context, MainActivity::class.java).apply {
        flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        putExtra(EXTRA_ITEM_ID, alert.itemID)
      }
      val requestCode = alert.itemID.hashCode()
      val pendingIntent = PendingIntent.getActivity(
        context,
        requestCode,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
      )

      val builder = NotificationCompat.Builder(context, channelIdFor(alert.sound))
        .setSmallIcon(
          if (alert.attention) R.drawable.ic_status_attention else R.drawable.ic_status_unread
        )
        .setColor(CheersDesign.Color.accent.toInt())
        .setContentTitle(alert.title)
        .setContentText(alert.body.ifEmpty { alert.subtitle })
        .setAutoCancel(true)
        .setContentIntent(pendingIntent)
        .setCategory(NotificationCompat.CATEGORY_MESSAGE)
        .setPriority(
          if (alert.sound == PushSound.SILENT) NotificationCompat.PRIORITY_DEFAULT
          else NotificationCompat.PRIORITY_HIGH
        )

      if (alert.subtitle.isNotEmpty()) {
        builder.setSubText(alert.subtitle)
      }
      if (alert.body.length > 60 || alert.body.contains('\n')) {
        builder.setStyle(NotificationCompat.BigTextStyle().bigText(alert.body))
      }

      try {
        compat.notify(TAG_ALERT, alert.itemID.hashCode(), builder.build())
      } catch (_: SecurityException) {
        // Permission revoked between check and post.
      }
    }
  }

  override fun clearAlerts() {
    for (active in manager.activeNotifications) {
      if (active.tag == TAG_ALERT) {
        manager.cancel(active.tag, active.id)
      }
    }
  }

  override fun syncScheduling(pairing: Pairing?, settings: PushSettings) {
    val enabled = pairing != null && settings.mode != PushMode.OFF && hasNotificationPermission()
    if (!enabled) {
      BackgroundSyncService.stop(context)
      SyncWorker.cancel(context)
      return
    }
    ensureChannels()
    SyncWorker.schedule(context)
    if (settings.liveBackgroundSync) {
      BackgroundSyncService.start(context)
    } else {
      BackgroundSyncService.stop(context)
    }
  }

  fun previewSound(sound: PushSound) {
    stopPreview()
    val resId = rawResId(sound) ?: return
    val player = MediaPlayer.create(context, resId) ?: return
    previewPlayer = player
    player.setOnCompletionListener {
      it.release()
      if (previewPlayer === it) previewPlayer = null
    }
    player.start()
  }

  fun stopPreview() {
    previewPlayer?.run {
      runCatching { stop() }
      runCatching { release() }
    }
    previewPlayer = null
  }

  private fun soundUri(sound: PushSound): Uri? {
    val resId = rawResId(sound) ?: return null
    return Uri.parse("android.resource://${context.packageName}/$resId")
  }

  private fun rawResId(sound: PushSound): Int? = when (sound) {
    PushSound.BLOOM -> R.raw.alert_bloom
    PushSound.CLINK -> R.raw.alert_clink
    PushSound.DRIFT -> R.raw.alert_drift
    PushSound.FAILURE -> R.raw.alert_failure
    PushSound.KNOCK -> R.raw.alert_knock
    PushSound.PEBBLE -> R.raw.alert_pebble
    PushSound.POP -> R.raw.alert_pop
    PushSound.SUCCESS -> R.raw.alert_success
    PushSound.SILENT, PushSound.SYSTEM -> null
  }

  companion object {
    const val EXTRA_ITEM_ID = "com.xorvo.cheers.EXTRA_ITEM_ID"
    const val CHANNEL_SYNC_SERVICE = "cheers_sync_service"
    const val TAG_ALERT = "cheers_alert"

    fun channelIdFor(sound: PushSound): String = "cheers_alert_${sound.wireName.lowercase()}"
  }
}
