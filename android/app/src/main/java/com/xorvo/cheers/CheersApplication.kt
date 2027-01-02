package com.xorvo.cheers

import android.app.Application
import com.xorvo.cheers.alerts.AlertNotifier
import com.xorvo.cheers.data.AndroidKeystoreCredentialStore
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.QueueFile
import com.xorvo.cheers.feedback.GestureFeedback

class CheersApplication : Application() {
  lateinit var alertNotifier: AlertNotifier
    private set
  lateinit var inboxStore: InboxStore
    private set
  lateinit var gestureFeedback: GestureFeedback
    private set

  override fun onCreate() {
    super.onCreate()
    alertNotifier = AlertNotifier(this)
    alertNotifier.ensureChannels()
    inboxStore = InboxStore(
      file = QueueFile.default(this),
      credentials = AndroidKeystoreCredentialStore(this),
      alertSink = alertNotifier,
    )
    gestureFeedback = GestureFeedback(this)
    inboxStore.restore()
  }

  override fun onTerminate() {
    gestureFeedback.release()
    super.onTerminate()
  }
}
