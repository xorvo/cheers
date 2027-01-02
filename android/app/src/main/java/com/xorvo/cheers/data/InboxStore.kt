package com.xorvo.cheers.data

import com.xorvo.cheers.alerts.AlertEvaluator
import com.xorvo.cheers.alerts.EvaluatedAlert
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

data class InboxState(
  val pairing: Pairing? = null,
  val queue: CachedInbox? = null,
  val syncing: Boolean = false,
  val lastSyncMillis: Long? = null,
  val error: String? = null,
  val restoreFailed: Boolean = false,
  val selectedItemId: String? = null,
) {
  val items: List<SharedItem> get() = queue?.visible.orEmpty()
  val dismissedIDs: Set<String> get() = queue?.dismissedIDs.orEmpty()
  val pending: Int get() = queue?.pending?.size ?: 0
  val notifications: PushSettings get() = queue?.notifications ?: PushSettings()
}

interface AlertSink {
  fun postAlerts(alerts: List<EvaluatedAlert>)
  fun clearAlerts()
  fun syncScheduling(pairing: Pairing?, settings: PushSettings)
}

object NoOpAlertSink : AlertSink {
  override fun postAlerts(alerts: List<EvaluatedAlert>) = Unit
  override fun clearAlerts() = Unit
  override fun syncScheduling(pairing: Pairing?, settings: PushSettings) = Unit
}

class InboxStore(
  private val file: QueueFile,
  private val credentials: CredentialStorage,
  private val makeClient: (SharedConnection) -> InboxTransport = ::SharedAPI,
  private val alertSink: AlertSink = NoOpAlertSink,
  private val nowSeconds: () -> Double = { System.currentTimeMillis() / 1000.0 },
  private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate),
) {
  private val _state = MutableStateFlow(InboxState())
  val state: StateFlow<InboxState> = _state.asStateFlow()

  private val syncMutex = Mutex()
  private var api: InboxTransport? = null
  private var refreshAfterSync = false
  private var pendingLaunchItemId: String? = null

  fun restore() {
    if (_state.value.pairing != null) {
      deliverPendingLaunchRoute()
      return
    }
    try {
      val saved = credentials.load() ?: return
      val cache = file.load()
      if (cache == null) {
        credentials.remove()
        return
      }
      if (saved.device.id != cache.snapshot.device.id) {
        throw IOException("Saved pairing does not match cached inbox.")
      }
      api = makeClient(saved.connection)
      // Initialize seenItemIDs if upgrading from a cache that didn't store them.
      val initializedCache = if (cache.seenItemIDs == null) {
        cache.copy(seenItemIDs = cache.snapshot.items.mapTo(HashSet()) { it.id })
      } else {
        cache
      }
      _state.update {
        it.copy(
          pairing = saved,
          queue = initializedCache,
          restoreFailed = false,
          error = null,
        )
      }
      alertSink.syncScheduling(saved, initializedCache.notifications ?: PushSettings())
      deliverPendingLaunchRoute()
    } catch (e: Exception) {
      _state.update {
        it.copy(
          restoreFailed = true,
          error = "Couldn’t restore this inbox. ${e.message ?: "Unknown error"}",
        )
      }
    }
  }

  suspend fun connect(connection: SharedConnection) {
    val current = _state.value
    if (current.syncing || current.pairing != null || current.restoreFailed) return
    _state.update { it.copy(syncing = true, error = null) }
    try {
      val client = makeClient(connection)
      val snapshot = client.fetch(revision = null)
        ?: throw SharedAPIException("Server did not return the initial inbox.")
      val pairing = Pairing(connection = connection, device = snapshot.device)
      val cache = CachedInbox(
        snapshot = snapshot,
        seenItemIDs = snapshot.items.mapTo(HashSet()) { it.id },
      )
      file.save(cache)
      try {
        credentials.save(pairing)
      } catch (e: Exception) {
        runCatching { file.remove() }
        throw e
      }
      api = client
      _state.update {
        it.copy(
          pairing = pairing,
          queue = cache,
          syncing = false,
          lastSyncMillis = System.currentTimeMillis(),
          error = null,
        )
      }
      alertSink.syncScheduling(pairing, cache.notifications ?: PushSettings())
      deliverPendingLaunchRoute()
    } catch (e: CancellationException) {
      _state.update { it.copy(syncing = false) }
      throw e
    } catch (e: Exception) {
      _state.update {
        it.copy(
          syncing = false,
          error = e.message ?: "Couldn’t connect to the server.",
        )
      }
    }
  }

  fun disconnect() {
    if (_state.value.syncing) return
    try {
      alertSink.clearAlerts()
      alertSink.syncScheduling(null, PushSettings())
      file.remove()
      credentials.remove()
      api = null
      pendingLaunchItemId = null
      _state.value = InboxState()
    } catch (e: Exception) {
      _state.update { it.copy(error = e.message ?: "Couldn’t disconnect.") }
    }
  }

  fun setError(message: String?) {
    _state.update { it.copy(error = message) }
  }

  private fun persist(cache: CachedInbox) {
    file.save(cache)
    _state.update { it.copy(queue = cache) }
  }

  fun setDismissed(dismissed: Boolean, id: String): Boolean {
    val cache = _state.value.queue ?: return false
    val currentIds = cache.dismissedIDs.orEmpty()
    if (currentIds.contains(id) == dismissed) return false
    if (cache.visible.none { it.id == id }) return false
    val nextIds = if (dismissed) currentIds + id else currentIds - id
    return try {
      persist(cache.copy(dismissedIDs = nextIds))
      true
    } catch (e: Exception) {
      _state.update { it.copy(error = "Couldn’t save your change. ${e.message}") }
      false
    }
  }

  fun edit(change: SharedChange) {
    val cache = _state.value.queue ?: return
    val updated = cache.copy(pending = cache.pending + change)
    try {
      persist(updated)
      scope.launch { refresh(notifyNewItems = false) }
    } catch (e: Exception) {
      _state.update { it.copy(error = "Couldn’t save your change. ${e.message}") }
    }
  }

  fun updateNotifications(settings: PushSettings): Boolean {
    val stateNow = _state.value
    val cache = stateNow.queue ?: return false
    val old = stateNow.notifications
    if (settings == old) return true
    return try {
      persist(cache.copy(notifications = settings, notificationsPending = false))
      if (settings.mode == PushMode.OFF || (!old.privatePreview && settings.privatePreview)) {
        alertSink.clearAlerts()
      }
      alertSink.syncScheduling(stateNow.pairing, settings)
      true
    } catch (e: Exception) {
      _state.update { it.copy(error = "Couldn’t save notification settings. ${e.message}") }
      false
    }
  }

  fun toggleMute(source: String): Boolean {
    val settings = _state.value.notifications
    if (!settings.canToggleMute(source)) return false
    val nextMuted = if (settings.mutedSources.contains(source)) {
      settings.mutedSources.filterNot { it == source }
    } else {
      settings.mutedSources + source
    }
    return updateNotifications(settings.copy(mutedSources = nextMuted))
  }

  suspend fun reply(id: String, answer: String): QuestionResult {
    val client = api
    val current = _state.value
    val device = current.pairing?.device
    if (client == null || device == null || current.items.none { it.id == id && it.question != null }) {
      throw SharedAPIException("Question unavailable.")
    }
    val result = client.question(QuestionRequest(kind = "reply", id = id, answer = answer))
    if (_state.value.pairing?.device == device) {
      if (_state.value.syncing) {
        refreshAfterSync = true
      } else {
        scope.launch { refresh(notifyNewItems = false) }
      }
    }
    return result
  }

  suspend fun createInvite(name: String): PairingCode {
    val client = api ?: throw SharedAPIException("Connect to a server first.")
    return client.createInvite(name)
  }

  fun openAlert(rawId: String?) {
    val id = rawId?.takeIf { SharedAPI.isValidUuid(it) }
    val current = _state.value
    if (current.pairing == null || current.restoreFailed) {
      if (id != null) pendingLaunchItemId = id
      return
    }
    if (id != null) {
      _state.update { it.copy(selectedItemId = id) }
    }
    if (_state.value.syncing) {
      refreshAfterSync = true
    } else {
      scope.launch { refresh(notifyNewItems = false) }
    }
  }

  fun openItem(id: String) {
    if (_state.value.items.any { it.id == id }) {
      _state.update { it.copy(selectedItemId = id) }
    }
  }

  fun closeItem() {
    _state.update { it.copy(selectedItemId = null) }
  }

  private fun deliverPendingLaunchRoute() {
    val id = pendingLaunchItemId ?: return
    if (_state.value.pairing == null || _state.value.restoreFailed) return
    pendingLaunchItemId = null
    openAlert(id)
  }

  /**
   * Send a stable prefix. Only retire acknowledged operations once the
   * matching server snapshot has been saved locally.
   */
  suspend fun refresh(notifyNewItems: Boolean = false) {
    if (!syncMutex.tryLock()) {
      if (notifyNewItems) refreshAfterSync = true
      return
    }
    var shouldRepeat = false
    try {
      val client = api ?: return
      val start = _state.value.queue ?: return
      _state.update { it.copy(syncing = true) }

      val batch = start.pending.take(100)
      if (batch.isNotEmpty()) {
        client.send(batch)
      }
      val incoming = client.fetch(revision = if (batch.isEmpty()) start.snapshot.revision else null)
      if (incoming != null) {
        val current = _state.value.queue
        if (current == null || incoming.device.id != start.snapshot.device.id) {
          throw SharedAPIException("Unexpected response from the inbox server.")
        }
        val incomingIds = incoming.items.mapTo(HashSet(incoming.items.size)) { it.id }
        val knownBefore = current.seenItemIDs
          ?: current.snapshot.items.mapTo(HashSet(current.snapshot.items.size)) { it.id }
        val alerts = if (notifyNewItems) {
          AlertEvaluator.evaluate(
            knownItemIDs = knownBefore,
            myDeviceID = incoming.device.id,
            settings = current.notifications ?: PushSettings(),
            incomingItems = incoming.items,
            nowEpochSeconds = nowSeconds(),
          )
        } else {
          emptyList()
        }

        val prunedDismissed = current.dismissedIDs?.filterTo(HashSet()) { it in incomingIds }
        val remainingPending = current.pending.drop(batch.size)
        val updatedCache = current.copy(
          snapshot = incoming,
          pending = remainingPending,
          dismissedIDs = prunedDismissed,
          seenItemIDs = incomingIds,
        )
        persist(updatedCache)
        if (alerts.isNotEmpty()) {
          alertSink.postAlerts(alerts)
        }
      } else if (batch.isNotEmpty()) {
        throw SharedAPIException("Unexpected response from the inbox server.")
      }

      _state.update {
        it.copy(
          error = null,
          lastSyncMillis = System.currentTimeMillis(),
        )
      }
      if ((_state.value.pending) > 0) {
        shouldRepeat = true
      }
    } catch (e: CancellationException) {
      throw e
    } catch (e: Exception) {
      _state.update { it.copy(error = e.message ?: "Sync failed.") }
    } finally {
      _state.update { it.copy(syncing = false) }
      val followUp = refreshAfterSync || shouldRepeat
      refreshAfterSync = false
      syncMutex.unlock()
      if (followUp) {
        scope.launch { refresh(notifyNewItems = notifyNewItems) }
      }
    }
  }
}
