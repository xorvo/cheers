package com.xorvo.cheers.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.KeyboardArrowDown
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.R
import com.xorvo.cheers.data.FilterChoices
import com.xorvo.cheers.data.InboxFilter
import com.xorvo.cheers.design.Metro

@Composable
fun QueueHeader(
  filter: InboxFilter,
  count: Int,
  pending: Int,
  choosing: Boolean,
  onToggleChooser: () -> Unit,
  onClearFilter: () -> Unit,
  moreButton: @Composable () -> Unit,
) {
  val chevronRotation by animateFloatAsState(
    targetValue = if (choosing) 180f else 0f,
    animationSpec = tween(durationMillis = Metro.Motion.selectionMs),
    label = "chooserChevron",
  )

  Column(
    modifier = Modifier
      .fillMaxWidth()
      .padding(horizontal = Metro.Size.inset)
      .padding(top = 12.dp, bottom = 4.dp),
    verticalArrangement = Arrangement.spacedBy(6.dp),
  ) {
    // Kicker row: CHEERS [/ CATEGORY] [N pending] [...]
    Box(
      modifier = Modifier
        .fillMaxWidth()
        .defaultMinSize(minHeight = 24.dp),
    ) {
      Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier
          .align(Alignment.CenterStart)
          .fillMaxWidth()
          .padding(end = Metro.Size.hitTarget),
      ) {
        Text(
          text = "CHEERS",
          color = Metro.text,
          fontSize = Metro.Size.caption,
          fontWeight = FontWeight.SemiBold,
          letterSpacing = 2.sp,
          maxLines = 1,
        )
        val category = filter.category
        if (category != null) {
          Text("/", color = Metro.secondary, fontSize = Metro.Size.caption, maxLines = 1)
          Text(
            text = category.uppercase(),
            color = Metro.accent,
            fontSize = 12.sp,
            fontWeight = FontWeight.Medium,
            letterSpacing = 1.7.sp,
            maxLines = 1,
          )
        }
        Spacer(modifier = Modifier.weight(1f))
        if (pending > 0) {
          Text(
            text = "$pending pending",
            color = Metro.secondary,
            fontSize = 12.sp,
            maxLines = 1,
          )
        }
      }
      Box(
        modifier = Modifier
          .align(Alignment.CenterEnd),
      ) {
        moreButton()
      }
    }

    // Large Metro display filter heading + raised count + chevron + clear button
    Row(
      verticalAlignment = Alignment.CenterVertically,
      modifier = Modifier.fillMaxWidth(),
    ) {
      MetroPressable(
        onClick = onToggleChooser,
        compact = true,
        modifier = Modifier
          .weight(1f, fill = false)
          .semantics {
            val noun = if (count == 1) "notification" else "notifications"
            contentDescription = "${filter.title}, $count $noun"
          },
      ) {
        Row(
          verticalAlignment = Alignment.Top,
          horizontalArrangement = Arrangement.spacedBy(7.dp),
          modifier = Modifier.defaultMinSize(minHeight = Metro.Size.headingLine),
        ) {
          val headingSize = if (filter.title.length > 14) 36.sp else Metro.Size.heading
          Text(
            text = filter.title,
            color = Metro.text,
            fontSize = headingSize,
            fontWeight = FontWeight.Light,
            letterSpacing = (-headingSize.value * 0.05f).sp,
            lineHeight = (headingSize.value * 1.08f).sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
          )
          Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.padding(top = 6.dp),
          ) {
            Text(
              text = count.toString(),
              color = Metro.accent,
              style = TextStyle(
                fontSize = Metro.Size.count,
                fontWeight = FontWeight.Light,
                fontFeatureSettings = "tnum",
              ),
              maxLines = 1,
            )
            Icon(
              imageVector = Icons.Rounded.KeyboardArrowDown,
              contentDescription = null,
              tint = Metro.accent,
              modifier = Modifier
                .size(18.dp)
                .rotate(chevronRotation),
            )
          }
        }
      }

      Spacer(modifier = Modifier.weight(1f))

      if (filter != InboxFilter.All) {
        MetroPressable(
          onClick = onClearFilter,
          compact = true,
          modifier = Modifier
            .size(Metro.Size.hitTarget)
            .semantics { contentDescription = "Clear filter" },
        ) {
          SoftIcon(
            resId = R.drawable.ic_soft_close,
            size = 27.dp,
            tint = Metro.accent,
            modifier = Modifier.align(Alignment.Center),
          )
        }
      }
    }
  }
}

@Composable
fun FilterChooser(
  choices: FilterChoices,
  selected: InboxFilter,
  onChoose: (InboxFilter) -> Unit,
) {
  LazyColumn(
    modifier = Modifier.fillMaxSize(),
  ) {
    item(key = "all") {
      FilterChoiceRow(
        choice = choices.all,
        overrideTitle = "All notifications",
        active = choices.all.id == selected,
        onClick = { onChoose(choices.all.id) },
      )
      HorizontalDivider(
        color = Metro.hairline,
        modifier = Modifier
          .padding(horizontal = Metro.Size.inset)
          .padding(bottom = 4.dp),
      )
    }

    if (choices.devices.isNotEmpty()) {
      item(key = "header-devices") {
        FilterGroupHeader("Devices")
      }
      items(choices.devices, key = { "dev-${(it.id as InboxFilter.Device).id}" }) { choice ->
        FilterChoiceRow(
          choice = choice,
          active = choice.id == selected,
          onClick = { onChoose(choice.id) },
        )
      }
    }

    if (choices.sources.isNotEmpty()) {
      item(key = "header-sources") {
        FilterGroupHeader("Sources")
      }
      items(choices.sources, key = { "src-${(it.id as InboxFilter.Source).name}" }) { choice ->
        FilterChoiceRow(
          choice = choice,
          active = choice.id == selected,
          onClick = { onChoose(choice.id) },
        )
      }
    }
  }
}

@Composable
private fun FilterGroupHeader(title: String) {
  Text(
    text = title.uppercase(),
    color = Metro.accent,
    fontSize = 13.sp,
    fontWeight = FontWeight.SemiBold,
    letterSpacing = 2.sp,
    modifier = Modifier
      .padding(horizontal = Metro.Size.inset)
      .padding(top = 19.dp, bottom = 6.dp)
      .semantics { heading() },
  )
}

@Composable
private fun FilterChoiceRow(
  choice: FilterChoices.Choice,
  active: Boolean,
  onClick: () -> Unit,
  overrideTitle: String? = null,
) {
  MetroPressable(
    onClick = onClick,
    modifier = Modifier
      .fillMaxWidth()
      .semantics { selected = active },
  ) {
    Row(
      verticalAlignment = Alignment.CenterVertically,
      modifier = Modifier
        .fillMaxWidth()
        .defaultMinSize(minHeight = 50.dp)
        .padding(horizontal = Metro.Size.inset, vertical = 10.dp),
    ) {
      Text(
        text = overrideTitle ?: choice.id.title,
        color = if (active) Metro.accent else Metro.text,
        fontSize = Metro.Size.choice,
        fontWeight = FontWeight.Normal,
        letterSpacing = (-0.55).sp,
        modifier = Modifier.weight(1f, fill = false),
      )
      if (active) {
        Spacer(modifier = Modifier.width(10.dp))
        SoftIcon(resId = R.drawable.ic_soft_done, size = 20.dp, tint = Metro.accent)
      }
      Spacer(modifier = Modifier.weight(1f))
      Text(
        text = choice.count.toString(),
        color = if (active) Metro.accent else Metro.secondary,
        style = TextStyle(
          fontSize = 16.sp,
          fontFeatureSettings = "tnum",
        ),
      )
    }
  }
}
