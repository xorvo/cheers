package com.xorvo.cheers.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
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
import androidx.compose.foundation.text.ClickableText
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.outlined.BookmarkRemove
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.R
import com.xorvo.cheers.data.InboxState
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.LinkedText
import com.xorvo.cheers.data.NotificationContent
import com.xorvo.cheers.data.QuestionResult
import com.xorvo.cheers.data.SharedChange
import com.xorvo.cheers.data.SharedItem
import com.xorvo.cheers.data.SharedQuestion
import com.xorvo.cheers.design.Metro
import com.xorvo.cheers.feedback.GestureFeedback
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun DetailScreen(
  store: InboxStore,
  state: InboxState,
  id: String,
  feedback: GestureFeedback,
  onChangeVisibility: (String, Boolean) -> Boolean,
  onBack: () -> Unit,
) {
  val scope = rememberCoroutineScope()
  val context = LocalContext.current
  val row = remember(state.items, id) { state.items.firstOrNull { it.id == id } }
  var confirmDelete by remember { mutableStateOf(false) }
  var openLinkFailed by remember { mutableStateOf(false) }

  // Mark unread item as read automatically on open, matching iOS DetailView.task(id: row.id).
  LaunchedEffect(row?.id) {
    if (row != null && !row.read) {
      store.edit(SharedChange(kind = "patch", id = row.id, read = true))
    }
  }

  fun openExternalUrl(url: String) {
    val ok = runCatching {
      val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      context.startActivity(intent)
      true
    }.getOrDefault(false)
    if (!ok) openLinkFailed = true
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
    }

    when {
      row != null -> {
        val content = remember(row) { NotificationContent.from(row) }
        val hidden = state.dismissedIDs.contains(id)
        val muted = state.notifications.mutedSources.contains(row.source)

        Column(
          verticalArrangement = Arrangement.spacedBy(18.dp),
          modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = Metro.Size.inset)
            .padding(top = 8.dp, bottom = 32.dp),
        ) {
          Text(
            text = listOfNotNull(row.source.takeIf { it.isNotEmpty() }, row.deviceName)
              .joinToString(" · "),
            color = Metro.accent,
            fontSize = 16.sp,
            fontWeight = FontWeight.Medium,
          )

          if (row.attention) {
            Row(
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
              SoftIcon(resId = R.drawable.ic_soft_attention, size = 18.dp, tint = Metro.attention)
              Text(
                text = "Flagged for attention",
                color = Metro.attention,
                fontSize = 15.sp,
                fontWeight = FontWeight.SemiBold,
              )
            }
          }

          SelectionContainer {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
              if (row.title.isNotEmpty()) {
                LinkedTextView(
                  linked = content.title,
                  style = TextStyle(
                    color = Metro.text,
                    fontSize = 39.sp,
                    fontWeight = FontWeight.Light,
                    letterSpacing = (-1.3).sp,
                    lineHeight = 44.sp,
                  ),
                  onOpenUrl = ::openExternalUrl,
                )
              }
              val subtitle = content.subtitle
              if (subtitle != null && subtitle.text.isNotEmpty()) {
                LinkedTextView(
                  linked = subtitle,
                  style = TextStyle(
                    color = Metro.secondary,
                    fontSize = 17.sp,
                    lineHeight = 23.sp,
                  ),
                  onOpenUrl = ::openExternalUrl,
                )
              }
              if (row.message.isNotEmpty()) {
                LinkedTextView(
                  linked = content.message,
                  style = TextStyle(
                    color = Metro.text,
                    fontSize = 17.sp,
                    lineHeight = 24.sp,
                  ),
                  onOpenUrl = ::openExternalUrl,
                )
              }
            }
          }

          val question = row.question
          if (question != null) {
            QuestionSection(
              itemId = row.id,
              question = question,
              onSubmit = { answer -> store.reply(row.id, answer) },
            )
          }

          val progress = row.progress
          if (progress != null) {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
              Row(
                horizontalArrangement = Arrangement.SpaceBetween,
                modifier = Modifier.fillMaxWidth(),
              ) {
                Text("Progress", color = Metro.text, fontSize = 15.sp)
                Text(
                  text = "$progress%",
                  color = Metro.secondary,
                  style = TextStyle(fontSize = 15.sp, fontFeatureSettings = "tnum"),
                )
              }
              MetroProgressBar(progress = progress, modifier = Modifier.fillMaxWidth())
            }
          }

          Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (!row.thread.isNullOrEmpty()) {
              Text(row.thread, color = Metro.secondary, fontSize = 13.sp)
            }
            Text(
              text = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT)
                .format(Date((row.date * 1000.0).toLong())),
              color = Metro.secondary,
              fontSize = 13.sp,
            )
          }

          for (url in content.links) {
            WebLinkRow(
              url = url,
              onOpen = { openExternalUrl(url) },
            )
          }

          // Flat Metro action list
          Column(modifier = Modifier.fillMaxWidth()) {
            DetailActionRow(
              title = if (hidden) "Restore" else "Dismiss",
              icon = {
                SoftIcon(
                  resId = if (hidden) R.drawable.ic_soft_restore else R.drawable.ic_soft_dismiss,
                  size = 22.dp,
                  tint = Metro.accent,
                )
              },
              onClick = {
                if (onChangeVisibility(id, !hidden)) {
                  onBack()
                }
              },
            )
            DetailActionRow(
              title = if (row.read) "Mark as unread" else "Mark as read",
              icon = {
                SoftIcon(
                  resId = if (row.read) R.drawable.ic_soft_unread else R.drawable.ic_soft_read,
                  size = 22.dp,
                  tint = Metro.accent,
                )
              },
              onClick = {
                feedback.play(GestureFeedback.Event.ACTION)
                store.edit(SharedChange(kind = "patch", id = id, read = !row.read))
              },
            )
            DetailActionRow(
              title = (if (muted) "Unmute " else "Mute ") + row.source,
              enabled = state.notifications.canToggleMute(row.source),
              icon = {
                if (muted) {
                  Icon(
                    imageVector = Icons.Outlined.Notifications,
                    contentDescription = null,
                    tint = Metro.accent,
                    modifier = Modifier.size(22.dp),
                  )
                } else {
                  SoftIcon(resId = R.drawable.ic_soft_mute, size = 22.dp, tint = Metro.accent)
                }
              },
              onClick = {
                store.toggleMute(row.source)
                feedback.play(GestureFeedback.Event.ACTION)
              },
            )
            DetailActionRow(
              title = if (row.pinned) "Unsave" else "Save",
              icon = {
                if (row.pinned) {
                  Icon(
                    imageVector = Icons.Outlined.BookmarkRemove,
                    contentDescription = null,
                    tint = Metro.accent,
                    modifier = Modifier.size(22.dp),
                  )
                } else {
                  SoftIcon(resId = R.drawable.ic_soft_save, size = 22.dp, tint = Metro.accent)
                }
              },
              onClick = {
                feedback.play(GestureFeedback.Event.ACTION)
                store.edit(SharedChange(kind = "patch", id = id, pinned = !row.pinned))
              },
            )
            DetailActionRow(
              title = "Delete everywhere",
              tint = Metro.danger,
              icon = {
                Icon(
                  imageVector = Icons.Outlined.DeleteOutline,
                  contentDescription = null,
                  tint = Metro.danger,
                  modifier = Modifier.size(22.dp),
                )
              },
              onClick = { confirmDelete = true },
            )
          }

          if (state.error != null) {
            Text(state.error, color = Metro.secondary, fontSize = 14.sp)
          }
        }
      }

      state.syncing -> {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
          ) {
            CircularProgressIndicator(color = Metro.accent)
            Text("Loading notification…", color = Metro.secondary, fontSize = 15.sp)
          }
        }
      }

      else -> {
        Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
          Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.padding(Metro.Size.inset),
          ) {
            SoftIcon(resId = R.drawable.ic_soft_inbox, size = 40.dp, tint = Metro.secondary)
            Text("Notification unavailable", color = Metro.text, fontSize = 20.sp, fontWeight = FontWeight.Medium)
            Text(
              text = state.error ?: "This notification may have been removed or replaced.",
              color = Metro.secondary,
              fontSize = 15.sp,
            )
            OutlinedButton(
              onClick = { scope.launch { store.refresh(notifyNewItems = false) } },
              border = BorderStroke(1.dp, Metro.accent),
              colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.accent),
            ) {
              Text("Retry sync")
            }
          }
        }
      }
    }
  }

  if (confirmDelete) {
    AlertDialog(
      onDismissRequest = { confirmDelete = false },
      containerColor = Metro.panel,
      title = { Text("Delete this notification on all devices?", color = Metro.text) },
      confirmButton = {
        TextButton(
          onClick = {
            confirmDelete = false
            store.edit(SharedChange(kind = "delete", id = id))
            onBack()
          },
        ) {
          Text("Delete everywhere", color = Metro.danger, fontWeight = FontWeight.SemiBold)
        }
      },
      dismissButton = {
        TextButton(onClick = { confirmDelete = false }) {
          Text("Cancel", color = Metro.secondary)
        }
      },
    )
  }

  if (openLinkFailed) {
    AlertDialog(
      onDismissRequest = { openLinkFailed = false },
      containerColor = Metro.panel,
      title = { Text("Couldn’t open the link", color = Metro.text) },
      text = { Text("Copy the link and paste it into your browser.", color = Metro.secondary) },
      confirmButton = {
        TextButton(onClick = { openLinkFailed = false }) {
          Text("OK", color = Metro.accent)
        }
      },
    )
  }
}

@Composable
private fun LinkedTextView(
  linked: LinkedText,
  style: TextStyle,
  onOpenUrl: (String) -> Unit,
) {
  if (linked.spans.isEmpty()) {
    Text(text = linked.text, style = style)
    return
  }
  val annotated = remember(linked) {
    buildAnnotatedString {
      append(linked.text)
      for (span in linked.spans) {
        addStyle(
          style = SpanStyle(color = Metro.accent, textDecoration = TextDecoration.Underline),
          start = span.start,
          end = span.end,
        )
        addStringAnnotation(tag = "URL", annotation = span.url, start = span.start, end = span.end)
      }
    }
  }
  @Suppress("DEPRECATION")
  ClickableText(
    text = annotated,
    style = style,
    onClick = { offset ->
      annotated.getStringAnnotations(tag = "URL", start = offset, end = offset)
        .firstOrNull()?.let { onOpenUrl(it.item) }
    },
  )
}

/**
 * Interactive agent question reply panel. Mirrors Shared/QuestionView.swift.
 * The server decides which reply won. Never queue an approval for later delivery.
 */
@Composable
private fun QuestionSection(
  itemId: String,
  question: SharedQuestion,
  onSubmit: suspend (String) -> QuestionResult,
) {
  val scope = rememberCoroutineScope()
  var draft by remember(itemId) { mutableStateOf("") }
  var sending by remember(itemId) { mutableStateOf(false) }
  var outcome by remember(itemId) { mutableStateOf<String?>(null) }
  var failure by remember(itemId) { mutableStateOf<String?>(null) }
  var now by remember(itemId) { mutableDoubleStateOf(System.currentTimeMillis() / 1000.0) }

  LaunchedEffect(itemId, question.expires, question.answered, question.cancelled) {
    if (!question.answered && !question.cancelled) {
      val remainingMs = ((question.expires - now) * 1000.0).toLong()
      if (remainingMs > 0L) {
        delay(remainingMs + 50L)
        now = System.currentTimeMillis() / 1000.0
      }
    }
  }

  fun submit(answer: String) {
    if (sending) return
    sending = true
    failure = null
    scope.launch {
      try {
        val result = onSubmit(answer)
        outcome = if (result.accepted == true) "Reply sent" else "Question already ${result.state.label}"
        draft = ""
      } catch (e: Exception) {
        failure = "Couldn’t confirm your reply. ${e.message ?: "Unknown error"}"
      } finally {
        sending = false
      }
    }
  }

  Column(
    verticalArrangement = Arrangement.spacedBy(10.dp),
    modifier = Modifier.fillMaxWidth(),
  ) {
    when {
      outcome != null -> {
        Text(outcome!!, color = Metro.text, fontWeight = FontWeight.Medium, fontSize = 16.sp)
      }
      question.answered || question.cancelled || now >= question.expires -> {
        Text(question.status(now), color = Metro.text, fontWeight = FontWeight.Medium, fontSize = 16.sp)
      }
      else -> {
        val deadlineDate = Date((question.expires * 1000.0).toLong())
        val isToday = remember(question.expires) {
          val a = Calendar.getInstance()
          val b = Calendar.getInstance().apply { time = deadlineDate }
          a.get(Calendar.YEAR) == b.get(Calendar.YEAR) &&
            a.get(Calendar.DAY_OF_YEAR) == b.get(Calendar.DAY_OF_YEAR)
        }
        val formattedDeadline = remember(question.expires, isToday) {
          if (isToday) {
            DateFormat.getTimeInstance(DateFormat.MEDIUM).format(deadlineDate)
          } else {
            DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.MEDIUM).format(deadlineDate)
          }
        }
        Row(
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
          Text(
            text = "Reply by $formattedDeadline",
            color = Metro.text,
            fontSize = 15.sp,
            fontWeight = FontWeight.Medium,
          )
          if (sending) {
            CircularProgressIndicator(
              color = Metro.accent,
              strokeWidth = 2.dp,
              modifier = Modifier.size(16.dp),
            )
          }
        }

        if (question.choices.isEmpty()) {
          OutlinedTextField(
            value = draft,
            onValueChange = { draft = it },
            placeholder = { Text("Your reply", color = Metro.secondary) },
            singleLine = true,
            enabled = !sending,
            colors = OutlinedTextFieldDefaults.colors(
              focusedBorderColor = Metro.accent,
              unfocusedBorderColor = Metro.track,
              focusedTextColor = Metro.text,
              unfocusedTextColor = Metro.text,
              cursorColor = Metro.accent,
            ),
            modifier = Modifier.fillMaxWidth(),
          )
          if (draft.toByteArray(Charsets.UTF_8).size > 4096) {
            Text("Shorten your reply to 4,096 bytes.", color = Metro.attention, fontSize = 13.sp)
          }
          OutlinedButton(
            onClick = { submit(draft) },
            enabled = !sending && SharedQuestion.validReply(draft),
            border = BorderStroke(1.dp, Metro.accent),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.accent),
            modifier = Modifier
              .fillMaxWidth()
              .defaultMinSize(minHeight = 48.dp),
          ) {
            Text("Send reply", fontWeight = FontWeight.Medium)
          }
        } else {
          for (choice in question.choices) {
            OutlinedButton(
              onClick = { submit(choice) },
              enabled = !sending,
              border = BorderStroke(1.dp, Metro.accent),
              colors = ButtonDefaults.outlinedButtonColors(contentColor = Metro.accent),
              modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = 48.dp),
            ) {
              Text(choice, fontWeight = FontWeight.Medium)
            }
          }
        }

        if (failure != null) {
          Text(failure!!, color = Metro.secondary, fontSize = 14.sp)
        }
      }
    }
  }
}

@Composable
private fun WebLinkRow(
  url: String,
  onOpen: () -> Unit,
) {
  val context = LocalContext.current
  var copied by remember(url) { mutableStateOf(false) }

  LaunchedEffect(copied) {
    if (copied) {
      delay(1500L)
      copied = false
    }
  }

  Row(
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(12.dp),
    modifier = Modifier
      .fillMaxWidth()
      .padding(vertical = 4.dp),
  ) {
    MetroPressable(
      onClick = onOpen,
      modifier = Modifier.weight(1f),
    ) {
      Column(
        verticalArrangement = Arrangement.spacedBy(4.dp),
        modifier = Modifier
          .fillMaxWidth()
          .padding(vertical = 6.dp, horizontal = 4.dp),
      ) {
        Row(
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
          SoftIcon(resId = R.drawable.ic_soft_link, size = 18.dp, tint = Metro.accent)
          Text(
            text = "Open in Browser",
            color = Metro.accent,
            fontSize = 16.sp,
            fontWeight = FontWeight.SemiBold,
          )
        }
        Text(
          text = url,
          color = Metro.secondary,
          fontSize = 13.sp,
        )
      }
    }

    MetroPressable(
      onClick = {
        val clipboard = context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(ClipData.newPlainText("Cheers link", url))
        copied = true
      },
      compact = true,
      modifier = Modifier
        .size(Metro.Size.hitTarget)
        .semantics { contentDescription = if (copied) "Link copied" else "Copy Link" },
    ) {
      SoftIcon(
        resId = if (copied) R.drawable.ic_soft_done else R.drawable.ic_soft_copy,
        size = 22.dp,
        tint = Metro.accent,
        modifier = Modifier.align(Alignment.Center),
      )
    }
  }
}

@Composable
private fun DetailActionRow(
  title: String,
  icon: @Composable () -> Unit,
  onClick: () -> Unit,
  tint: Color = Metro.text,
  enabled: Boolean = true,
) {
  Column(modifier = Modifier.fillMaxWidth()) {
    HorizontalDivider(color = Metro.hairline)
    MetroPressable(
      onClick = onClick,
      enabled = enabled,
      modifier = Modifier.fillMaxWidth(),
    ) {
      Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
        modifier = Modifier
          .fillMaxWidth()
          .defaultMinSize(minHeight = 54.dp)
          .padding(vertical = 12.dp),
      ) {
        icon()
        Text(
          text = title,
          color = tint,
          fontSize = 17.sp,
          fontWeight = FontWeight.Normal,
        )
      }
    }
  }
}
