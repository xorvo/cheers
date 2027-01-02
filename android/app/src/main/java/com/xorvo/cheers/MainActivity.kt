package com.xorvo.cheers

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.repeatOnLifecycle
import com.xorvo.cheers.alerts.AlertNotifier
import com.xorvo.cheers.design.Metro
import com.xorvo.cheers.design.MetroTheme
import com.xorvo.cheers.ui.InboxScreen
import com.xorvo.cheers.ui.PairScreen
import kotlinx.coroutines.delay

class MainActivity : ComponentActivity() {
  private val app get() = application as CheersApplication

  override fun onCreate(savedInstanceState: Bundle?) {
    enableEdgeToEdge(
      statusBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
      navigationBarStyle = SystemBarStyle.dark(Color.TRANSPARENT),
    )
    super.onCreate(savedInstanceState)

    handleAlertIntent(intent)

    setContent {
      MetroTheme {
        val state by app.inboxStore.state.collectAsState()

        LaunchedEffect(Unit) {
          lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            app.inboxStore.restore()
            while (true) {
              app.inboxStore.refresh(notifyNewItems = false)
              val delayMs = if (app.inboxStore.state.value.error == null) 10_000L else 25_000L
              delay(delayMs)
            }
          }
        }

        Box(
          modifier = Modifier
            .fillMaxSize()
            .background(Metro.canvas),
        ) {
          if (state.pairing == null) {
            PairScreen(
              store = app.inboxStore,
              state = state,
            )
          } else {
            InboxScreen(
              store = app.inboxStore,
              state = state,
              feedback = app.gestureFeedback,
              notifier = app.alertNotifier,
            )
          }
        }
      }
    }
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    handleAlertIntent(intent)
  }

  private fun handleAlertIntent(intent: Intent?) {
    val itemId = intent?.getStringExtra(AlertNotifier.EXTRA_ITEM_ID) ?: return
    intent.removeExtra(AlertNotifier.EXTRA_ITEM_ID)
    app.inboxStore.openAlert(itemId)
  }
}
