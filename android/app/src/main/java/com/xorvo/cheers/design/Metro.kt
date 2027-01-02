package com.xorvo.cheers.design

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

object Metro {
  val canvas = Color(CheersDesign.Color.canvas)
  val panel = Color(CheersDesign.Color.panel)
  val pressed = Color(CheersDesign.Color.pressed)
  val text = Color(CheersDesign.Color.text)
  val read = Color(CheersDesign.Color.read)
  val secondary = Color(CheersDesign.Color.secondary)
  val accent = Color(CheersDesign.Color.accent)
  val onAccent = Color(CheersDesign.Color.onAccent)
  val dismiss = Color(CheersDesign.Color.dismiss)
  val track = Color(CheersDesign.Color.track)
  val mute = Color(CheersDesign.Color.mute)

  // Semantic accents matching iOS dark-mode system orange/red and Xorvo ember.
  val attention = Color(0xFFFFB26C)
  val danger = Color(0xFFFF453A)
  val hairline = Color(0xFF242622)

  object Size {
    val inset = CheersDesign.Size.inset.dp
    val rowPadding = CheersDesign.Size.rowPadding.dp
    val heading = CheersDesign.Size.heading.sp
    val headingLine = CheersDesign.Size.headingLine.dp
    val count = CheersDesign.Size.count.sp
    val choice = CheersDesign.Size.choice.sp
    val title = CheersDesign.Size.title.sp
    val source = CheersDesign.Size.source.sp
    val device = CheersDesign.Size.device.sp
    val caption = CheersDesign.Size.caption.sp
    val hitTarget = CheersDesign.Size.hitTarget.dp
    val swipeAction = CheersDesign.Size.swipeAction.dp
    val marker = CheersDesign.Size.marker.dp
    val pressEdge = CheersDesign.Size.pressEdge.dp
    val progress = CheersDesign.Size.progress.dp
  }

  object Motion {
    val selectionMs: Int = (CheersDesign.Motion.selection * 1000).toInt()
    val pressMs: Long = (CheersDesign.Motion.press * 1000).toLong()
    val releaseMs: Int = (CheersDesign.Motion.release * 1000).toInt()
    val rowsMs: Int = (CheersDesign.Motion.rows * 1000).toInt()
    val detailMs: Int = (CheersDesign.Motion.detail * 1000).toInt()
    val undoMs: Long = (CheersDesign.Motion.undo * 1000).toLong()
  }
}

private val CheersDarkColorScheme = darkColorScheme(
  primary = Metro.accent,
  onPrimary = Metro.onAccent,
  secondary = Metro.accent,
  onSecondary = Metro.onAccent,
  background = Metro.canvas,
  onBackground = Metro.text,
  surface = Metro.canvas,
  onSurface = Metro.text,
  surfaceVariant = Metro.panel,
  onSurfaceVariant = Metro.secondary,
  outline = Metro.hairline,
  error = Metro.danger,
  onError = Metro.text,
)

@Composable
fun MetroTheme(content: @Composable () -> Unit) {
  MaterialTheme(
    colorScheme = CheersDarkColorScheme,
    content = content,
  )
}
