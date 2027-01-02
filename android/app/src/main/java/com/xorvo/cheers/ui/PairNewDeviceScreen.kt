package com.xorvo.cheers.ui

import android.graphics.Bitmap
import android.graphics.Color as AndroidColor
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
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.PairingCode
import com.xorvo.cheers.design.Metro
import kotlin.math.floor
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal object PairingQrEncoder {
  fun renderBitmap(payload: String, sizePx: Int = 600): ImageBitmap {
    val hints = mapOf(
      EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
      EncodeHintType.MARGIN to 4,
    )
    val matrix = QRCodeWriter().encode(payload, BarcodeFormat.QR_CODE, sizePx, sizePx, hints)
    val width = matrix.width
    val height = matrix.height
    val pixels = IntArray(width * height)
    for (y in 0 until height) {
      val rowOffset = y * width
      for (x in 0 until width) {
        pixels[rowOffset + x] = if (matrix[x, y]) AndroidColor.BLACK else AndroidColor.WHITE
      }
    }
    return Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888).asImageBitmap()
  }
}

@Composable
fun PairNewDeviceScreen(
  store: InboxStore,
  onBack: () -> Unit,
) {
  val scope = rememberCoroutineScope()
  var deviceName by remember { mutableStateOf("") }
  var code by remember { mutableStateOf<PairingCode?>(null) }
  var loading by remember { mutableStateOf(false) }
  var error by remember { mutableStateOf<String?>(null) }

  fun generate() {
    val trimmed = deviceName.trim()
    if (!PairingCode.validDeviceName(trimmed) || loading) return
    loading = true
    error = null
    scope.launch {
      try {
        code = store.createInvite(trimmed)
      } catch (e: Exception) {
        error = e.message ?: "Couldn’t create a pairing code."
      } finally {
        loading = false
      }
    }
  }

  Column(
    modifier = Modifier
      .fillMaxSize()
      .background(Metro.canvas)
      .windowInsetsPadding(WindowInsets.statusBars)
      .windowInsetsPadding(WindowInsets.navigationBars),
  ) {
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
        text = "Pair New Device",
        color = Metro.text,
        fontSize = 18.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier.padding(start = 8.dp),
      )
    }

    Column(
      verticalArrangement = Arrangement.spacedBy(18.dp),
      modifier = Modifier
        .fillMaxSize()
        .verticalScroll(rememberScrollState())
        .padding(horizontal = Metro.Size.inset)
        .padding(top = 8.dp, bottom = 36.dp),
    ) {
      Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SettingsSectionHeader("NEW DEVICE")
        OutlinedTextField(
          value = deviceName,
          onValueChange = { deviceName = it },
          placeholder = { Text("Device name (e.g. iPhone)", color = Metro.secondary) },
          singleLine = true,
          enabled = !loading,
          keyboardOptions = KeyboardOptions(
            autoCorrectEnabled = false,
            imeAction = ImeAction.Done,
          ),
          keyboardActions = KeyboardActions(onDone = { generate() }),
          colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = Metro.accent,
            unfocusedBorderColor = Metro.track,
            focusedTextColor = Metro.text,
            unfocusedTextColor = Metro.text,
            cursorColor = Metro.accent,
          ),
          modifier = Modifier.fillMaxWidth(),
        )

        Button(
          onClick = ::generate,
          enabled = !loading && PairingCode.validDeviceName(deviceName),
          colors = ButtonDefaults.buttonColors(
            containerColor = Metro.accent,
            contentColor = Metro.onAccent,
          ),
          shape = RoundedCornerShape(12.dp),
          modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 52.dp),
        ) {
          if (loading) {
            CircularProgressIndicator(
              color = Metro.onAccent,
              strokeWidth = 2.dp,
              modifier = Modifier.size(20.dp),
            )
          } else {
            Text(
              text = if (code == null) "Show QR Code" else "Generate New Code",
              fontWeight = FontWeight.SemiBold,
              fontSize = 16.sp,
            )
          }
        }

        Text(
          text = "Creates a single-use invitation valid for five minutes. The new device gets its own revocable token.",
          color = Metro.secondary,
          fontSize = 12.sp,
          lineHeight = 16.sp,
          modifier = Modifier.padding(horizontal = 4.dp),
        )
      }

      if (error != null) {
        Text(text = error!!, color = Metro.danger, fontSize = 14.sp)
      }

      val activeCode = code
      if (activeCode != null) {
        val qrBitmap = remember(activeCode.qrPayload) {
          PairingQrEncoder.renderBitmap(activeCode.qrPayload)
        }
        var nowSeconds by remember(activeCode.invite) {
          mutableLongStateOf(System.currentTimeMillis() / 1000L)
        }
        LaunchedEffect(activeCode.invite) {
          while (nowSeconds <= activeCode.expires.toLong() + 1L) {
            delay(1000L)
            nowSeconds = System.currentTimeMillis() / 1000L
          }
        }
        val remaining = floor(activeCode.expires - nowSeconds).toLong()

        SettingsCard {
          Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
              .fillMaxWidth()
              .padding(20.dp),
          ) {
            Image(
              bitmap = qrBitmap,
              contentDescription = "Pairing QR code",
              filterQuality = FilterQuality.None,
              modifier = Modifier
                .size(240.dp)
                .clip(RoundedCornerShape(12.dp)),
            )
            Text(
              text = "Scan in Cheers on ${activeCode.name}",
              color = Metro.text,
              fontSize = 16.sp,
              fontWeight = FontWeight.SemiBold,
              textAlign = TextAlign.Center,
            )
            Text(
              text = activeCode.endpoint,
              color = Metro.secondary,
              fontFamily = FontFamily.Monospace,
              fontSize = 13.sp,
              textAlign = TextAlign.Center,
            )
            if (remaining <= 0L) {
              Text(
                text = "Code expired. Generate a new code to pair.",
                color = Metro.attention,
                fontSize = 13.sp,
                textAlign = TextAlign.Center,
              )
            } else {
              Text(
                text = "Expires in %d:%02d · Single-use code".format(remaining / 60, remaining % 60),
                color = Metro.secondary,
                style = TextStyle(fontSize = 13.sp, fontFeatureSettings = "tnum"),
                textAlign = TextAlign.Center,
              )
            }
          }
        }
      }
    }
  }
}
