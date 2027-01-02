package com.xorvo.cheers

import com.xorvo.cheers.alerts.AlertEvaluator
import com.xorvo.cheers.data.CachedInbox
import com.xorvo.cheers.data.InboxFilter
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.InboxTransport
import com.xorvo.cheers.data.NotificationContent
import com.xorvo.cheers.data.Pairing
import com.xorvo.cheers.data.PairingCode
import com.xorvo.cheers.data.PushMode
import com.xorvo.cheers.data.PushSettings
import com.xorvo.cheers.data.PushSound
import com.xorvo.cheers.data.QueueFile
import com.xorvo.cheers.data.QuestionRequest
import com.xorvo.cheers.data.QuestionResult
import com.xorvo.cheers.data.SharedChange
import com.xorvo.cheers.data.SharedConnection
import com.xorvo.cheers.data.SharedDevice
import com.xorvo.cheers.data.SharedItem
import com.xorvo.cheers.data.SharedSnapshot
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

private class AlertServer(
  private val onFetch: (String?) -> SharedSnapshot?,
) : InboxTransport {
  override suspend fun fetch(revision: String?): SharedSnapshot? = onFetch(revision)
  override suspend fun send(changes: List<SharedChange>) {
    error("Unexpected write")
  }
  override suspend fun question(command: QuestionRequest): QuestionResult {
    error("Unexpected question")
  }
  override suspend fun createInvite(name: String): PairingCode {
    error("Unexpected invite")
  }
}

class AlertTests {
  private lateinit var tempDir: File
  private val item = SharedItem(
    id = UUID.randomUUID().toString().lowercase(),
    deviceID = UUID.randomUUID().toString().lowercase(),
    deviceName = "Mac",
    date = 1_701_000_000.0,
    source = "Agent",
    title = "Report",
    message = "Ready",
    attention = false,
    read = false,
    pinned = false,
  )
  private val device = SharedDevice(id = UUID.randomUUID().toString().lowercase(), name = "Android")

  @Before
  fun setUp() {
    tempDir = Files.createTempDirectory("cheers-alert-test").toFile()
  }

  @After
  fun tearDown() {
    tempDir.deleteRecursively()
  }

  @Test
  fun attachedLinkAndLegacyURLsKeepTextAndDeduplicateDestinations() {
    val lan = "http://192.0.2.24:4321/?key=value"
    val site = "https://example.com/results?run=1&status=done#tests"
    val row = item.copy(
      url = site,
      message = "🎉 Report\n$lan\nMore details ($site).",
    )
    val content = NotificationContent.from(row)
    assertEquals(listOf(site, lan), content.links)
    assertEquals(row.message, content.message.text)
    assertEquals(listOf(lan, site), content.message.spans.map { it.url })
    assertEquals(
      "🎉 Report\n192.0.2.24\nMore details (example.com).",
      NotificationContent.preview(row.message),
    )

    val legacy = NotificationContent.from(row.copy(url = null))
    assertEquals(listOf(lan, site), legacy.links)
  }

  @Test
  fun noLaunchTargetsFromUnsafeTextOrFields() {
    for (text in listOf(
      "file:///etc/passwd",
      "cheers://open",
      "mailto:test@example.com",
      "example.com",
      "https://user:pass@example.com",
      "javascript:alert(1)",
      "https:///path",
    )) {
      val content = NotificationContent.from(item.copy(url = text, message = text))
      assertTrue(text, content.links.isEmpty())
      assertTrue(text, content.message.spans.isEmpty())
    }
  }

  @Test
  fun dismissAndUndoStayLocalAcrossOfflineRestart() = runTest {
    val file = QueueFile(File(tempDir, "inbox.json"))
    val credentials = MemoryCredentialStore()
    val snapshot = SharedSnapshot(revision = "1", device = device, items = listOf(item))
    val server = AlertServer { revision ->
      if (revision != null) throw IOException("Offline")
      snapshot
    }
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    val inbox = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)

    inbox.connect(SharedConnection(endpoint = "https://example.test", token = "test"))
    inbox.refresh()
    assertNotNull(inbox.state.value.error)
    assertTrue(inbox.setDismissed(true, item.id))
    assertFalse(inbox.setDismissed(true, item.id))
    assertEquals(listOf(item), inbox.state.value.items)
    assertEquals(0, inbox.state.value.pending)

    val restarted = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)
    restarted.restore()
    assertEquals(setOf(item.id), restarted.state.value.dismissedIDs)
    restarted.openAlert(item.id)
    assertEquals(item.id, restarted.state.value.selectedItemId)
    assertTrue(restarted.setDismissed(false, item.id))
    val cache = file.load()!!
    assertEquals(emptySet<String>(), cache.dismissedIDs)
    assertEquals(snapshot, cache.snapshot)
    assertTrue(cache.pending.isEmpty())
  }

  @Test
  fun dismissDuringRefreshSurvivesUntilReplacement() = runTest {
    val file = QueueFile(File(tempDir, "inbox.json"))
    val credentials = MemoryCredentialStore()
    var next = SharedSnapshot(revision = "1", device = device, items = listOf(item))
    lateinit var inbox: InboxStore
    val server = AlertServer { revision ->
      if (revision == "1") {
        assertTrue(inbox.setDismissed(true, item.id))
      }
      next
    }
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    inbox = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)
    inbox.connect(SharedConnection(endpoint = "https://example.test", token = "test"))

    next = next.copy(revision = "2", items = listOf(item.copy(read = true)))
    inbox.refresh()
    assertEquals(setOf(item.id), inbox.state.value.dismissedIDs)
    assertEquals(next.items, inbox.state.value.items)

    next = next.copy(revision = "3", items = listOf(item.copy(id = UUID.randomUUID().toString())))
    inbox.refresh()
    assertTrue(inbox.state.value.dismissedIDs.isEmpty())
    assertEquals(emptySet<String>(), file.load()?.dismissedIDs)
    assertFalse(inbox.setDismissed(true, item.id))
  }

  @Test
  fun failedDismissalDoesNotHideNotification() = runTest {
    val file = QueueFile(File(tempDir, "inbox.json"))
    val credentials = MemoryCredentialStore()
    val snapshot = SharedSnapshot(revision = "1", device = device, items = listOf(item))
    val server = AlertServer { snapshot }
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    val inbox = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)
    inbox.connect(SharedConnection(endpoint = "https://example.test", token = "test"))

    // Replace file with a directory to force an atomic write failure.
    file.remove()
    assertTrue(file.file.mkdir())
    assertFalse(inbox.setDismissed(true, item.id))
    assertNotNull(inbox.state.value.error)
    assertTrue(inbox.state.value.dismissedIDs.isEmpty())
    assertEquals(listOf(item), inbox.state.value.items)
  }

  @Test
  fun tapBeforeLaunchUsesExactCachedIDOfflineAndDisconnectClearsRoute() = runTest {
    val file = QueueFile(File(tempDir, "inbox.json"))
    val credentials = MemoryCredentialStore()
    val snapshot = SharedSnapshot(revision = "1", device = device, items = listOf(item))
    file.save(CachedInbox(snapshot = snapshot))
    credentials.save(
      Pairing(
        connection = SharedConnection(endpoint = "https://example.test", token = "test"),
        device = device,
      ),
    )
    val server = AlertServer { throw IOException("Offline") }
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    val inbox = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)

    inbox.openAlert(item.id)
    inbox.restore()
    assertEquals(item.id, inbox.state.value.selectedItemId)
    assertNull(inbox.state.value.items.first().url)
    assertFalse(InboxFilter.Saved.includes(item))

    inbox.closeItem()
    assertNull(inbox.state.value.selectedItemId)
    inbox.openAlert("https://example.com")
    assertNull(inbox.state.value.selectedItemId)
    inbox.openAlert(item.id)
    assertEquals(item.id, inbox.state.value.selectedItemId)
    inbox.disconnect()
    assertNull(inbox.state.value.selectedItemId)
  }

  @Test
  fun alertEvaluatorEnforcesPrivacyTTLModeSoundsAndMutes() {
    val now = 1_760_000_000.0
    val macId = UUID.randomUUID().toString()
    val phoneId = UUID.randomUUID().toString()

    val fresh = SharedItem(
      id = UUID.randomUUID().toString(),
      deviceID = macId,
      deviceName = "Mac",
      date = now - 30.0,
      source = "CI",
      title = "Build status",
      subtitle = "Unit tests",
      message = "All passed",
      attention = true,
      read = false,
      pinned = false,
      progress = 100,
      url = "https://example.org/private",
    )
    val own = fresh.copy(id = UUID.randomUUID().toString(), deviceID = phoneId)
    val alreadyRead = fresh.copy(id = UUID.randomUUID().toString(), read = true)
    val stale = fresh.copy(id = UUID.randomUUID().toString(), date = now - 901.0)
    val inProgress = fresh.copy(id = UUID.randomUUID().toString(), attention = false, progress = 45)
    val nonAttention = fresh.copy(id = UUID.randomUUID().toString(), attention = false)

    // Private preview + attention mode + per-source sound
    val settings = PushSettings(
      mode = PushMode.ATTENTION,
      sound = PushSound.SILENT,
      privatePreview = true,
      sourceSounds = mapOf("CI" to PushSound.CLINK),
    )
    val privateAlerts = AlertEvaluator.evaluate(
      knownItemIDs = emptySet(),
      myDeviceID = phoneId,
      settings = settings,
      incomingItems = listOf(fresh, own, alreadyRead, stale, inProgress, nonAttention),
      nowEpochSeconds = now,
    )
    assertEquals(1, privateAlerts.size)
    assertEquals(fresh.id, privateAlerts[0].itemID)
    assertEquals("Cheers", privateAlerts[0].title)
    assertEquals("You have a new notification.", privateAlerts[0].body)
    assertEquals(PushSound.CLINK, privateAlerts[0].sound)

    // Full preview omits URL and builds deduplicated subtitle
    val fullAlerts = AlertEvaluator.evaluate(
      knownItemIDs = emptySet(),
      myDeviceID = phoneId,
      settings = settings.copy(privatePreview = false, mode = PushMode.ALL),
      incomingItems = listOf(fresh),
      nowEpochSeconds = now,
    )
    assertEquals("Build status", fullAlerts[0].title)
    assertEquals("CI · Mac · 100% · Unit tests", fullAlerts[0].subtitle)
    assertEquals("All passed", fullAlerts[0].body)
    assertFalse(fullAlerts[0].body.contains("example.org"))

    // Muted source suppresses even attention alerts
    val mutedSourceAlerts = AlertEvaluator.evaluate(
      knownItemIDs = emptySet(),
      myDeviceID = phoneId,
      settings = settings.copy(mutedSources = listOf("CI")),
      incomingItems = listOf(fresh),
      nowEpochSeconds = now,
    )
    assertTrue(mutedSourceAlerts.isEmpty())

    // Muted device (case-insensitive UUID match) suppresses alerts
    val mutedDeviceAlerts = AlertEvaluator.evaluate(
      knownItemIDs = emptySet(),
      myDeviceID = phoneId,
      settings = settings.copy(mutedDevices = listOf(macId.uppercase())),
      incomingItems = listOf(fresh),
      nowEpochSeconds = now,
    )
    assertTrue(mutedDeviceAlerts.isEmpty())
  }
}
