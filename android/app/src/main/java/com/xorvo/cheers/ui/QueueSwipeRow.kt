package com.xorvo.cheers.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.xorvo.cheers.R
import com.xorvo.cheers.design.Metro
import com.xorvo.cheers.feedback.GestureFeedback
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

/**
 * Only an actual rightward pull can commit. Momentum can reveal a button but
 * must never change an item or mute a source. Mirrors ios/App/QueueSwipeRow.swift.
 */
data class QueueSwipe(
  val width: Float,
  val action: Float,
  val initial: Side?,
) {
  enum class Side { LEADING, TRAILING }

  data class Reveal(
    val id: String,
    val side: Side,
  )

  sealed interface Result {
    data object Close : Result
    data class RevealSide(val side: Side) : Result
    data object Commit : Result
  }

  val threshold: Float
    get() = max(action * 1.5f, width * 0.38f)

  fun offset(travel: Float): Float = when (initial) {
    Side.LEADING -> min(width, max(0f, action + travel))
    Side.TRAILING -> min(0f, max(-2f * action, travel - 2f * action))
    null -> min(width, max(-2f * action, travel))
  }

  fun release(travel: Float, velocity: Float): Result {
    val x = offset(travel)
    if (x >= threshold) return Result.Commit
    val projected = x + min(0.5f * action, max(-0.5f * action, velocity * 0.08f))
    if (x > 0f && projected > 0.45f * action) return Result.RevealSide(Side.LEADING)
    if (x < 0f && projected < -0.7f * action) return Result.RevealSide(Side.TRAILING)
    return Result.Close
  }
}

@Composable
fun QueueSwipeRow(
  id: String,
  revealed: QueueSwipe.Reveal?,
  onRevealedChange: (QueueSwipe.Reveal?) -> Unit,
  opening: Boolean,
  restoring: Boolean,
  read: Boolean,
  muted: Boolean,
  canMute: Boolean,
  feedback: GestureFeedback,
  onOpen: () -> Unit,
  onChangeVisibility: () -> Boolean,
  onChangeRead: () -> Unit,
  onChangeMute: () -> Unit,
  content: @Composable () -> Unit,
) {
  val density = LocalDensity.current
  val scope = rememberCoroutineScope()

  val minHitPx = with(density) { Metro.Size.hitTarget.toPx() }
  val baseActionPx = with(density) { Metro.Size.swipeAction.toPx() }

  var widthPx by remember { mutableFloatStateOf(0f) }
  var dragging by remember { mutableStateOf(false) }
  var departing by remember { mutableStateOf(false) }
  val animatedOffset = remember(id) { Animatable(0f) }

  val side = if (revealed?.id == id) revealed.side else null
  val actionPx = if (widthPx > 0f) {
    max(minHitPx, min(widthPx * 0.35f, baseActionPx))
  } else {
    baseActionPx
  }

  val targetRestOffset = when {
    departing -> widthPx
    side == QueueSwipe.Side.LEADING -> actionPx
    side == QueueSwipe.Side.TRAILING -> -2f * actionPx
    else -> 0f
  }

  LaunchedEffect(targetRestOffset, dragging, widthPx) {
    if (!dragging && widthPx > 0f) {
      animatedOffset.animateTo(
        targetValue = targetRestOffset,
        animationSpec = tween(
          durationMillis = Metro.Motion.selectionMs,
          easing = FastOutSlowInEasing,
        ),
      )
    }
  }

  val visibilityTitle = if (restoring) "Restore" else "Dismiss"
  val readTitle = if (read) "Unread" else "Read"
  val muteTitle = if (muted) "Unmute" else "Mute"

  val currentOffset = animatedOffset.value
  val layoutNow = QueueSwipe(width = widthPx, action = actionPx, initial = side)
  val armed = widthPx > 0f && currentOffset >= layoutNow.threshold

  fun commitSwipe() {
    if (onChangeVisibility()) {
      departing = true
      onRevealedChange(null)
    } else {
      onRevealedChange(null)
      scope.launch {
        animatedOffset.animateTo(0f, tween(Metro.Motion.selectionMs))
      }
    }
  }

  fun performAction(action: () -> Unit) {
    onRevealedChange(null)
    action()
  }

  Box(
    modifier = Modifier
      .fillMaxWidth()
      .height(IntrinsicSize.Min)
      .clipToBounds()
      .onSizeChanged { widthPx = it.width.toFloat() }
      .semantics {
        val actions = mutableListOf(
          CustomAccessibilityAction(visibilityTitle) {
            onRevealedChange(null)
            onChangeVisibility()
          },
          CustomAccessibilityAction(if (read) "Mark as unread" else "Mark as read") {
            performAction(onChangeRead)
            true
          },
        )
        if (canMute) {
          actions.add(
            CustomAccessibilityAction(muteTitle) {
              performAction(onChangeMute)
              true
            }
          )
        }
        customActions = actions
      }
      .pointerInput(id, side, widthPx, actionPx, restoring) {
        if (widthPx <= 0f) return@pointerInput
        var dragTravel = 0f
        var wasArmed = false
        val velocityTracker = VelocityTracker()
        detectHorizontalDragGestures(
          onDragStart = {
            dragging = true
            dragTravel = 0f
            velocityTracker.resetTracking()
            val startLayout = QueueSwipe(width = widthPx, action = actionPx, initial = side)
            wasArmed = startLayout.offset(0f) >= startLayout.threshold
            if (revealed != null && revealed.id != id) {
              onRevealedChange(null)
            }
          },
          onDragCancel = {
            dragging = false
            scope.launch {
              animatedOffset.animateTo(
                targetValue = when (side) {
                  QueueSwipe.Side.LEADING -> actionPx
                  QueueSwipe.Side.TRAILING -> -2f * actionPx
                  null -> 0f
                },
                animationSpec = tween(Metro.Motion.selectionMs),
              )
            }
          },
          onDragEnd = {
            val activeLayout = QueueSwipe(width = widthPx, action = actionPx, initial = side)
            val velocityX = velocityTracker.calculateVelocity().x
            val result = activeLayout.release(dragTravel, velocityX)
            dragging = false
            when (result) {
              QueueSwipe.Result.Commit -> commitSwipe()
              is QueueSwipe.Result.RevealSide -> {
                onRevealedChange(QueueSwipe.Reveal(id, result.side))
                val target = if (result.side == QueueSwipe.Side.LEADING) actionPx else -2f * actionPx
                scope.launch { animatedOffset.animateTo(target, tween(Metro.Motion.selectionMs)) }
              }
              QueueSwipe.Result.Close -> {
                onRevealedChange(null)
                scope.launch { animatedOffset.animateTo(0f, tween(Metro.Motion.selectionMs)) }
              }
            }
          },
          onHorizontalDrag = { change, dragAmount ->
            change.consume()
            dragTravel += dragAmount
            velocityTracker.addPosition(change.uptimeMillis, change.position)
            val activeLayout = QueueSwipe(width = widthPx, action = actionPx, initial = side)
            val nextOffset = activeLayout.offset(dragTravel)
            val nowArmed = nextOffset >= activeLayout.threshold
            if (!wasArmed && nowArmed) {
              feedback.swipeThreshold()
            }
            wasArmed = nowArmed
            scope.launch { animatedOffset.snapTo(nextOffset) }
          },
        )
      },
  ) {
    // Full-height Metro swipe panels behind the foreground row.
    if (currentOffset > 0.5f) {
      val panelWidthDp = with(density) { max(actionPx, currentOffset).toDp() }
      val panelShiftX = min(0f, currentOffset - actionPx).roundToInt()
      Box(
        modifier = Modifier
          .align(Alignment.CenterStart)
          .fillMaxHeight()
          .width(panelWidthDp)
          .offset { IntOffset(panelShiftX, 0) },
      ) {
        SwipePanelButton(
          title = visibilityTitle,
          backgroundColor = Metro.dismiss,
          enabled = true,
          dragging = dragging,
          onClick = { commitSwipe() },
          modifier = Modifier.fillMaxWidth().fillMaxHeight(),
        ) {
          SoftIcon(
            resId = if (restoring) R.drawable.ic_soft_restore else R.drawable.ic_soft_dismiss,
            size = 24.dp,
            tint = Metro.text,
          )
        }
        if (armed) {
          Box(
            modifier = Modifier
              .align(Alignment.CenterEnd)
              .fillMaxHeight()
              .width(Metro.Size.pressEdge)
              .background(Metro.accent),
          )
        }
      }
    } else if (currentOffset < -0.5f) {
      val actionWidthDp = with(density) { actionPx.toDp() }
      val shiftX = (2f * actionPx + currentOffset).roundToInt()
      Row(
        modifier = Modifier
          .align(Alignment.CenterEnd)
          .fillMaxHeight()
          .offset { IntOffset(shiftX, 0) },
      ) {
        SwipePanelButton(
          title = readTitle,
          backgroundColor = Metro.track,
          enabled = true,
          dragging = dragging,
          onClick = { performAction(onChangeRead) },
          modifier = Modifier.width(actionWidthDp).fillMaxHeight(),
        ) {
          SoftIcon(
            resId = if (read) R.drawable.ic_soft_unread else R.drawable.ic_soft_read,
            size = 24.dp,
            tint = Metro.text,
          )
        }
        SwipePanelButton(
          title = muteTitle,
          backgroundColor = Metro.mute,
          enabled = canMute,
          dragging = dragging,
          onClick = { performAction(onChangeMute) },
          modifier = Modifier.width(actionWidthDp).fillMaxHeight(),
        ) {
          if (muted) {
            Icon(
              imageVector = Icons.Outlined.Notifications,
              contentDescription = null,
              tint = Metro.text,
            )
          } else {
            SoftIcon(resId = R.drawable.ic_soft_mute, size = 24.dp, tint = Metro.text)
          }
        }
      }
    }

    // Foreground row.
    MetroPressable(
      onClick = {
        if (revealed != null) {
          onRevealedChange(null)
        } else {
          onOpen()
        }
      },
      opening = opening,
      dragging = dragging,
      modifier = Modifier
        .fillMaxWidth()
        .offset { IntOffset(currentOffset.roundToInt(), 0) }
        .background(Metro.canvas),
    ) {
      content()
    }
  }
}

@Composable
private fun SwipePanelButton(
  title: String,
  backgroundColor: Color,
  enabled: Boolean,
  dragging: Boolean,
  onClick: () -> Unit,
  modifier: Modifier = Modifier,
  icon: @Composable () -> Unit,
) {
  MetroPressable(
    onClick = onClick,
    enabled = enabled,
    dragging = dragging,
    compact = true,
    modifier = modifier.background(backgroundColor),
  ) {
    Column(
      horizontalAlignment = Alignment.CenterHorizontally,
      verticalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterVertically),
      modifier = Modifier
        .fillMaxWidth()
        .fillMaxHeight()
        .padding(horizontal = 4.dp),
    ) {
      icon()
      Text(
        text = title,
        color = Metro.text,
        fontSize = Metro.Size.caption,
        fontWeight = FontWeight.Medium,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
      )
    }
  }
}
