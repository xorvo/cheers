package com.xorvo.cheers.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.R
import com.xorvo.cheers.data.InboxFilter
import com.xorvo.cheers.data.NotificationContent
import com.xorvo.cheers.data.SharedItem
import com.xorvo.cheers.data.SharedQuestion
import com.xorvo.cheers.design.Metro
import java.text.DateFormat
import java.util.Date
import kotlinx.coroutines.delay

@Composable
fun NotificationRow(
  item: SharedItem,
  filter: InboxFilter,
  muted: Boolean,
  nowEpochSeconds: Double,
) {
  val origin = if (filter is InboxFilter.Source) {
    item.deviceName ?: item.source
  } else {
    item.source.ifEmpty { "Cheers" }
  }
  val hasLink = remember(item.id, item.url, item.title, item.subtitle, item.message) {
    NotificationContent.hasLink(item)
  }
  val headline = remember(item.id, item.title, item.message, item.source) {
    NotificationContent.headline(item)
  }

  Column(
    verticalArrangement = Arrangement.spacedBy(5.dp),
    modifier = Modifier
      .fillMaxWidth()
      .padding(horizontal = Metro.Size.inset, vertical = Metro.Size.rowPadding)
      .semantics(mergeDescendants = true) {},
  ) {
    // Metadata row with 5x5 lime unread square in the leading gutter (-16dp offset)
    Box(modifier = Modifier.fillMaxWidth()) {
      if (!item.read) {
        Box(
          modifier = Modifier
            .align(Alignment.CenterStart)
            .offset(x = (-16).dp)
            .size(Metro.Size.marker)
            .background(Metro.accent),
        )
      }
      Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = Modifier.fillMaxWidth(),
      ) {
        Text(
          text = origin,
          color = if (item.read) Metro.read else Metro.accent,
          fontSize = Metro.Size.source,
          fontWeight = FontWeight.Medium,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis,
        )
        if (filter.category == null && !item.deviceName.isNullOrEmpty()) {
          Text(
            text = "· ${item.deviceName}",
            color = Metro.secondary,
            fontSize = Metro.Size.device,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
          )
        }
        if (item.attention && !item.read) {
          SoftIcon(
            resId = R.drawable.ic_soft_attention,
            size = 17.dp,
            tint = Metro.attention,
            contentDescription = "Needs attention",
          )
        }
        if (item.pinned) {
          SoftIcon(
            resId = R.drawable.ic_soft_save,
            size = 16.dp,
            tint = Metro.secondary,
            contentDescription = "Saved",
          )
        }
        if (muted) {
          SoftIcon(
            resId = R.drawable.ic_soft_mute,
            size = 17.dp,
            tint = Metro.secondary,
            contentDescription = "Source muted",
          )
        }
        Spacer(modifier = Modifier.weight(1f))
        Text(
          text = formatRelativeAge(item.date, nowEpochSeconds),
          color = Metro.secondary,
          style = TextStyle(
            fontSize = 15.sp,
            fontFeatureSettings = "tnum",
          ),
          maxLines = 1,
        )
      }
    }

    // Headline row + optional link arrow + optional progress %
    Row(
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(7.dp),
      modifier = Modifier.fillMaxWidth(),
    ) {
      Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
        modifier = Modifier.weight(1f),
      ) {
        Text(
          text = headline,
          color = if (item.read) Metro.read else Metro.text,
          fontSize = Metro.Size.title,
          fontWeight = FontWeight.Normal,
          letterSpacing = (-0.65).sp,
          lineHeight = 32.sp,
          maxLines = 2,
          overflow = TextOverflow.Ellipsis,
          modifier = Modifier.weight(1f, fill = false),
        )
        if (hasLink) {
          SoftIcon(
            resId = R.drawable.ic_soft_link,
            size = 21.dp,
            tint = Metro.accent,
            contentDescription = "Link available",
          )
        }
      }
      val progress = item.progress
      if (progress != null) {
        Text(
          text = "$progress%",
          color = Metro.accent,
          style = TextStyle(
            fontSize = 20.sp,
            fontWeight = FontWeight.Normal,
            fontFeatureSettings = "tnum",
          ),
          maxLines = 1,
        )
      }
    }

    // Live question status
    val question = item.question
    if (question != null) {
      QuestionStatusLine(question = question)
    }

    // 2dp razor-thin progress bar
    val progress = item.progress
    if (progress != null) {
      MetroProgressBar(
        progress = progress,
        modifier = Modifier
          .fillMaxWidth()
          .padding(top = 6.dp),
      )
    }
  }
}

@Composable
fun QuestionStatusLine(question: SharedQuestion) {
  var now by remember { mutableDoubleStateOf(System.currentTimeMillis() / 1000.0) }
  LaunchedEffect(question.expires, question.answered, question.cancelled) {
    if (!question.answered && !question.cancelled) {
      val remainingMs = ((question.expires - now) * 1000.0).toLong()
      if (remainingMs > 0L) {
        delay(remainingMs + 50L)
        now = System.currentTimeMillis() / 1000.0
      }
    }
  }
  Text(
    text = question.status(now),
    color = Metro.secondary,
    fontSize = 15.sp,
    fontWeight = FontWeight.Medium,
  )
}

@Composable
fun MetroProgressBar(
  progress: Int,
  modifier: Modifier = Modifier,
) {
  val fraction = (progress.coerceIn(0, 100)) / 100f
  Box(
    modifier = modifier
      .height(Metro.Size.progress)
      .background(Metro.track),
  ) {
    if (fraction > 0f) {
      Box(
        modifier = Modifier
          .fillMaxWidth(fraction)
          .height(Metro.Size.progress)
          .background(Metro.accent),
      )
    }
  }
}

fun formatRelativeAge(timestampSeconds: Double, nowEpochSeconds: Double): String {
  val seconds = (nowEpochSeconds - timestampSeconds).coerceAtLeast(0.0)
  return when {
    seconds < 60.0 -> "now"
    seconds < 3600.0 -> "${(seconds / 60.0).toInt()}m"
    seconds < 86_400.0 -> "${(seconds / 3600.0).toInt()}h"
    seconds < 31_536_000.0 -> "${(seconds / 86_400.0).toInt()}d"
    else -> DateFormat.getDateInstance(DateFormat.MEDIUM)
      .format(Date((timestampSeconds * 1000.0).toLong()))
  }
}
