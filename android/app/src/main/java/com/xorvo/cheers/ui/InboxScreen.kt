package com.xorvo.cheers.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.xorvo.cheers.R
import com.xorvo.cheers.alerts.AlertNotifier
import com.xorvo.cheers.data.FilterChoices
import com.xorvo.cheers.data.InboxFilter
import com.xorvo.cheers.data.InboxState
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.SharedChange
import com.xorvo.cheers.design.Metro
import com.xorvo.cheers.feedback.GestureFeedback
import java.util.UUID
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private data class UndoAction(
  val id: String = UUID.randomUUID().toString(),
  val message: String,
  val event: GestureFeedback.Event,
  val perform: () -> Unit,
)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun InboxScreen(
  store: InboxStore,
  state: InboxState,
  feedback: GestureFeedback,
  notifier: AlertNotifier,
) {
  val scope = rememberCoroutineScope()
  var filter by remember { mutableStateOf<InboxFilter>(InboxFilter.All) }
  var choosing by remember { mutableStateOf(false) }
  var searching by remember { mutableStateOf(false) }
  var query by remember { mutableStateOf("") }
  var showMoreMenu by remember { mutableStateOf(false) }
  var showMoreFiltersDialog by remember { mutableStateOf(false) }
  var showMutedSourcesDialog by remember { mutableStateOf(false) }
  var showSettings by remember { mutableStateOf(false) }
  var showNotificationSettings by remember { mutableStateOf(false) }
  var showPairNewDevice by remember { mutableStateOf(false) }
  var openingId by remember { mutableStateOf<String?>(null) }
  var revealed by remember { mutableStateOf<QueueSwipe.Reveal?>(null) }
  var undo by remember { mutableStateOf<UndoAction?>(null) }
  var nowEpochSeconds by remember { mutableDoubleStateOf(System.currentTimeMillis() / 1000.0) }
  var isPullRefreshing by remember { mutableStateOf(false) }

  // Tick relative ages every 60 seconds just like iOS TimelineView(.periodic(by: 60)).
  LaunchedEffect(Unit) {
    while (true) {
      delay(60_000L)
      nowEpochSeconds = System.currentTimeMillis() / 1000.0
    }
  }

  // Ensure even a very fast tap gets a visible press frame before navigation.
  LaunchedEffect(openingId) {
    val target = openingId ?: return@LaunchedEffect
    delay(Metro.Motion.pressMs)
    if (openingId == target && state.selectedItemId == null) {
      openingId = null
      store.openItem(target)
    }
  }

  // Clear transient UI when navigating into a detail view.
  LaunchedEffect(state.selectedItemId) {
    if (state.selectedItemId != null) {
      revealed = null
      openingId = null
      showSettings = false
      showNotificationSettings = false
      showPairNewDevice = false
      choosing = false
      undo = null
    }
  }

  // Auto-dismiss undo bar after Motion.undo (5.1s).
  LaunchedEffect(undo?.id) {
    val current = undo ?: return@LaunchedEffect
    delay(Metro.Motion.undoMs)
    if (undo?.id == current.id) {
      undo = null
    }
  }

  fun endSearch() {
    searching = false
    query = ""
  }

  fun selectFilter(next: InboxFilter) {
    if (next != filter) feedback.play(GestureFeedback.Event.FILTER)
    endSearch()
    revealed = null
    filter = next
    choosing = false
    undo = null
  }

  fun showUndo(
    message: String,
    event: GestureFeedback.Event = GestureFeedback.Event.ACTION,
    perform: () -> Unit,
  ) {
    undo = UndoAction(message = message, event = event, perform = perform)
  }

  fun changeVisibility(id: String, dismissing: Boolean): Boolean {
    if (!store.setDismissed(dismissing, id)) return false
    feedback.play(if (dismissing) GestureFeedback.Event.DISMISS else GestureFeedback.Event.RESTORE)
    showUndo(
      message = if (dismissing) "Dismissed" else "Restored",
      event = if (dismissing) GestureFeedback.Event.RESTORE else GestureFeedback.Event.DISMISS,
    ) {
      store.setDismissed(!dismissing, id)
    }
    return true
  }

  fun changeMute(source: String) {
    val wasMuted = state.notifications.mutedSources.contains(source)
    if (!store.toggleMute(source)) return
    feedback.play(GestureFeedback.Event.ACTION)
    showUndo(if (wasMuted) "$source unmuted" else "$source muted") {
      if (store.state.value.notifications.mutedSources.contains(source) != wasMuted) {
        store.toggleMute(source)
      }
    }
  }

  // Sub-screens (PairNewDevice / NotificationSettings -> Settings -> Detail -> Queue)
  if (showPairNewDevice) {
    BackHandler { showPairNewDevice = false }
    PairNewDeviceScreen(
      store = store,
      onBack = { showPairNewDevice = false },
    )
    return
  }

  if (showNotificationSettings) {
    BackHandler { showNotificationSettings = false }
    NotificationSettingsScreen(
      store = store,
      state = state,
      notifier = notifier,
      onBack = { showNotificationSettings = false },
    )
    return
  }

  if (showSettings) {
    BackHandler { showSettings = false }
    SettingsScreen(
      store = store,
      state = state,
      feedback = feedback,
      notifier = notifier,
      onOpenNotifications = { showNotificationSettings = true },
      onOpenPairNewDevice = { showPairNewDevice = true },
      onClose = { showSettings = false },
    )
    return
  }

  val detailId = state.selectedItemId
  if (detailId != null) {
    BackHandler { store.closeItem() }
    DetailScreen(
      store = store,
      state = state,
      id = detailId,
      feedback = feedback,
      onChangeVisibility = { targetId, dismissing -> changeVisibility(targetId, dismissing) },
      onBack = { store.closeItem() },
    )
    return
  }

  BackHandler(enabled = choosing || searching || filter != InboxFilter.All || revealed != null) {
    when {
      revealed != null -> revealed = null
      choosing -> choosing = false
      searching -> endSearch()
      filter != InboxFilter.All -> selectFilter(InboxFilter.All)
    }
  }

  val items = state.items
  val visible = remember(items, state.dismissedIDs, filter, query) {
    filter.rows(items = items, dismissed = state.dismissedIDs, query = query)
  }

  Box(
    modifier = Modifier
      .fillMaxSize()
      .background(Metro.canvas)
      .windowInsetsPadding(WindowInsets.statusBars),
  ) {
    Column(modifier = Modifier.fillMaxSize()) {
      QueueHeader(
        filter = filter,
        count = visible.size,
        pending = state.pending,
        choosing = choosing,
        onToggleChooser = {
          revealed = null
          if (!choosing) feedback.play(GestureFeedback.Event.REVEAL)
          choosing = !choosing
          endSearch()
        },
        onClearFilter = { selectFilter(InboxFilter.All) },
        moreButton = {
          Box {
            MetroPressable(
              onClick = {
                revealed = null
                showMoreMenu = true
              },
              compact = true,
              modifier = Modifier
                .size(Metro.Size.hitTarget)
                .semantics { contentDescription = "More" },
            ) {
              Icon(
                imageVector = Icons.Outlined.MoreHoriz,
                contentDescription = null,
                tint = Metro.text,
                modifier = Modifier.align(Alignment.Center),
              )
            }
            DropdownMenu(
              expanded = showMoreMenu,
              onDismissRequest = { showMoreMenu = false },
              containerColor = Metro.panel,
            ) {
              DropdownMenuItem(
                text = { Text("Dismissed", color = Metro.text) },
                leadingIcon = {
                  SoftIcon(R.drawable.ic_soft_restore, size = 20.dp, tint = Metro.text)
                },
                onClick = {
                  showMoreMenu = false
                  selectFilter(InboxFilter.Dismissed)
                },
              )
              DropdownMenuItem(
                text = { Text("Muted sources", color = Metro.text) },
                leadingIcon = {
                  SoftIcon(R.drawable.ic_soft_mute, size = 20.dp, tint = Metro.text)
                },
                onClick = {
                  showMoreMenu = false
                  showMutedSourcesDialog = true
                },
              )
              DropdownMenuItem(
                text = { Text("Search notifications", color = Metro.text) },
                leadingIcon = {
                  SoftIcon(R.drawable.ic_soft_search, size = 20.dp, tint = Metro.text)
                },
                onClick = {
                  showMoreMenu = false
                  revealed = null
                  choosing = false
                  searching = true
                },
              )
              DropdownMenuItem(
                text = { Text("More filters", color = Metro.text) },
                leadingIcon = {
                  SoftIcon(R.drawable.ic_soft_filter, size = 20.dp, tint = Metro.text)
                },
                onClick = {
                  showMoreMenu = false
                  showMoreFiltersDialog = true
                },
              )
              HorizontalDivider(color = Metro.hairline)
              DropdownMenuItem(
                text = { Text("Settings", color = Metro.text) },
                leadingIcon = {
                  Icon(
                    imageVector = Icons.Outlined.Settings,
                    contentDescription = null,
                    tint = Metro.text,
                    modifier = Modifier.size(20.dp),
                  )
                },
                onClick = {
                  showMoreMenu = false
                  revealed = null
                  showSettings = true
                },
              )
            }
          }
        },
      )

      AnimatedContent(
        targetState = choosing,
        transitionSpec = {
          if (targetState) {
            (fadeIn(tween(Metro.Motion.rowsMs)) + slideInHorizontally(tween(Metro.Motion.rowsMs)) { -24 }) togetherWith
              fadeOut(tween(120))
          } else {
            fadeIn(tween(Metro.Motion.selectionMs)) togetherWith fadeOut(tween(100))
          }
        },
        label = "chooserVsQueue",
        modifier = Modifier.weight(1f),
      ) { isChoosing ->
        if (isChoosing) {
          val activeItems = remember(items, state.dismissedIDs) {
            InboxFilter.All.rows(items = items, dismissed = state.dismissedIDs)
          }
          FilterChooser(
            choices = remember(activeItems) { FilterChoices(activeItems) },
            selected = filter,
            onChoose = ::selectFilter,
          )
        } else {
          Column(modifier = Modifier.fillMaxSize()) {
            if (searching) {
              SearchBox(
                query = query,
                onQueryChange = {
                  revealed = null
                  query = it
                },
                onCancel = ::endSearch,
              )
            }

            PullToRefreshBox(
              isRefreshing = isPullRefreshing,
              onRefresh = {
                revealed = null
                scope.launch {
                  isPullRefreshing = true
                  store.refresh(notifyNewItems = false)
                  isPullRefreshing = false
                }
              },
              modifier = Modifier.fillMaxSize(),
            ) {
              LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(
                  bottom = if (undo != null) 92.dp else 32.dp,
                ),
              ) {
                val errorText = state.error
                if (errorText != null) {
                  item(key = "sync-error") {
                    Column(
                      verticalArrangement = Arrangement.spacedBy(8.dp),
                      modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = Metro.Size.inset, vertical = 10.dp),
                    ) {
                      Text(text = errorText, color = Metro.secondary, fontSize = 14.sp)
                      MetroPressable(
                        onClick = { scope.launch { store.refresh(notifyNewItems = false) } },
                        enabled = !state.syncing,
                        compact = true,
                      ) {
                        Text(
                          text = "Retry sync",
                          color = Metro.accent,
                          fontSize = 16.sp,
                          fontWeight = FontWeight.Medium,
                          modifier = Modifier.padding(vertical = 8.dp),
                        )
                      }
                    }
                  }
                }

                if (visible.isEmpty()) {
                  item(key = "empty-state") {
                    Column(
                      verticalArrangement = Arrangement.spacedBy(12.dp),
                      modifier = Modifier
                        .fillMaxWidth()
                        .padding(Metro.Size.inset),
                    ) {
                      Text(
                        text = when {
                          searching -> "No matches"
                          filter == InboxFilter.Dismissed -> "Nothing dismissed"
                          else -> "All clear"
                        },
                        color = Metro.text,
                        fontSize = 28.sp,
                        fontWeight = FontWeight.Light,
                      )
                      if (filter != InboxFilter.All || query.isNotEmpty()) {
                        MetroPressable(
                          onClick = { selectFilter(InboxFilter.All) },
                          compact = true,
                        ) {
                          Text(
                            text = "Show all notifications",
                            color = Metro.accent,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.padding(vertical = 10.dp),
                          )
                        }
                      } else {
                        Text(
                          text = "New notifications will appear here.",
                          color = Metro.secondary,
                          fontSize = 16.sp,
                        )
                      }
                    }
                  }
                }

                items(visible, key = { it.id }) { row ->
                  val muted = state.notifications.mutedSources.contains(row.source)
                  val restoring = filter == InboxFilter.Dismissed
                  QueueSwipeRow(
                    id = row.id,
                    revealed = revealed,
                    onRevealedChange = { revealed = it },
                    opening = openingId == row.id,
                    restoring = restoring,
                    read = row.read,
                    muted = muted,
                    canMute = state.notifications.canToggleMute(row.source),
                    feedback = feedback,
                    onOpen = {
                      if (openingId == null) {
                        openingId = row.id
                        feedback.play(GestureFeedback.Event.OPEN)
                      }
                    },
                    onChangeVisibility = { changeVisibility(row.id, !restoring) },
                    onChangeRead = {
                      store.edit(SharedChange(kind = "patch", id = row.id, read = !row.read))
                      feedback.play(GestureFeedback.Event.ACTION)
                      showUndo(if (row.read) "Marked as unread" else "Marked as read") {
                        store.edit(SharedChange(kind = "patch", id = row.id, read = row.read))
                      }
                    },
                    onChangeMute = { changeMute(row.source) },
                  ) {
                    NotificationRow(
                      item = row,
                      filter = filter,
                      muted = muted,
                      nowEpochSeconds = nowEpochSeconds,
                    )
                  }
                }
              }
            }
          }
        }
      }
    }

    // Non-blocking bottom Undo bar in safe-area inset
    AnimatedVisibility(
      visible = undo != null,
      enter = fadeIn(tween(Metro.Motion.rowsMs)) + slideInVertically(tween(Metro.Motion.rowsMs)) { it / 2 },
      exit = fadeOut(tween(Metro.Motion.rowsMs)) + slideOutVertically(tween(Metro.Motion.rowsMs)) { it / 2 },
      modifier = Modifier
        .align(Alignment.BottomCenter)
        .windowInsetsPadding(WindowInsets.navigationBars)
        .padding(12.dp),
    ) {
      val currentUndo = undo
      if (currentUndo != null) {
        Row(
          verticalAlignment = Alignment.CenterVertically,
          modifier = Modifier
            .fillMaxWidth()
            .background(Metro.panel)
            .padding(horizontal = 18.dp, vertical = 5.dp),
        ) {
          Text(
            text = currentUndo.message,
            color = Metro.text,
            fontSize = 16.sp,
            maxLines = 2,
            modifier = Modifier.weight(1f),
          )
          MetroPressable(
            onClick = {
              currentUndo.perform()
              undo = null
              feedback.play(currentUndo.event)
            },
            compact = true,
            modifier = Modifier.defaultMinSize(minHeight = Metro.Size.hitTarget),
          ) {
            Text(
              text = "Undo",
              color = Metro.accent,
              fontSize = 16.sp,
              fontWeight = FontWeight.SemiBold,
              modifier = Modifier
                .align(Alignment.Center)
                .padding(horizontal = 10.dp),
            )
          }
        }
      }
    }
  }

  // More filters dialog (Unread / Attention / Saved)
  if (showMoreFiltersDialog) {
    AlertDialog(
      onDismissRequest = { showMoreFiltersDialog = false },
      containerColor = Metro.panel,
      title = { Text("More filters", color = Metro.text) },
      text = {
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
          FilterMenuDialogRow("Unread", R.drawable.ic_soft_unread) {
            showMoreFiltersDialog = false
            selectFilter(InboxFilter.Unread)
          }
          FilterMenuDialogRow("Attention", R.drawable.ic_soft_attention) {
            showMoreFiltersDialog = false
            selectFilter(InboxFilter.Attention)
          }
          FilterMenuDialogRow("Saved", R.drawable.ic_soft_save) {
            showMoreFiltersDialog = false
            selectFilter(InboxFilter.Saved)
          }
        }
      },
      confirmButton = {
        TextButton(onClick = { showMoreFiltersDialog = false }) {
          Text("Close", color = Metro.accent)
        }
      },
    )
  }

  // Muted sources dialog
  if (showMutedSourcesDialog) {
    val mutedList = state.notifications.mutedSources.sorted()
    AlertDialog(
      onDismissRequest = { showMutedSourcesDialog = false },
      containerColor = Metro.panel,
      title = { Text("Muted sources", color = Metro.text) },
      text = {
        if (mutedList.isEmpty()) {
          Text("No muted sources", color = Metro.secondary)
        } else {
          Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            for (name in mutedList) {
              MetroPressable(
                onClick = {
                  showMutedSourcesDialog = false
                  changeMute(name)
                },
                modifier = Modifier.fillMaxWidth(),
              ) {
                Row(
                  verticalAlignment = Alignment.CenterVertically,
                  horizontalArrangement = Arrangement.spacedBy(12.dp),
                  modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(minHeight = 48.dp)
                    .padding(horizontal = 8.dp),
                ) {
                  Icon(
                    imageVector = Icons.Outlined.Notifications,
                    contentDescription = null,
                    tint = Metro.accent,
                    modifier = Modifier.size(20.dp),
                  )
                  Text("Unmute $name", color = Metro.text, fontSize = 16.sp)
                }
              }
            }
          }
        }
      },
      confirmButton = {
        TextButton(onClick = { showMutedSourcesDialog = false }) {
          Text("Done", color = Metro.accent)
        }
      },
    )
  }
}

@Composable
private fun FilterMenuDialogRow(
  label: String,
  iconRes: Int,
  onClick: () -> Unit,
) {
  MetroPressable(
    onClick = onClick,
    modifier = Modifier.fillMaxWidth(),
  ) {
    Row(
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(12.dp),
      modifier = Modifier
        .fillMaxWidth()
        .defaultMinSize(minHeight = 48.dp)
        .padding(horizontal = 8.dp),
    ) {
      SoftIcon(resId = iconRes, size = 20.dp, tint = Metro.accent)
      Text(label, color = Metro.text, fontSize = 17.sp)
    }
  }
}

@Composable
private fun SearchBox(
  query: String,
  onQueryChange: (String) -> Unit,
  onCancel: () -> Unit,
) {
  val focusRequester = remember { FocusRequester() }
  LaunchedEffect(Unit) {
    focusRequester.requestFocus()
  }
  Row(
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(10.dp),
    modifier = Modifier
      .fillMaxWidth()
      .padding(horizontal = Metro.Size.inset, vertical = 6.dp),
  ) {
    SoftIcon(resId = R.drawable.ic_soft_search, size = 20.dp, tint = Metro.secondary)
    Box(modifier = Modifier.weight(1f)) {
      if (query.isEmpty()) {
        Text("Search notifications", color = Metro.secondary, fontSize = 17.sp)
      }
      BasicTextField(
        value = query,
        onValueChange = onQueryChange,
        singleLine = true,
        textStyle = TextStyle(color = Metro.text, fontSize = 17.sp),
        cursorBrush = SolidColor(Metro.accent),
        modifier = Modifier
          .fillMaxWidth()
          .focusRequester(focusRequester),
      )
    }
    MetroPressable(
      onClick = onCancel,
      compact = true,
      modifier = Modifier.defaultMinSize(minHeight = Metro.Size.hitTarget),
    ) {
      Text(
        text = "Cancel",
        color = Metro.accent,
        fontSize = 16.sp,
        modifier = Modifier
          .align(Alignment.Center)
          .padding(horizontal = 6.dp),
      )
    }
  }
}
