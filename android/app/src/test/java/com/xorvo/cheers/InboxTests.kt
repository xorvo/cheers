package com.xorvo.cheers

import com.xorvo.cheers.data.CachedInbox
import com.xorvo.cheers.data.CredentialStorage
import com.xorvo.cheers.data.FilterChoices
import com.xorvo.cheers.data.InboxFilter
import com.xorvo.cheers.data.InboxStore
import com.xorvo.cheers.data.InboxTransport
import com.xorvo.cheers.data.NotificationContent
import com.xorvo.cheers.data.Pairing
import com.xorvo.cheers.data.PairingCode
import com.xorvo.cheers.data.QueueFile
import com.xorvo.cheers.data.QuestionRequest
import com.xorvo.cheers.data.QuestionResult
import com.xorvo.cheers.data.SharedChange
import com.xorvo.cheers.data.SharedConnection
import com.xorvo.cheers.data.SharedDevice
import com.xorvo.cheers.data.SharedItem
import com.xorvo.cheers.data.SharedQuestion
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
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

internal class MemoryCredentialStore : CredentialStorage {
  private var stored: Pairing? = null
  override fun load(): Pairing? = stored
  override fun save(pairing: Pairing) { stored = pairing }
  override fun remove() { stored = null }
}

private class TestServer(var snapshot: SharedSnapshot) : InboxTransport {
  val sent = mutableListOf<SharedChange>()
  var failOnce = true

  override suspend fun fetch(revision: String?): SharedSnapshot? =
    if (revision == snapshot.revision) null else snapshot

  override suspend fun question(command: QuestionRequest): QuestionResult {
    val id = command.id ?: throw IOException("Missing id")
    if (command.kind != "reply" || command.answer != "Yes") throw IOException("Bad reply")
    if (failOnce) {
      failOnce = false
      throw IOException("Offline")
    }
    return QuestionResult(id = id, state = QuestionResult.State.ANSWERED, accepted = true, answer = null)
  }

  override suspend fun createInvite(name: String): PairingCode = PairingCode(
    name = name,
    endpoint = "https://example.test",
    pin = "",
    invite = "a".repeat(43),
    expires = System.currentTimeMillis() / 1000.0 + 300.0,
  )

  override suspend fun send(changes: List<SharedChange>) {
    sent.addAll(changes)
    snapshot = snapshot.copy(
      revision = "2",
      items = snapshot.items.mapIndexed { i, item -> if (i == 0) item.copy(read = true) else item },
    )
    if (failOnce) {
      failOnce = false
      throw IOException("Connection lost")
    }
  }
}

class InboxTests {
  private lateinit var tempDir: File
  private val row = SharedItem(
    id = UUID.randomUUID().toString(),
    deviceID = UUID.randomUUID().toString(),
    deviceName = "Build box",
    date = 1_701_000_000.0,
    source = "CI",
    title = "Tests",
    message = "Failed",
    attention = true,
    read = false,
    pinned = false,
  )
  private val device = SharedDevice(id = UUID.randomUUID().toString(), name = "Phone")

  @Before
  fun setUp() {
    tempDir = Files.createTempDirectory("cheers-inbox-test").toFile()
  }

  @After
  fun tearDown() {
    tempDir.deleteRecursively()
  }

  @Test
  fun offlineEditsSurviveRestart() {
    val file = QueueFile(File(tempDir, "test.json"))
    val incoming = SharedSnapshot(revision = "1", device = device, items = listOf(row))
    assertTrue(InboxFilter.Attention.includes(row))
    val queue = CachedInbox(
      snapshot = incoming,
      pending = listOf(
        SharedChange(kind = "patch", id = row.id, read = true),
        SharedChange(kind = "patch", id = row.id, pinned = true),
      ),
    )
    file.save(queue)
    val restored = file.load()!!
    assertEquals(queue.pending, restored.pending)
    val edited = restored.visible.first()
    assertFalse(InboxFilter.Attention.includes(edited))
    assertFalse(InboxFilter.Unread.includes(edited))
    assertTrue(InboxFilter.Saved.includes(edited))
    file.remove()
    assertNull(file.load())
  }

  @Test
  fun offlineDeleteAndReplacement() {
    val replacement = row.copy(id = UUID.randomUUID().toString())
    val snapshot = SharedSnapshot(revision = "2", device = device, items = listOf(replacement, row))
    var queue = CachedInbox(
      snapshot = snapshot,
      pending = listOf(SharedChange(kind = "delete", id = row.id)),
    )
    assertEquals(listOf(replacement), queue.visible)
    queue = queue.copy(
      snapshot = snapshot.copy(items = listOf(replacement)),
      pending = queue.pending + SharedChange(kind = "patch", id = row.id, read = true),
    )
    assertEquals(listOf(replacement), queue.visible)
  }

  @Test
  fun retryAfterLostAcknowledgment() = runTest {
    val file = QueueFile(File(tempDir, "test.json"))
    val credentials = MemoryCredentialStore()
    val server = TestServer(SharedSnapshot(revision = "1", device = device, items = listOf(row)))
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    val app = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)

    app.connect(SharedConnection(endpoint = "https://example.test", token = "test"))
    assertNull(app.state.value.error)

    val op = SharedChange(kind = "patch", id = row.id, read = true)
    app.edit(op)
    assertNotNull(app.state.value.error)
    assertEquals(1, app.state.value.pending)
    assertEquals(true, app.state.value.items.first().read)

    val reopened = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)
    reopened.restore()
    assertEquals(1, reopened.state.value.pending)
    reopened.refresh()
    assertNull(reopened.state.value.error)
    assertEquals(0, reopened.state.value.pending)
    assertEquals(listOf(op, op), server.sent)

    reopened.disconnect()
    assertNull(file.load())
    assertNull(credentials.load())
  }

  @Test
  fun activeFilterCountsReadRowsAndUsesDeviceIDs() {
    val other = row.copy(id = "other", deviceID = "same-name-different-id", read = true)
    val hidden = row.copy(id = "hidden", source = "ci")
    val items = listOf(row, other, hidden)
    val dismissed = setOf(hidden.id)
    val active = InboxFilter.All.rows(items, dismissed)
    val choices = FilterChoices(active)
    assertEquals(2, choices.all.count)
    assertEquals(listOf(1, 1), choices.devices.map { it.count })
    assertEquals(listOf(2), choices.sources.map { it.count })
    assertEquals(InboxFilter.Source("CI"), choices.sources.first().id)
    assertEquals(listOf(other), InboxFilter.Device(other.deviceID!!, "Build box").rows(items, dismissed))
    assertEquals(listOf(hidden), InboxFilter.Dismissed.rows(items, dismissed))
    assertEquals(listOf(row, other), InboxFilter.Source("CI").rows(items, emptySet()))
    assertEquals(active, InboxFilter.All.rows(items, dismissed, query = "failed"))
    assertEquals(listOf(row), InboxFilter.Unread.rows(items, dismissed))
  }

  @Test
  fun singleFilterCanBeEmptyAfterLastDismissal() {
    val selected = InboxFilter.Source(row.source)
    assertTrue(selected.rows(listOf(row), setOf(row.id)).isEmpty())
    assertEquals(listOf(row), selected.rows(listOf(row), emptySet()))
  }

  @Test
  fun queueHeadlineShowsTheMessageForDefaultCLITitles() {
    assertEquals("Tests", NotificationContent.headline(row))
    for (title in listOf("", "Cheers", "CI")) {
      assertEquals("Failed", NotificationContent.headline(row.copy(title = title)))
    }
  }

  @Test
  fun replyRequiresConfirmationAndNeverEntersOutbox() = runTest {
    val file = QueueFile(File(tempDir, "test.json"))
    val credentials = MemoryCredentialStore()
    val item = row.copy(
      question = SharedQuestion(
        choices = listOf("Yes", "No"),
        expires = System.currentTimeMillis() / 1000.0 + 300.0,
        answered = false,
        cancelled = false,
      ),
    )
    val server = TestServer(SharedSnapshot(revision = "1", device = device, items = listOf(item)))
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
    val app = InboxStore(file = file, credentials = credentials, makeClient = { server }, scope = scope)

    app.connect(SharedConnection(endpoint = "https://example.test", token = "test"))
    try {
      app.reply(row.id, "Yes")
      fail("Offline reply should fail")
    } catch (_: IOException) {
      // Expected
    }
    assertEquals(0, app.state.value.pending)
    assertEquals(false, app.state.value.items.first().question?.answered)

    val result = app.reply(row.id, "Yes")
    assertEquals(true, result.accepted)
    assertEquals(0, app.state.value.pending)
  }
}
