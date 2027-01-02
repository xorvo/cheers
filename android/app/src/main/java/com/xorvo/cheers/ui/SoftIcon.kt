package com.xorvo.cheers.ui

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.xorvo.cheers.design.Metro

@Composable
fun SoftIcon(
  @DrawableRes resId: Int,
  size: Dp = 22.dp,
  tint: Color = LocalContentColor.current,
  contentDescription: String? = null,
  modifier: Modifier = Modifier,
) {
  Icon(
    painter = painterResource(id = resId),
    contentDescription = contentDescription,
    tint = tint,
    modifier = modifier.size(size),
  )
}

/**
 * Matches iOS MetroPressStyle: instant pressed fill (#26311B) with a 3dp leading
 * electric-lime bar (unless compact), fading out over 140ms on release, cleared
 * immediately while dragging.
 */
@Composable
fun MetroPressable(
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
  enabled: Boolean = true,
  opening: Boolean = false,
  dragging: Boolean = false,
  compact: Boolean = false,
  content: @Composable BoxScope.() -> Unit,
) {
  val interactionSource = remember { MutableInteractionSource() }
  val pressed by interactionSource.collectIsPressedAsState()
  val active = (pressed && !dragging) || opening
  val highlightAlpha by animateFloatAsState(
    targetValue = if (active) 1f else 0f,
    animationSpec = if (active || dragging) snap() else tween(durationMillis = Metro.Motion.releaseMs),
    label = "metroPressAlpha",
  )

  Box(
    modifier = modifier
      .alpha(if (enabled) 1f else 0.45f)
      .clickable(
        interactionSource = interactionSource,
        indication = null,
        enabled = enabled,
        onClick = onClick,
      ),
  ) {
    if (highlightAlpha > 0f) {
      Box(
        modifier = Modifier
          .matchParentSize()
          .alpha(highlightAlpha)
          .background(Metro.pressed),
      ) {
        if (!compact) {
          Box(
            modifier = Modifier
              .align(Alignment.CenterStart)
              .fillMaxHeight()
              .width(Metro.Size.pressEdge)
              .background(Metro.accent),
          )
        }
      }
    }
    content()
  }
}
