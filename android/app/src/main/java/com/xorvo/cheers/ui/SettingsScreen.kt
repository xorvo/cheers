package com.xorvo.cheers.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.VolumeUp
import androidx.compose.material.icons.outlined.NotificationsActive
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material.icons.outlined.QrCode2
import androidx.compose.material.icons.rounded.ChevronRight
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.BuildConfig
import com.xorvo.cheers.R
import com.xorvo.cheers.alerts.AlertNotifier
import com.xorvo.cheers.data.InboxState
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.design.Metro
import com.xorvo.cheers.feedback.GestureFeedback
import java.text.DateFormat
import java.util.Date
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

@Composable
fun SettingsScreen(
  store: InboxStore,
  state: InboxState,
  feedback: GestureFeedback,
  notifier: AlertNotifier,
  onOpenNotifications: () -> Unit,
  onOpenPairNewDevice: () -> Unit,
  onClose: () -> Unit,
) {
  val scope = rememberCoroutineScope()
  val gesturePrefs by feedback.preferences.collectAsState()
  var previewExpanded by remember { mutableStateOf(false) }
  var confirmDisconnect by remember { mutableStateOf(false) }

  Column(
    modifier = Modifier
      .fillMaxSize()
      .background(Metro.canvas)
      .windowInsetsPadding(WindowInsets.statusBars)
      .windowInsetsPadding(WindowInsets.navigationBars),
  ) {
    // Top bar
    Row(
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.SpaceBetween,
      modifier = Modifier
        .fillMaxWidth()
        .padding(horizontal = 16.dp, vertical = 10.dp),
    ) {
      Spacer(modifier = Modifier.size(48.dp))
      Text("Settings", color = Metro.text, fontSize = 18.sp, fontWeight = FontWeight.SemiBold)
      TextButton(onClick = onClose) {
        Text("Done", color = Metro.accent, fontSize = 16.sp, fontWeight = FontWeight.SemiBold)
      }
    }

    Column(
      verticalArrangement = Arrangement.spacedBy(22.dp),
      modifier = Modifier
        .fillMaxSize()
        .verticalScroll(rememberScrollState())
        .padding(horizontal = Metro.Size.inset)
        .padding(top = 8.dp, bottom = 36.dp),
    ) {
      // Notifications section
      SettingsCard {
        MetroPressable(
          onClick = onOpenNotifications,
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
              .fillMaxWidth()
              .defaultMinSize(minHeight = 52.dp)
              .padding(horizontal = 16.dp, vertical = 12.dp),
          ) {
            Icon(
              imageVector = Icons.Outlined.NotificationsActive,
              contentDescription = null,
              tint = Metro.accent,
              modifier = Modifier.size(22.dp),
            )
            Text("Notifications", color = Metro.text, fontSize = 16.sp, modifier = Modifier.weight(1f))
            Text(
              text = state.notifications.mode.title,
              color = Metro.secondary,
              fontSize = 15.sp,
            )
            Icon(
              imageVector = Icons.Rounded.ChevronRight,
              contentDescription = null,
              tint = Metro.secondary,
            )
          }
        }
      }

      // Interactions (GestureFeedback) section
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsSectionHeader("INTERACTIONS")
        SettingsCard {
          SettingsSwitchRow(
            title = "Haptics",
            checked = gesturePrefs.hapticsEnabled,
            onCheckedChange = { feedback.setHapticsEnabled(it) },
          )
          HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
          SettingsSwitchRow(
            title = "Gesture sounds",
            checked = gesturePrefs.soundsEnabled,
            onCheckedChange = { feedback.setSoundsEnabled(it) },
          )
          if (gesturePrefs.soundsEnabled) {
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            Column(
              verticalArrangement = Arrangement.spacedBy(4.dp),
              modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            ) {
              Row(
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxWidth(),
              ) {
                Text("Gesture volume", color = Metro.text, fontSize = 16.sp)
                Text("${(gesturePrefs.volume * 100).roundToInt()}%", color = Metro.secondary, fontSize = 15.sp)
              }
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.fillMaxWidth(),
              ) {
                Icon(
                  imageVector = Icons.AutoMirrored.Outlined.VolumeUp,
                  contentDescription = null,
                  tint = Metro.secondary,
                  modifier = Modifier.size(20.dp),
                )
                Slider(
                  value = gesturePrefs.volume,
                  onValueChange = { raw ->
                    val snapped = ((raw * 20f).roundToInt() / 20f).coerceIn(0.05f, 1f)
                    feedback.setVolume(snapped)
                  },
                  onValueChangeFinished = { feedback.playSound(GestureFeedback.Event.DISMISS) },
                  valueRange = 0.05f..1f,
                  steps = 18,
                  colors = SliderDefaults.colors(
                    thumbColor = Metro.accent,
                    activeTrackColor = Metro.accent,
                    inactiveTrackColor = Metro.track,
                  ),
                  modifier = Modifier.weight(1f),
                )
                MetroPressable(
                  onClick = { feedback.playSound(GestureFeedback.Event.DISMISS) },
                  compact = true,
                  modifier = Modifier
                    .size(Metro.Size.hitTarget)
                    .semantics { contentDescription = "Preview gesture sound" },
                ) {
                  Icon(
                    imageVector = Icons.Outlined.PlayCircle,
                    contentDescription = null,
                    tint = Metro.accent,
                    modifier = Modifier
                      .align(Alignment.Center)
                      .size(26.dp),
                  )
                }
              }
            }
          }
          if (gesturePrefs.hapticsEnabled || gesturePrefs.soundsEnabled) {
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            MetroPressable(
              onClick = { previewExpanded = !previewExpanded },
              modifier = Modifier.fillMaxWidth(),
            ) {
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier
                  .fillMaxWidth()
                  .defaultMinSize(minHeight = 50.dp)
                  .padding(horizontal = 16.dp, vertical = 12.dp),
              ) {
                Text("Preview gestures", color = Metro.text, fontSize = 16.sp)
                Icon(
                  imageVector = if (previewExpanded) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
                  contentDescription = null,
                  tint = Metro.secondary,
                )
              }
            }
            AnimatedVisibility(visible = previewExpanded) {
              Column(modifier = Modifier.fillMaxWidth()) {
                for (event in GestureFeedback.Event.entries) {
                  HorizontalDivider(
                    color = Metro.hairline,
                    modifier = Modifier.padding(horizontal = 16.dp),
                  )
                  MetroPressable(
                    onClick = { feedback.play(event) },
                    modifier = Modifier.fillMaxWidth(),
                  ) {
                    Row(
                      verticalAlignment = Alignment.CenterVertically,
                      horizontalArrangement = Arrangement.SpaceBetween,
                      modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minHeight = 46.dp)
                        .padding(horizontal = 16.dp, vertical = 10.dp),
                    ) {
                      Text(event.title, color = Metro.text, fontSize = 15.sp)
                      Text(event.displaySoundName, color = Metro.secondary, fontSize = 14.sp)
                    }
                  }
                }
              }
            }
          }
        }
        Text(
          text = "Gesture sounds follow your phone’s ringer mode and volume. Notification sounds are set separately.",
          color = Metro.secondary,
          fontSize = 12.sp,
          lineHeight = 16.sp,
          modifier = Modifier.padding(horizontal = 4.dp),
        )
      }

      // Connection section
      val pairing = state.pairing
      if (pairing != null) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          SettingsSectionHeader("CONNECTION")
          SettingsCard {
            SettingsValueRow(
              label = "Device",
              value = pairing.device.name,
              leadingIcon = {
                SoftIcon(resId = R.drawable.ic_soft_paired, size = 18.dp, tint = Metro.accent)
              },
            )
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            SettingsValueRow(label = "Server", value = pairing.connection.endpoint)
            val lastSync = state.lastSyncMillis
            if (lastSync != null) {
              HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
              SettingsValueRow(
                label = "Last sync",
                value = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT)
                  .format(Date(lastSync)),
              )
            }
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            SettingsValueRow(label = "Pending changes", value = state.pending.toString())
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            SettingsValueRow(label = "Version", value = BuildConfig.VERSION_NAME)
            if (state.error != null) {
              HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
              Text(
                text = state.error,
                color = Metro.danger,
                fontSize = 13.sp,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
              )
            }
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            MetroPressable(
              onClick = { scope.launch { store.refresh(notifyNewItems = false) } },
              enabled = !state.syncing,
              modifier = Modifier.fillMaxWidth(),
            ) {
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier
                  .fillMaxWidth()
                  .defaultMinSize(minHeight = 50.dp)
                  .padding(horizontal = 16.dp, vertical = 12.dp),
              ) {
                SoftIcon(resId = R.drawable.ic_soft_sync, size = 18.dp, tint = Metro.accent)
                Text(
                  text = if (state.syncing) "Syncing…" else "Sync now",
                  color = Metro.accent,
                  fontSize = 16.sp,
                  fontWeight = FontWeight.Medium,
                )
              }
            }
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            MetroPressable(
              onClick = onOpenPairNewDevice,
              modifier = Modifier.fillMaxWidth(),
            ) {
              Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier
                  .fillMaxWidth()
                  .defaultMinSize(minHeight = 50.dp)
                  .padding(horizontal = 16.dp, vertical = 12.dp),
              ) {
                Icon(
                  imageVector = Icons.Outlined.QrCode2,
                  contentDescription = null,
                  tint = Metro.accent,
                  modifier = Modifier.size(20.dp),
                )
                Text(
                  text = "Pair a new device",
                  color = Metro.text,
                  fontSize = 16.sp,
                  modifier = Modifier.weight(1f),
                )
                Icon(
                  imageVector = Icons.Rounded.ChevronRight,
                  contentDescription = null,
                  tint = Metro.secondary,
                )
              }
            }
          }
        }
      }

      // Disconnect section
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsCard {
          MetroPressable(
            onClick = { confirmDisconnect = true },
            enabled = !state.syncing,
            modifier = Modifier.fillMaxWidth(),
          ) {
            Row(
              verticalAlignment = Alignment.CenterVertically,
              modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 52.dp)
                .padding(horizontal = 16.dp, vertical = 12.dp),
            ) {
              Text(
                text = "Disconnect",
                color = Metro.danger,
                fontSize = 16.sp,
                fontWeight = FontWeight.Medium,
              )
            }
          }
        }
        Text(
          text = "Disconnecting removes this phone’s cache and token. Server history stays intact. Revoke the token on your server if you no longer need it.",
          color = Metro.secondary,
          fontSize = 12.sp,
          lineHeight = 16.sp,
          modifier = Modifier.padding(horizontal = 4.dp),
        )
      }
    }
  }

  if (confirmDisconnect) {
    AlertDialog(
      onDismissRequest = { confirmDisconnect = false },
      containerColor = Metro.panel,
      title = {
        Text(
          text = "Remove this inbox and discard ${state.pending} pending edits on this phone?",
          color = Metro.text,
        )
      },
      confirmButton = {
        TextButton(
          onClick = {
            confirmDisconnect = false
            notifier.stopPreview()
            store.disconnect()
            onClose()
          },
        ) {
          Text("Disconnect", color = Metro.danger, fontWeight = FontWeight.SemiBold)
        }
      },
      dismissButton = {
        TextButton(onClick = { confirmDisconnect = false }) {
          Text("Cancel", color = Metro.secondary)
        }
      },
    )
  }
}

@Composable
internal fun SettingsSectionHeader(title: String) {
  Text(
    text = title,
    color = Metro.secondary,
    fontSize = 12.sp,
    fontWeight = FontWeight.SemiBold,
    letterSpacing = 1.8.sp,
    modifier = Modifier.padding(horizontal = 4.dp),
  )
}

@Composable
internal fun SettingsCard(content: @Composable () -> Unit) {
  Column(
    modifier = Modifier
      .fillMaxWidth()
      .clip(RoundedCornerShape(12.dp))
      .background(Metro.panel),
  ) {
    content()
  }
}

@Composable
internal fun SettingsSwitchRow(
  title: String,
  checked: Boolean,
  onCheckedChange: (Boolean) -> Unit,
  enabled: Boolean = true,
) {
  Row(
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.SpaceBetween,
    modifier = Modifier
      .fillMaxWidth()
      .defaultMinSize(minHeight = 52.dp)
      .padding(horizontal = 16.dp, vertical = 6.dp),
  ) {
    Text(title, color = Metro.text, fontSize = 16.sp, modifier = Modifier.weight(1f))
    Switch(
      checked = checked,
      onCheckedChange = onCheckedChange,
      enabled = enabled,
      colors = SwitchDefaults.colors(
        checkedThumbColor = Metro.onAccent,
        checkedTrackColor = Metro.accent,
        uncheckedThumbColor = Metro.secondary,
        uncheckedTrackColor = Metro.track,
      ),
    )
  }
}

@Composable
private fun SettingsValueRow(
  label: String,
  value: String,
  leadingIcon: (@Composable () -> Unit)? = null,
) {
  Row(
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(10.dp),
    modifier = Modifier
      .fillMaxWidth()
      .defaultMinSize(minHeight = 48.dp)
      .padding(horizontal = 16.dp, vertical = 10.dp),
  ) {
    if (leadingIcon != null) leadingIcon()
    Text(label, color = Metro.text, fontSize = 15.sp)
    Spacer(modifier = Modifier.weight(1f))
    Text(value, color = Metro.secondary, fontSize = 14.sp)
  }
}
