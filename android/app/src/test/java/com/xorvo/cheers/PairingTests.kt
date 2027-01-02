package com.xorvo.cheers

import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import com.xorvo.cheers.data.PairingCode
import com.xorvo.cheers.data.PairingInvite
import com.xorvo.cheers.data.SharedAPI
import com.xorvo.cheers.data.SharedAPIException
import com.xorvo.cheers.data.SharedChange
import com.xorvo.cheers.data.SharedConnection
import com.xorvo.cheers.data.SharedWebLink
import java.util.UUID
import kotlinx.coroutines.test.runTest
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class PairingTests {
  private fun payload(
    endpoint: String = "https://192.168.1.20:8743",
    pin: String = "",
    invite: String = "a".repeat(41) + "_-",
  ): String = """{"endpoint":"$endpoint","pin":"$pin","invite":"$invite"}"""

  @Test
  fun scannedInviteKeepsServerAndFingerprint() {
    val pin = "a9".repeat(32)
    val code = PairingInvite.parse(payload(pin = pin))
    assertEquals("https://192.168.1.20:8743", code.endpoint)
    assertEquals(pin, code.pin)

    val trusted = PairingInvite.parse(payload(endpoint = "https://cheers.example.com"))
    assertEquals("", trusted.pin)
  }

  @Test
  fun generatedPairingCodeRoundTripsThroughScannerAndQrMatrix() {
    val pin = "b4".repeat(32)
    val generated = PairingCode(
      name = "iPhone",
      endpoint = "https://192.168.1.20:8743",
      pin = pin,
      invite = "c".repeat(41) + "-_",
      expires = 1_800_000_000.0,
    )
    assertTrue(PairingCode.validDeviceName("iPhone"))
    assertTrue(!PairingCode.validDeviceName(""))
    assertTrue(!PairingCode.validDeviceName("   "))
    assertTrue(!PairingCode.validDeviceName("a".repeat(101)))
    assertTrue(!PairingCode.validDeviceName("bad\nname"))

    val scanned = PairingInvite.parse(generated.qrPayload)
    assertEquals(generated.endpoint, scanned.endpoint)
    assertEquals(generated.pin, scanned.pin)

    val matrix = QRCodeWriter().encode(generated.qrPayload, BarcodeFormat.QR_CODE, 200, 200)
    assertEquals(200, matrix.width)
    assertEquals(200, matrix.height)
  }

  @Test
  fun rejectsUnrelatedCodesAndUnsafePairingDetails() {
    val badPayloads = listOf(
      "https://example.com",
      "{}",
      payload(endpoint = "http://localhost"),
      payload(endpoint = "https://user@server"),
      payload(endpoint = "https://host?secret"),
      payload(endpoint = "https://host\n"),
      payload(pin = "wrong"),
      payload(invite = "short"),
      payload(invite = "+".repeat(43)),
      """{"endpoint":"https://server","pin":"","token":"permanent"}""",
    )
    for (text in badPayloads) {
      try {
        PairingInvite.parse(text)
        fail("Should reject: $text")
      } catch (_: SharedAPIException) {
        // Expected
      }
    }
  }

  @Test
  fun webLinkValidationMatchesSharedPolicy() {
    assertNotNull(SharedWebLink.parse("https://example.org/review/42?a=1#top"))
    assertNotNull(SharedWebLink.parse("http://192.0.2.24:4321/?key=value"))
    assertNotNull(SharedWebLink.parse("https://[::1]:8443/path"))

    val unsafe = listOf(
      null,
      "",
      "file:///etc/passwd",
      "cheers://open",
      "mailto:test@example.com",
      "example.com",
      "https://user:pass@example.com",
      "javascript:alert(1)",
      "https:///path",
      "https://example.com\\path",
      "https://example.com/has space",
      "https://example.com:99999/",
      "https://192.168.01.1/",
      "https://0x7f.0.0.1/",
      "https://example.com/" + "a".repeat(2050),
    )
    for (candidate in unsafe) {
      assertNull("Expected rejection for $candidate", SharedWebLink.parse(candidate))
    }
  }

  @Test
  fun sharedApiLoopbackFetchAndChangesOverHttp() = runTest {
    val server = MockWebServer()
    server.start()
    try {
      val devId = UUID.randomUUID().toString()
      val itemId = UUID.randomUUID().toString()
      val snapshotJson = """
        {"revision":"7","device":{"id":"$devId","name":"Android"},
         "items":[{"id":"$itemId","deviceID":"$devId","deviceName":"Mac","date":1760000000.0,
         "source":"CI","title":"Build","message":"Done","attention":true,"read":false,"pinned":false}]}
      """.trimIndent()
      server.enqueue(MockResponse().setResponseCode(200).setBody(snapshotJson))
      server.enqueue(MockResponse().setResponseCode(304))
      server.enqueue(MockResponse().setResponseCode(200).setBody("""{"ok":true}"""))

      val baseUrl = server.url("/").toString().trimEnd('/')
      val api = SharedAPI(SharedConnection(endpoint = baseUrl, token = "secret-token"))

      val first = api.fetch(revision = null)!!
      assertEquals("7", first.revision)
      assertEquals(1, first.items.size)
      val req1 = server.takeRequest()
      assertEquals("Bearer secret-token", req1.getHeader("Authorization"))
      assertTrue(req1.path!!.startsWith("/v1/inbox?questions=1"))

      val unchanged = api.fetch(revision = "7")
      assertNull(unchanged)
      val req2 = server.takeRequest()
      assertTrue(req2.path!!.contains("revision=7"))

      api.send(listOf(SharedChange(kind = "patch", id = itemId, read = true)))
      val req3 = server.takeRequest()
      assertEquals("POST", req3.method)
      assertEquals("/v1/changes", req3.path)
    } finally {
      server.shutdown()
    }
  }
}
