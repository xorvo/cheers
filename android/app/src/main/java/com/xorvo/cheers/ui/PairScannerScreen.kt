package com.xorvo.cheers.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.animation.AnimatedVisibility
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
import androidx.compose.material.icons.outlined.CameraAlt
import androidx.compose.material.icons.outlined.Dns
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material.icons.rounded.KeyboardArrowUp
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.PairingInvite
import com.xorvo.cheers.data.SharedConnection
import com.xorvo.cheers.design.Metro
import java.util.concurrent.Executors
import kotlinx.coroutines.launch

@Composable
fun PairScannerScreen(
  store: InboxStore,
  onClose: () -> Unit,
) {
  val context = LocalContext.current
  val scope = rememberCoroutineScope()
  var hasPermission by remember {
    mutableStateOf(
      ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
        PackageManager.PERMISSION_GRANTED
    )
  }
  var permissionRequested by remember { mutableStateOf(false) }
  var cameraError by remember { mutableStateOf(false) }
  var invite by remember { mutableStateOf<PairingInvite?>(null) }
  var redeemed by remember { mutableStateOf<SharedConnection?>(null) }
  var error by remember { mutableStateOf<String?>(null) }
  var connecting by remember { mutableStateOf(false) }

  BackHandler(enabled = !connecting) { onClose() }

  val permissionLauncher = rememberLauncherForActivityResult(
    ActivityResultContracts.RequestPermission(),
  ) { granted ->
    hasPermission = granted
    permissionRequested = true
  }

  LaunchedEffect(Unit) {
    if (!hasPermission) {
      permissionLauncher.launch(Manifest.permission.CAMERA)
    }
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
      horizontalArrangement = Arrangement.SpaceBetween,
      modifier = Modifier
        .fillMaxWidth()
        .padding(horizontal = 12.dp, vertical = 8.dp),
    ) {
      TextButton(onClick = onClose, enabled = !connecting) {
        Text("Cancel", color = Metro.accent, fontSize = 16.sp)
      }
      Text(
        text = if (invite == null) "Scan QR Code" else "Pair Android",
        color = Metro.text,
        fontSize = 17.sp,
        fontWeight = FontWeight.SemiBold,
      )
      Spacer(modifier = Modifier.size(64.dp))
    }

    val currentInvite = invite
    when {
      currentInvite != null -> {
        PairingConfirmation(
          code = currentInvite,
          error = error,
          connecting = connecting,
          onConnect = {
            connecting = true
            scope.launch {
              error = null
              try {
                // Keep the token in memory for a retry if the first inbox fetch fails.
                if (redeemed == null) {
                  redeemed = currentInvite.redeem()
                }
                val connection = redeemed ?: return@launch
                store.connect(connection)
                error = store.state.value.error
                if (store.state.value.pairing != null) {
                  onClose()
                }
              } catch (e: Exception) {
                error = e.message ?: "Couldn’t connect to the server."
              } finally {
                connecting = false
              }
            }
          },
          onRescan = {
            invite = null
            redeemed = null
            error = null
            store.setError(null)
          },
        )
      }

      cameraError || (!hasPermission && permissionRequested) -> {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(Metro.Size.inset),
          ) {
            Icon(
              imageVector = Icons.Outlined.CameraAlt,
              contentDescription = null,
              tint = Metro.secondary,
              modifier = Modifier.size(44.dp),
            )
            Text("Camera unavailable", color = Metro.text, fontSize = 20.sp, fontWeight = FontWeight.Medium)
            Text(
              text = "Allow camera access in Settings or go back and enter the pairing details manually.",
              color = Metro.secondary,
              fontSize = 15.sp,
              textAlign = TextAlign.Center,
            )
            OutlinedButton(
              onClick = {
                val intent = Intent(
                  Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                  Uri.fromParts("package", context.packageName, null),
                )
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

      hasPermission -> {
        Box(modifier = Modifier.fillMaxSize()) {
          CameraQrPreview(
            onScan = { scannedText ->
              try {
                invite = PairingInvite.parse(scannedText)
                error = null
              } catch (e: Exception) {
                error = e.message
              }
            },
            onFailure = { cameraError = true },
            modifier = Modifier.fillMaxSize(),
          )
          Box(
            modifier = Modifier
              .align(Alignment.BottomCenter)
              .fillMaxWidth()
              .background(Metro.panel.copy(alpha = 0.92f))
              .padding(horizontal = Metro.Size.inset, vertical = 18.dp),
          ) {
            Text(
              text = error ?: "Point the camera at the QR code on your Cheers server.",
              color = if (error != null) Metro.attention else Metro.text,
              fontSize = 15.sp,
              textAlign = TextAlign.Center,
              modifier = Modifier.fillMaxWidth(),
            )
          }
        }
      }

      else -> {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
          ) {
            CircularProgressIndicator(color = Metro.accent)
            Text("Starting camera…", color = Metro.secondary)
          }
        }
      }
    }
  }
}

@Composable
private fun PairingConfirmation(
  code: PairingInvite,
  error: String?,
  connecting: Boolean,
  onConnect: () -> Unit,
  onRescan: () -> Unit,
) {
  var showFingerprint by remember { mutableStateOf(false) }

  Column(
    verticalArrangement = Arrangement.spacedBy(16.dp),
    modifier = Modifier
      .fillMaxSize()
      .verticalScroll(rememberScrollState())
      .padding(Metro.Size.inset),
  ) {
    Column(
      verticalArrangement = Arrangement.spacedBy(10.dp),
      modifier = Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(12.dp))
        .background(Metro.panel)
        .padding(16.dp),
    ) {
      Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
      ) {
        Icon(imageVector = Icons.Outlined.Dns, contentDescription = null, tint = Metro.accent)
        Text("Cheers server", color = Metro.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
      }
      Text(
        text = code.endpoint,
        color = Metro.text,
        fontFamily = FontFamily.Monospace,
        fontSize = 15.sp,
      )
      if (code.pin.isNotEmpty()) {
        MetroPressable(
          onClick = { showFingerprint = !showFingerprint },
          modifier = Modifier.fillMaxWidth(),
        ) {
          Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier
              .fillMaxWidth()
              .padding(vertical = 6.dp),
          ) {
            Text("Certificate fingerprint", color = Metro.secondary, fontSize = 14.sp)
            Icon(
              imageVector = if (showFingerprint) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown,
              contentDescription = null,
              tint = Metro.secondary,
            )
          }
        }
        AnimatedVisibility(visible = showFingerprint) {
          Text(
            text = code.pin,
            color = Metro.secondary,
            fontFamily = FontFamily.Monospace,
            fontSize = 12.sp,
          )
        }
      }
    }

    Text(
      text = "Only connect if you generated this code on a server you trust.",
      color = Metro.secondary,
      fontSize = 13.sp,
    )

    if (error != null) {
      Text(text = error, color = Metro.danger, fontSize = 14.sp)
    }

    Button(
      onClick = onConnect,
      enabled = !connecting,
      colors = ButtonDefaults.buttonColors(containerColor = Metro.accent, contentColor = Metro.onAccent),
      shape = RoundedCornerShape(12.dp),
      modifier = Modifier
        .fillMaxWidth()
        .defaultMinSize(minHeight = 52.dp),
    ) {
      if (connecting) {
        CircularProgressIndicator(
          color = Metro.onAccent,
          strokeWidth = 2.dp,
          modifier = Modifier.size(20.dp),
        )
      } else {
        Text(
          text = if (error == null) "Connect" else "Try Again",
          fontWeight = FontWeight.SemiBold,
          fontSize = 16.sp,
        )
      }
    }

    OutlinedButton(
      onClick = onRescan,
      enabled = !connecting,
      border = BorderStroke(1.dp, Metro.track),
      colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.text),
      shape = RoundedCornerShape(12.dp),
      modifier = Modifier
        .fillMaxWidth()
        .defaultMinSize(minHeight = 48.dp),
    ) {
      Text("Scan Another Code")
    }
  }
}

@Composable
private fun CameraQrPreview(
  onScan: (String) -> Unit,
  onFailure: () -> Unit,
  modifier: Modifier = Modifier,
) {
  val context = LocalContext.current
  val lifecycleOwner = LocalLifecycleOwner.current
  val executor = remember { Executors.newSingleThreadExecutor() }
  val reader = remember {
    MultiFormatReader().apply {
      setHints(mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE)))
    }
  }
  val previewView = remember { PreviewView(context) }

  DisposableEffect(lifecycleOwner) {
    val providerFuture = ProcessCameraProvider.getInstance(context)
    val mainExecutor = ContextCompat.getMainExecutor(context)
    providerFuture.addListener(
      {
        try {
          val provider = providerFuture.get()
          val preview = Preview.Builder().build().also {
            it.surfaceProvider = previewView.surfaceProvider
          }
          val analysis = ImageAnalysis.Builder()
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .build()
          analysis.setAnalyzer(executor) { imageProxy ->
            decodeQrFromImage(reader, imageProxy)?.let { payload ->
              mainExecutor.execute { onScan(payload) }
            }
            imageProxy.close()
          }
          provider.unbindAll()
          provider.bindToLifecycle(
            lifecycleOwner,
            CameraSelector.DEFAULT_BACK_CAMERA,
            preview,
            analysis,
          )
        } catch (_: Exception) {
          onFailure()
        }
      },
      mainExecutor,
    )

    onDispose {
      runCatching { providerFuture.get().unbindAll() }
      executor.shutdown()
    }
  }

  AndroidView(factory = { previewView }, modifier = modifier)
}

private fun decodeQrFromImage(reader: MultiFormatReader, image: ImageProxy): String? {
  val plane = image.planes.firstOrNull() ?: return null
  val buffer = plane.buffer
  val rowStride = plane.rowStride
  val width = image.width
  val height = image.height
  val data = ByteArray(buffer.remaining())
  buffer.get(data)
  val source = PlanarYUVLuminanceSource(
    data,
    rowStride,
    height,
    0,
    0,
    width,
    height,
    false,
  )
  return runCatching {
    reader.decodeWithState(BinaryBitmap(HybridBinarizer(source))).text
  }.getOrNull().also {
    reader.reset()
  }
}
