package com.xorvo.cheers.ui

import android.Manifest
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.alerts.AlertNotifier
import com.xorvo.cheers.data.InboxState
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.PushMode
import com.xorvo.cheers.data.PushSound
import com.xorvo.cheers.design.Metro

@Composable
fun NotificationSettingsScreen(
  store: InboxStore,
  state: InboxState,
  notifier: AlertNotifier,
  onBack: () -> Unit,
) {
  val context = LocalContext.current
  val settings = state.notifications
  var hasPermission by remember { mutableStateOf(notifier.hasNotificationPermission()) }
  var pendingModeAfterPermission by remember { mutableStateOf<PushMode?>(null) }
  var addingSource by remember { mutableStateOf(false) }
  var newSource by remember { mutableStateOf("") }

  DisposableEffect(Unit) {
    onDispose { notifier.stopPreview() }
  }

  val permissionLauncher = rememberLauncherForActivityResult(
    ActivityResultContracts.RequestPermission(),
  ) { granted ->
    hasPermission = granted
    val target = pendingModeAfterPermission
    pendingModeAfterPermission = null
    if (granted && target != null) {
      store.updateNotifications(settings.copy(mode = target))
    }
  }

  val sources = remember(state.items, settings.sourceSounds) {
    (state.items.map { it.source } + settings.sourceSounds.keys)
      .filter { it.isNotEmpty() }
      .toSet()
      .sortedWith(String.CASE_INSENSITIVE_ORDER)
  }

  val devices = remember(state.items, settings.mutedDevices, state.pairing?.device?.id) {
    val map = linkedMapOf<String, String>()
    for (row in state.items) {
      val id = row.deviceID ?: continue
      if (id !in map) map[id] = row.deviceName ?: id
    }
    for (id in settings.mutedDevices) {
      if (id !in map) map[id] = "Device ${id.take(8)}"
    }
    state.pairing?.device?.id?.let { map.remove(it) }
    map
  }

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
      modifier = Modifier
        .fillMaxWidth()
        .padding(horizontal = 12.dp, vertical = 6.dp),
    ) {
      MetroPressable(
        onClick = onBack,
        compact = true,
        modifier = Modifier
          .size(Metro.Size.hitTarget)
          .semantics { contentDescription = "Back" },
      ) {
        Icon(
          imageVector = Icons.AutoMirrored.Rounded.ArrowBack,
          contentDescription = null,
          tint = Metro.accent,
          modifier = Modifier.align(Alignment.Center),
        )
      }
      Text(
        text = "Notifications",
        color = Metro.text,
        fontSize = 18.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(start = 8.dp),
      )
    }

    Column(
      verticalArrangement = Arrangement.spacedBy(22.dp),
      modifier = Modifier
        .fillMaxSize()
        .verticalScroll(rememberScrollState())
        .padding(horizontal = Metro.Size.inset)
        .padding(top = 8.dp, bottom = 36.dp),
    ) {
      // Mode selector
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsSectionHeader("ON THIS PHONE")
        SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
          PushMode.entries.forEachIndexed { index, mode ->
            SegmentedButton(
              selected = settings.mode == mode,
              onClick = {
                if (mode != PushMode.OFF && !notifier.hasNotificationPermission() &&
                  Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU
                ) {
                  pendingModeAfterPermission = mode
                  permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                } else {
                  hasPermission = notifier.hasNotificationPermission()
                  store.updateNotifications(settings.copy(mode = mode))
                }
              },
              shape = SegmentedButtonDefaults.itemShape(index = index, count = PushMode.entries.size),
              colors = SegmentedButtonDefaults.colors(
                activeContainerColor = Metro.accent,
                activeContentColor = Metro.onAccent,
                inactiveContainerColor = Metro.panel,
                inactiveContentColor = Metro.text,
                activeBorderColor = Metro.accent,
                inactiveBorderColor = Metro.track,
              ),
            ) {
              Text(mode.title, maxLines = 1, fontSize = 13.sp)
            }
          }
        }

        if (settings.mode != PushMode.OFF && !hasPermission) {
          SettingsCard {
            Column(
              verticalArrangement = Arrangement.spacedBy(8.dp),
              modifier = Modifier.padding(16.dp),
            ) {
              Text(
                text = "Allow notifications for Cheers in Android Settings.",
                color = Metro.attention,
                fontSize = 14.sp,
              )
              OutlinedButton(
                onClick = {
                  val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                  }
                  context.startActivity(intent)
                },
                border = BorderStroke(1.dp, Metro.accent),
                colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.accent),
              ) {
                Text("Open Settings")
              }
            }
          }
        }

        Text(
          text = "Alerts are optional and checked directly against your private server over LAN or VPN without cloud push.",
          color = Metro.secondary,
          fontSize = 12.sp,
          lineHeight = 16.sp,
          modifier = Modifier.padding(horizontal = 4.dp),
        )
      }

      if (settings.mode != PushMode.OFF) {
        // Delivery section
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          SettingsSectionHeader("BACKGROUND DELIVERY")
          SettingsCard {
            SettingsSwitchRow(
              title = "Live background sync",
              checked = settings.liveBackgroundSync,
              onCheckedChange = { enabled ->
                store.updateNotifications(settings.copy(liveBackgroundSync = enabled))
              },
            )
          }
          Text(
            text = if (settings.liveBackgroundSync) {
              "Keeps a low-priority silent sync service active to deliver LAN/VPN alerts within seconds."
            } else {
              "Checks periodically in the background (about every 15 minutes) to conserve battery."
            },
            color = Metro.secondary,
            fontSize = 12.sp,
            lineHeight = 16.sp,
            modifier = Modifier.padding(horizontal = 4.dp),
          )
        }

        // Privacy section
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          SettingsSectionHeader("PRIVACY")
          SettingsCard {
            SettingsSwitchRow(
              title = "Private previews",
              checked = settings.privatePreview,
              onCheckedChange = { enabled ->
                store.updateNotifications(settings.copy(privatePreview = enabled))
              },
            )
          }
          Text(
            text = if (settings.privatePreview) {
              "Shows a generic alert with your chosen sound. Tap the alert to read the message inside Cheers."
            } else {
              "Shows the title, source, device, progress, subtitle and message on your Lock Screen."
            },
            color = Metro.secondary,
            fontSize = 12.sp,
            lineHeight = 16.sp,
            modifier = Modifier.padding(horizontal = 4.dp),
          )
        }

        // Sounds section
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
          SettingsSectionHeader("SOUNDS")
          SettingsCard {
            SoundPickerRow(
              title = "Default sound",
              selected = settings.sound,
              allowUseDefault = false,
              effectivePreview = settings.sound,
              onSelect = { chosen ->
                if (chosen != null) {
                  store.updateNotifications(settings.copy(sound = chosen))
                }
              },
              onPreview = { notifier.previewSound(it) },
            )
            for (source in sources) {
              HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
              val override = settings.sourceSounds[source]
              SoundPickerRow(
                title = source,
                selected = override,
                allowUseDefault = true,
                effectivePreview = override ?: settings.sound,
                enabled = settings.sourceSounds.size < 256 || override != null,
                onSelect = { chosen ->
                  val updatedMap = settings.sourceSounds.toMutableMap()
                  if (chosen == null) {
                    updatedMap.remove(source)
                  } else {
                    updatedMap[source] = chosen
                  }
                  store.updateNotifications(settings.copy(sourceSounds = updatedMap))
                },
                onPreview = { notifier.previewSound(it) },
              )
            }
            HorizontalDivider(color = Metro.hairline, modifier = Modifier.padding(horizontal = 16.dp))
            MetroPressable(
              onClick = {
                newSource = ""
                addingSource = true
              },
              enabled = settings.sourceSounds.size < 256,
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
                  imageVector = Icons.Outlined.Add,
                  contentDescription = null,
                  tint = Metro.accent,
                  modifier = Modifier.size(20.dp),
                )
                Text("Add Source", color = Metro.accent, fontSize = 16.sp, fontWeight = FontWeight.Medium)
              }
            }
          }
          Text(
            text = "Sources use the default sound unless you choose another. Silent still shows the alert.",
            color = Metro.secondary,
            fontSize = 12.sp,
            lineHeight = 16.sp,
            modifier = Modifier.padding(horizontal = 4.dp),
          )
        }

        // Allow alerts from (per-device mute)
        if (devices.isNotEmpty()) {
          Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            SettingsSectionHeader("ALLOW ALERTS FROM")
            SettingsCard {
              val sortedIds = devices.keys.sortedBy { devices[it] ?: it }
              sortedIds.forEachIndexed { idx, deviceId ->
                if (idx > 0) {
                  HorizontalDivider(
                    color = Metro.hairline,
                    modifier = Modifier.padding(horizontal = 16.dp),
                  )
                }
                val allowed = !settings.mutedDevices.contains(deviceId)
                SettingsSwitchRow(
                  title = devices[deviceId] ?: deviceId,
                  checked = allowed,
                  enabled = settings.mutedDevices.size < 256 || !allowed,
                  onCheckedChange = { allow ->
                    val nextMuted = settings.mutedDevices.filterNot { it == deviceId }.toMutableList()
                    if (!allow) nextMuted.add(deviceId)
                    store.updateNotifications(settings.copy(mutedDevices = nextMuted))
                  },
                )
              }
            }
            Text(
              text = "Devices appear here after sending a message. Turning off alerts keeps their messages in the inbox.",
              color = Metro.secondary,
              fontSize = 12.sp,
              lineHeight = 16.sp,
              modifier = Modifier.padding(horizontal = 4.dp),
            )
          }
        }
      }
    }
  }

  if (addingSource) {
    val trimmed = newSource.trim()
    val valid = trimmed.isNotEmpty() && trimmed.toByteArray(Charsets.UTF_8).size <= 128
    AlertDialog(
      onDismissRequest = { addingSource = false },
      containerColor = Metro.panel,
      title = { Text("Add Source", color = Metro.text) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
          Text(
            text = "Use the exact source name, including capitalization.",
            color = Metro.secondary,
            fontSize = 14.sp,
          )
          OutlinedTextField(
            value = newSource,
            onValueChange = { newSource = it },
            placeholder = { Text("Source name", color = Metro.secondary) },
            singleLine = true,
            colors = OutlinedTextFieldDefaults.colors(
              focusedBorderColor = Metro.accent,
              unfocusedBorderColor = Metro.track,
              focusedTextColor = Metro.text,
              unfocusedTextColor = Metro.text,
              cursorColor = Metro.accent,
            ),
            modifier = Modifier.fillMaxWidth(),
          )
        }
      },
      confirmButton = {
        TextButton(
          enabled = valid,
          onClick = {
            addingSource = false
            if (trimmed !in settings.sourceSounds) {
              val updated = settings.sourceSounds + (trimmed to settings.sound)
              store.updateNotifications(settings.copy(sourceSounds = updated))
            }
          },
        ) {
          Text("Add", color = if (valid) Metro.accent else Metro.secondary, fontWeight = FontWeight.SemiBold)
        }
      },
      dismissButton = {
        TextButton(onClick = { addingSource = false }) {
          Text("Cancel", color = Metro.secondary)
        }
      },
    )
  }
}

@Composable
private fun SoundPickerRow(
  title: String,
  selected: PushSound?,
  allowUseDefault: Boolean,
  effectivePreview: PushSound,
  onSelect: (PushSound?) -> Unit,
  onPreview: (PushSound) -> Unit,
  enabled: Boolean = true,
) {
  var expanded by remember { mutableStateOf(false) }

  Row(
    verticalAlignment = Alignment.CenterVertically,
    modifier = Modifier
      .fillMaxWidth()
      .defaultMinSize(minHeight = 52.dp)
      .padding(start = 16.dp, end = 6.dp),
  ) {
    Box(modifier = Modifier.weight(1f)) {
      MetroPressable(
        onClick = { expanded = true },
        enabled = enabled,
        modifier = Modifier.fillMaxWidth(),
      ) {
        Row(
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.SpaceBetween,
          modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 12.dp, horizontal = 2.dp),
        ) {
          Text(title, color = Metro.text, fontSize = 15.sp, modifier = Modifier.weight(1f))
          Text(
            text = selected?.title ?: "Use default",
            color = Metro.secondary,
            fontSize = 14.sp,
          )
        }
      }

      DropdownMenu(
        expanded = expanded,
        onDismissRequest = { expanded = false },
        containerColor = Metro.panel,
      ) {
        if (allowUseDefault) {
          DropdownMenuItem(
            text = {
              Text(
                "Use default",
                color = if (selected == null) Metro.accent else Metro.text,
              )
            },
            onClick = {
              expanded = false
              onSelect(null)
            },
          )
        }
        for (sound in PushSound.entries) {
          DropdownMenuItem(
            text = {
              Text(
                sound.title,
                color = if (selected == sound) Metro.accent else Metro.text,
              )
            },
            onClick = {
              expanded = false
              onSelect(sound)
            },
          )
        }
      }
    }

    if (effectivePreview.rawName != null) {
      MetroPressable(
        onClick = { onPreview(effectivePreview) },
        compact = true,
        modifier = Modifier
          .size(Metro.Size.hitTarget)
          .semantics { contentDescription = "Preview ${effectivePreview.title}" },
      ) {
        Icon(
          imageVector = Icons.Outlined.PlayCircle,
          contentDescription = null,
          tint = Metro.accent,
          modifier = Modifier
            .align(Alignment.Center)
            .size(24.dp),
        )
      }
    } else {
      Spacer(modifier = Modifier.size(10.dp))
    }
  }
}
