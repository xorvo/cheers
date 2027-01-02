package com.xorvo.cheers.alerts

import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.xorvo.cheers.CheersApplication
import com.xorvo.cheers.MainActivity
import com.xorvo.cheers.R
import com.xorvo.cheers.data.PushMode
import com.xorvo.cheers.design.CheersDesign
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Lightweight foreground sync service for near-instant LAN/VPN notifications
 * without relying on Firebase or external cloud push servers.
 */
class BackgroundSyncService : Service() {
  private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
  private var pollJob: Job? = null

  override fun onBind(intent: Intent?): IBinder? = null

  override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
    val app = application as CheersApplication
    val store = app.inboxStore
    store.restore()
    val state = store.state.value
    val pairing = state.pairing
    val settings = state.notifications
    if (pairing == null || settings.mode == PushMode.OFF || !settings.liveBackgroundSync) {
      stopSelf()
      return START_NOT_STICKY
    }

    app.alertNotifier.ensureChannels()
    val openIntent = PendingIntent.getActivity(
      this,
      0,
      Intent(this, MainActivity::class.java).apply {
        this.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
      },
      PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
    val notification = NotificationCompat.Builder(this, AlertNotifier.CHANNEL_SYNC_SERVICE)
      .setSmallIcon(R.drawable.ic_status_idle)
      .setColor(CheersDesign.Color.accent.toInt())
      .setContentTitle("Cheers")
      .setContentText("Listening for ${if (settings.mode == PushMode.ATTENTION) "attention" else "new"} alerts")
      .setOngoing(true)
      .setSilent(true)
      .setPriority(NotificationCompat.PRIORITY_MIN)
      .setContentIntent(openIntent)
      .build()

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
      startForeground(
        NOTIFICATION_ID,
        notification,
        ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
      )
    } else {
      startForeground(NOTIFICATION_ID, notification)
    }

    if (pollJob == null) {
      pollJob = serviceScope.launch {
        while (isActive) {
          val latest = store.state.value
          if (latest.pairing == null || latest.notifications.mode == PushMode.OFF || !latest.notifications.liveBackgroundSync) {
            stopSelf()
            break
          }
          val isForeground = ProcessLifecycleOwner.get().lifecycle.currentState
            .isAtLeast(Lifecycle.State.STARTED)
          if (!isForeground) {
            store.refresh(notifyNewItems = true)
          }
          val intervalMs = if (store.state.value.error == null) 15_000L else 30_000L
          delay(intervalMs)
        }
      }
    }
    return START_STICKY
  }

  override fun onDestroy() {
    pollJob?.cancel()
    serviceScope.cancel()
    super.onDestroy()
  }

  companion object {
    private const val NOTIFICATION_ID = 4201

    fun start(context: Context) {
      val intent = Intent(context, BackgroundSyncService::class.java)
      runCatching {
        ContextCompat.startForegroundService(context, intent)
      }
    }

    fun stop(context: Context) {
      context.stopService(Intent(context, BackgroundSyncService::class.java))
    }
  }
}

/**
 * Periodic WorkManager fallback (every 15 minutes) that runs even if live background sync
 * is turned off or the system reclaims the foreground service.
 */
class SyncWorker(
  appContext: Context,
  params: WorkerParameters,
) : CoroutineWorker(appContext, params) {
  override suspend fun doWork(): Result {
    val app = applicationContext as? CheersApplication ?: return Result.success()
    val store = app.inboxStore
    store.restore()
    val current = store.state.value
    if (current.pairing == null || current.notifications.mode == PushMode.OFF) {
      return Result.success()
    }
    store.refresh(notifyNewItems = true)
    return Result.success()
  }

  companion object {
    private const val UNIQUE_NAME = "cheers_periodic_sync"

    fun schedule(context: Context) {
      val request = PeriodicWorkRequestBuilder<SyncWorker>(15, TimeUnit.MINUTES)
        .setConstraints(
          Constraints.Builder()
            .setRequiredNetworkType(NetworkType.CONNECTED)
            .build()
        )
        .build()
      WorkManager.getInstance(context).enqueueUniquePeriodicWork(
        UNIQUE_NAME,
        ExistingPeriodicWorkPolicy.UPDATE,
        request,
      )
    }

    fun cancel(context: Context) {
      WorkManager.getInstance(context).cancelUniqueWork(UNIQUE_NAME)
    }
  }
}

class BootReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent?) {
    if (intent?.action != Intent.ACTION_BOOT_COMPLETED) return
    val app = context.applicationContext as? CheersApplication ?: return
    app.inboxStore.restore()
  }
}
