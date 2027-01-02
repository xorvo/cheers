package com.xorvo.cheers.ui

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.ContentPaste
import androidx.compose.material.icons.outlined.QrCodeScanner
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.R
import com.xorvo.cheers.data.CheersJson
import com.xorvo.cheers.data.InboxState
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.SharedConnection
import com.xorvo.cheers.design.Metro
import kotlinx.coroutines.launch

@Composable
fun PairScreen(
  store: InboxStore,
  state: InboxState,
) {
  val context = LocalContext.current
  val scope = rememberCoroutineScope()
  var server by remember { mutableStateOf("") }
  var token by remember { mutableStateOf("") }
  var pin by remember { mutableStateOf("") }
  var scanning by remember { mutableStateOf(false) }
  var manualExpanded by remember { mutableStateOf(false) }
  var confirmReset by remember { mutableStateOf(false) }

  if (scanning) {
    PairScannerScreen(
      store = store,
      onClose = { scanning = false },
    )
    return
  }

  fun pasteJsonFromClipboard() {
    val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
    val clipText = clipboard.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
    val parsed = runCatching {
      CheersJson.decodeFromString(SharedConnection.serializer(), clipText)
    }.getOrNull()
    if (parsed != null) {
      server = parsed.endpoint
      token = parsed.token
      pin = parsed.pin
      store.setError(null)
    } else {
      store.setError("Paste the full pairing JSON with endpoint, token and pin.")
    }
  }

  Column(
    horizontalAlignment = Alignment.CenterHorizontally,
    modifier = Modifier
      .fillMaxSize()
      .background(Metro.canvas)
      .windowInsetsPadding(WindowInsets.statusBars)
      .windowInsetsPadding(WindowInsets.navigationBars)
      .verticalScroll(rememberScrollState())
      .padding(horizontal = Metro.Size.inset, vertical = 32.dp),
  ) {
    Spacer(modifier = Modifier.height(24.dp))

    Image(
      painter = painterResource(id = R.drawable.ic_welcome_mark),
      contentDescription = null,
      modifier = Modifier
        .size(90.dp)
        .clip(RoundedCornerShape(21.dp)),
    )

    Spacer(modifier = Modifier.height(14.dp))

    Text(
      text = "Cheers",
      color = Metro.text,
      fontSize = Metro.Size.heading,
      fontWeight = FontWeight.Light,
      letterSpacing = (-2).sp,
    )

    Spacer(modifier = Modifier.height(8.dp))

    Text(
      text = "Connect to your server to see notifications from all your devices.",
      color = Metro.secondary,
      fontSize = 16.sp,
      textAlign = TextAlign.Center,
      lineHeight = 22.sp,
    )

    Spacer(modifier = Modifier.height(32.dp))

    if (state.restoreFailed) {
      Button(
        onClick = { store.restore() },
        colors = ButtonDefaults.buttonColors(containerColor = Metro.accent, contentColor = Metro.onAccent),
        shape = RoundedCornerShape(12.dp),
        modifier = Modifier
          .fillMaxWidth()
          .defaultMinSize(minHeight = 52.dp),
      ) {
        Text("Retry", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
      }
      Spacer(modifier = Modifier.height(12.dp))
      OutlinedButton(
        onClick = { confirmReset = true },
        border = BorderStroke(1.dp, Metro.danger),
        colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.danger),
        shape = RoundedCornerShape(12.dp),
        modifier = Modifier
          .fillMaxWidth()
          .defaultMinSize(minHeight = 52.dp),
      ) {
        Text("Forget this inbox", fontWeight = FontWeight.Medium, fontSize = 16.sp)
      }
    } else {
      Button(
        onClick = {
          store.setError(null)
          scanning = true
        },
        enabled = !state.syncing,
        colors = ButtonDefaults.buttonColors(containerColor = Metro.accent, contentColor = Metro.onAccent),
        shape = RoundedCornerShape(12.dp),
        modifier = Modifier
          .fillMaxWidth()
          .defaultMinSize(minHeight = 54.dp),
      ) {
        Icon(
          imageVector = Icons.Outlined.QrCodeScanner,
          contentDescription = null,
          modifier = Modifier.size(20.dp),
        )
        Spacer(modifier = Modifier.size(10.dp))
        Text("Scan QR Code", fontWeight = FontWeight.SemiBold, fontSize = 17.sp)
      }

      Spacer(modifier = Modifier.height(10.dp))

      Text(
        text = "Scan the code displayed by your Cheers server. Each code expires after five minutes.",
        color = Metro.secondary,
        fontSize = 13.sp,
        textAlign = TextAlign.Center,
        lineHeight = 18.sp,
        modifier = Modifier.padding(horizontal = 8.dp),
      )

      Spacer(modifier = Modifier.height(28.dp))

      // Collapsible manual entry card
      Column(
        modifier = Modifier
          .fillMaxWidth()
          .clip(RoundedCornerShape(12.dp))
          .background(Metro.panel),
      ) {
        MetroPressable(
          onClick = { manualExpanded = !manualExpanded },
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier
              .fillMaxWidth()
              .padding(horizontal = 16.dp, vertical = 14.dp),
          ) {
            Text(
              text = "Enter Details Manually",
              color = Metro.text,
              fontSize = 16.sp,
              fontWeight = FontWeight.Medium,
            )
            Icon(
              imageVector = if (manualExpanded) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
              contentDescription = null,
              tint = Metro.secondary,
            )
          }
        }

        AnimatedVisibility(visible = manualExpanded) {
          Column(
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
              .fillMaxWidth()
              .padding(horizontal = 16.dp)
              .padding(bottom = 16.dp),
          ) {
            OutlinedButton(
              onClick = ::pasteJsonFromClipboard,
              enabled = !state.syncing,
              border = BorderStroke(1.dp, Metro.accent),
              colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.accent),
              shape = RoundedCornerShape(999.dp),
            ) {
              Icon(
                imageVector = Icons.Outlined.ContentPaste,
                contentDescription = null,
                modifier = Modifier.size(18.dp),
              )
              Spacer(modifier = Modifier.size(8.dp))
              Text("Paste pairing JSON")
            }

            val fieldColors = OutlinedTextFieldDefaults.colors(
              focusedBorderColor = Metro.accent,
              unfocusedBorderColor = Metro.track,
              focusedTextColor = Metro.text,
              unfocusedTextColor = Metro.text,
              cursorColor = Metro.accent,
            )

            OutlinedTextField(
              value = server,
              onValueChange = { server = it },
              label = { Text("Server address", color = Metro.secondary) },
              placeholder = { Text("https://server:8743", color = Metro.secondary) },
              singleLine = true,
              enabled = !state.syncing,
              keyboardOptions = KeyboardOptions(
                keyboardType = KeyboardType.Uri,
                autoCorrectEnabled = false,
              ),
              colors = fieldColors,
              modifier = Modifier.fillMaxWidth(),
            )

            OutlinedTextField(
              value = token,
              onValueChange = { token = it },
              label = { Text("Device token", color = Metro.secondary) },
              singleLine = true,
              enabled = !state.syncing,
              visualTransformation = PasswordVisualTransformation(),
              keyboardOptions = KeyboardOptions(
                keyboardType = KeyboardType.Password,
                autoCorrectEnabled = false,
              ),
              colors = fieldColors,
              modifier = Modifier.fillMaxWidth(),
            )

            OutlinedTextField(
              value = pin,
              onValueChange = { pin = it },
              label = { Text("Certificate SHA-256 (optional)", color = Metro.secondary) },
              singleLine = true,
              enabled = !state.syncing,
              keyboardOptions = KeyboardOptions(autoCorrectEnabled = false),
              colors = fieldColors,
              modifier = Modifier.fillMaxWidth(),
            )

            Button(
              onClick = {
                val connection = SharedConnection(
                  endpoint = server.trim(),
                  token = token.trim(),
                  pin = pin.trim(),
                )
                scope.launch { store.connect(connection) }
              },
              enabled = !state.syncing && server.trim().isNotEmpty() && token.trim().isNotEmpty(),
              colors = ButtonDefaults.buttonColors(
                containerColor = Metro.accent,
                contentColor = Metro.onAccent,
              ),
              shape = RoundedCornerShape(10.dp),
              modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 48.dp),
            ) {
              if (state.syncing) {
                CircularProgressIndicator(
                  color = Metro.onAccent,
                  strokeWidth = 2.dp,
                  modifier = Modifier.size(20.dp),
                )
              } else {
                Text("Connect to server", fontWeight = FontWeight.SemiBold)
              }
            }

            Text(
              text = "Paste pairing JSON or enter the details. Verify the address and fingerprint before connecting.",
              color = Metro.secondary,
              fontSize = 12.sp,
              lineHeight = 16.sp,
            )
          }
        }
      }
    }

    if (state.error != null) {
      Spacer(modifier = Modifier.height(16.dp))
      Text(
        text = state.error,
        color = Metro.danger,
        fontSize = 14.sp,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth(),
      )
    }
  }

  if (confirmReset) {
    AlertDialog(
      onDismissRequest = { confirmReset = false },
      containerColor = Metro.panel,
      title = { Text("Erase saved credentials, cached messages and pending edits?", color = Metro.text) },
      confirmButton = {
        TextButton(
          onClick = {
            confirmReset = false
            store.disconnect()
          },
        ) {
          Text("Forget inbox", color = Metro.danger, fontWeight = FontWeight.SemiBold)
        }
      },
      dismissButton = {
        TextButton(onClick = { confirmReset = false }) {
          Text("Cancel", color = Metro.secondary)
        }
      },
    )
  }
}
