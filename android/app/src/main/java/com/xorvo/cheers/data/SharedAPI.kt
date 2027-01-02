package com.xorvo.cheers.data

import java.io.IOException
import java.net.Inet6Address
import java.net.InetAddress
import java.net.URI
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.UUID
import java.util.concurrent.TimeUnit
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLPeerUnverifiedException
import javax.net.ssl.TrustManager
import javax.net.ssl.X509TrustManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildClassSerialDescriptor
import kotlinx.serialization.descriptors.element
import kotlinx.serialization.encoding.CompositeDecoder
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.encoding.decodeStructure
import kotlinx.serialization.encoding.encodeStructure
import kotlinx.serialization.json.Json
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

val CheersJson = Json {
  ignoreUnknownKeys = true
  encodeDefaults = true
  explicitNulls = false
}

@Serializable
data class SharedDevice(
  val id: String,
  val name: String,
)

@Serializable
data class SharedQuestion(
  val choices: List<String>,
  val expires: Double,
  val answered: Boolean,
  val cancelled: Boolean,
) {
  fun status(nowEpochSeconds: Double): String {
    if (answered) return "Answered"
    if (cancelled) return "Cancelled"
    return if (nowEpochSeconds >= expires) "Expired" else "Reply requested"
  }

  fun historyLabel(nowEpochSeconds: Double = System.currentTimeMillis() / 1000.0): String {
    val label = status(nowEpochSeconds)
    return if (label == "Reply requested" && choices.isNotEmpty()) {
      choices.joinToString(" / ")
    } else {
      label
    }
  }

  companion object {
    fun validReply(text: String): Boolean {
      if (text.trim().isEmpty()) return false
      if (text.toByteArray(Charsets.UTF_8).size > 4096) return false
      return text.codePoints().noneMatch { Character.getType(it) == Character.CONTROL.toInt() }
    }
  }
}

@Serializable
data class SharedItem(
  val id: String,
  val deviceID: String? = null,
  val deviceName: String? = null,
  val date: Double,
  val source: String,
  val title: String,
  val message: String,
  val attention: Boolean,
  val read: Boolean,
  val pinned: Boolean,
  val subtitle: String? = null,
  val thread: String? = null,
  val replacement: String? = null,
  val progress: Int? = null,
  val url: String? = null,
  val question: SharedQuestion? = null,
)

@Serializable
data class SharedSnapshot(
  val revision: String,
  val device: SharedDevice,
  val items: List<SharedItem>,
)

@Serializable
data class SharedChange(
  val opID: String = UUID.randomUUID().toString(),
  val kind: String,
  val item: SharedItem? = null,
  val id: String? = null,
  val read: Boolean? = null,
  val pinned: Boolean? = null,
  val ifUnsaved: Boolean? = null,
)

@Serializable
data class SharedConnection(
  val endpoint: String,
  val token: String,
  val pin: String = "",
)

@Serializable
enum class PushMode(val title: String) {
  @SerialName("off") OFF("Off"),
  @SerialName("attention") ATTENTION("Attention only"),
  @SerialName("all") ALL("All"),
}

@Serializable
enum class PushSound(val wireName: String, val title: String, val rawName: String?) {
  @SerialName("silent") SILENT("silent", "Silent", null),
  @SerialName("default") SYSTEM("default", "System default", null),
  @SerialName("Bloom") BLOOM("Bloom", "Bloom", "alert_bloom"),
  @SerialName("Clink") CLINK("Clink", "Clink", "alert_clink"),
  @SerialName("Drift") DRIFT("Drift", "Drift", "alert_drift"),
  @SerialName("Failure") FAILURE("Failure", "Failure", "alert_failure"),
  @SerialName("Knock") KNOCK("Knock", "Knock", "alert_knock"),
  @SerialName("Pebble") PEBBLE("Pebble", "Pebble", "alert_pebble"),
  @SerialName("Pop") POP("Pop", "Pop", "alert_pop"),
  @SerialName("Success") SUCCESS("Success", "Success", "alert_success");

  companion object {
    val customSounds: List<PushSound> = entries.filter { it.rawName != null }
  }
}

@Serializable(with = PushSettingsSerializer::class)
data class PushSettings(
  val mode: PushMode = PushMode.OFF,
  val sound: PushSound = PushSound.SILENT,
  val privatePreview: Boolean = true,
  val sourceSounds: Map<String, PushSound> = emptyMap(),
  val mutedDevices: List<String> = emptyList(),
  val mutedSources: List<String> = emptyList(),
  // Local Android option: when enabled with alerts active, keeps a low-priority
  // foreground LAN/VPN sync service running for near-instant alerts without cloud push.
  val liveBackgroundSync: Boolean = true,
) {
  fun canToggleMute(source: String): Boolean =
    mutedSources.contains(source) || (source.isNotEmpty() && mutedSources.size < 256)
}

object PushSettingsSerializer : KSerializer<PushSettings> {
  private val sourceSoundsSerializer = MapSerializer(String.serializer(), PushSound.serializer())
  private val stringListSerializer = ListSerializer(String.serializer())

  override val descriptor: SerialDescriptor = buildClassSerialDescriptor("PushSettings") {
    element<PushMode>("mode")
    element<PushSound>("sound")
    element<Boolean>("privatePreview")
    element("sourceSounds", sourceSoundsSerializer.descriptor)
    element("mutedDevices", stringListSerializer.descriptor)
    element("mutedSources", stringListSerializer.descriptor, isOptional = true)
    element<Boolean>("liveBackgroundSync", isOptional = true)
  }

  override fun serialize(encoder: Encoder, value: PushSettings) {
    encoder.encodeStructure(descriptor) {
      encodeSerializableElement(descriptor, 0, PushMode.serializer(), value.mode)
      encodeSerializableElement(descriptor, 1, PushSound.serializer(), value.sound)
      encodeBooleanElement(descriptor, 2, value.privatePreview)
      encodeSerializableElement(descriptor, 3, sourceSoundsSerializer, value.sourceSounds)
      encodeSerializableElement(descriptor, 4, stringListSerializer, value.mutedDevices)
      if (value.mutedSources.isNotEmpty()) {
        encodeSerializableElement(descriptor, 5, stringListSerializer, value.mutedSources)
      }
      if (!value.liveBackgroundSync) {
        encodeBooleanElement(descriptor, 6, value.liveBackgroundSync)
      }
    }
  }

  override fun deserialize(decoder: Decoder): PushSettings = decoder.decodeStructure(descriptor) {
    var mode = PushMode.OFF
    var sound = PushSound.SILENT
    var privatePreview = true
    var sourceSounds = emptyMap<String, PushSound>()
    var mutedDevices = emptyList<String>()
    var mutedSources = emptyList<String>()
    var liveBackgroundSync = true
    while (true) {
      when (val index = decodeElementIndex(descriptor)) {
        0 -> mode = decodeSerializableElement(descriptor, 0, PushMode.serializer())
        1 -> sound = decodeSerializableElement(descriptor, 1, PushSound.serializer())
        2 -> privatePreview = decodeBooleanElement(descriptor, 2)
        3 -> sourceSounds = decodeSerializableElement(descriptor, 3, sourceSoundsSerializer)
        4 -> mutedDevices = decodeSerializableElement(descriptor, 4, stringListSerializer)
        5 -> mutedSources = decodeSerializableElement(descriptor, 5, stringListSerializer)
        6 -> liveBackgroundSync = decodeBooleanElement(descriptor, 6)
        CompositeDecoder.DECODE_DONE -> break
        else -> error("Unexpected index $index")
      }
    }
    PushSettings(
      mode = mode,
      sound = sound,
      privatePreview = privatePreview,
      sourceSounds = sourceSounds,
      mutedDevices = mutedDevices,
      mutedSources = mutedSources,
      liveBackgroundSync = liveBackgroundSync,
    )
  }
}

@Serializable
data class QuestionRequest(
  val kind: String,
  val id: String? = null,
  val answer: String? = null,
  val source: String? = null,
  val message: String? = null,
  val choices: List<String>? = null,
  val timeout: Int? = null,
)

@Serializable
data class QuestionResult(
  val id: String,
  val state: State,
  val accepted: Boolean? = null,
  val answer: String? = null,
) {
  @Serializable
  enum class State(val label: String) {
    @SerialName("pending") PENDING("pending"),
    @SerialName("answered") ANSWERED("answered"),
    @SerialName("expired") EXPIRED("expired"),
    @SerialName("cancelled") CANCELLED("cancelled"),
    @SerialName("removed") REMOVED("removed"),
  }

  fun requireAccepted() {
    if (accepted != true) throw SharedAPIException("Question already ${state.label}.")
  }
}

class SharedAPIException(override val message: String) : Exception(message)

/**
 * Applies to both shared destinations and links detected in legacy messages.
 * Mirrors Shared/SharedAPI.swift and Shared/web_link.rs.
 */
object SharedWebLink {
  fun parse(value: String?): String? {
    if (value == null) return null
    if (value.toByteArray(Charsets.UTF_8).size > 2048) return null
    val lower = value.lowercase()
    val schemeLen = when {
      lower.startsWith("https://") -> 5
      lower.startsWith("http://") -> 4
      else -> return null
    }
    if (value.contains('\\')) return null
    if (value.any { it.isWhitespace() || Character.isISOControl(it) }) return null

    val afterScheme = value.substring(schemeLen + 3)
    val authorityEnd = afterScheme.indexOfAny(charArrayOf('/', '?', '#')).let {
      if (it == -1) afterScheme.length else it
    }
    val authority = afterScheme.substring(0, authorityEnd)
    if (authority.isEmpty() || authority.contains('%') || authority.contains('@')) return null

    val rawHost: String
    val colon = authority.lastIndexOf(':')
    if (colon != -1 && !authority.substring(colon).contains(']')) {
      val port = authority.substring(colon + 1)
      if (port.isEmpty() || !port.all { it in '0'..'9' }) return null
      val portNum = port.toIntOrNull() ?: return null
      if (portNum !in 0..65535) return null
      rawHost = authority.substring(0, colon)
    } else {
      rawHost = authority
    }
    if (rawHost.isEmpty()) return null

    if (rawHost.startsWith("[")) {
      if (!rawHost.endsWith("]")) return null
      val literal = rawHost.substring(1, rawHost.length - 1)
      if (literal.isEmpty() || !literal.contains(':')) return null
      val parsed = runCatching { InetAddress.getByName(literal) }.getOrNull()
      if (parsed !is Inet6Address) return null
    } else {
      if (rawHost.contains('[') || rawHost.contains(']')) return null
      val labels = rawHost.split('.')
      val last = labels.lastOrNull() ?: return null
      if (last.isEmpty()) {
        // Trailing dot is allowed only if preceding labels exist and are non-empty.
        if (labels.size < 2 || labels.dropLast(1).any { it.isEmpty() }) return null
      } else if (
        last.all { it in '0'..'9' } ||
        (last.lowercase().startsWith("0x") && last.drop(2).all { it.isHexDigit() })
      ) {
        if (labels.size != 4) return null
        if (!labels.all { part ->
            val n = part.toIntOrNull()
            n != null && n in 0..255 && n.toString() == part
          }
        ) return null
      }
    }

    val uri = runCatching { URI(value) }.getOrNull() ?: return null
    if (uri.userInfo != null) return null
    val httpUrl = value.toHttpUrlOrNull() ?: return null
    if (httpUrl.host.isEmpty()) return null
    return value
  }

  fun hostOf(validUrl: String): String? = validUrl.toHttpUrlOrNull()?.host

  private fun Char.isHexDigit(): Boolean =
    this in '0'..'9' || this in 'a'..'f' || this in 'A'..'F'
}

/**
 * QR codes carry a short-lived invitation. Only a redeemed device token belongs in Keystore.
 */
class PairingInvite private constructor(
  val endpoint: String,
  val pin: String,
  private val client: SharedAPI,
) {
  @Serializable
  private data class Payload(
    val endpoint: String,
    val invite: String,
    val pin: String,
  )

  suspend fun redeem(): SharedConnection {
    val token = client.redeemInvite()
    return SharedConnection(endpoint = endpoint, token = token, pin = pin)
  }

  companion object {
    private val strictJson = Json { ignoreUnknownKeys = false }

    fun parse(scanned: String): PairingInvite {
      if (scanned.toByteArray(Charsets.UTF_8).size > 4096) {
        throw SharedAPIException("Scan a pairing code from your Cheers server.")
      }
      val code = runCatching { strictJson.decodeFromString<Payload>(scanned) }.getOrNull()
        ?: throw SharedAPIException("Scan a pairing code from your Cheers server.")
      if (
        !code.endpoint.startsWith("https://") ||
        !code.endpoint.all { it.code in 33..126 } ||
        code.invite.toByteArray(Charsets.UTF_8).size != 43 ||
        !code.invite.all {
          it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_'
        }
      ) {
        throw SharedAPIException("Scan a pairing code from your Cheers server.")
      }
      val api = SharedAPI(SharedConnection(endpoint = code.endpoint, token = code.invite, pin = code.pin))
      return PairingInvite(endpoint = code.endpoint, pin = code.pin, client = api)
    }
  }
}

interface InboxTransport {
  suspend fun fetch(revision: String? = null): SharedSnapshot?
  suspend fun send(changes: List<SharedChange>)
  suspend fun question(command: QuestionRequest): QuestionResult
  suspend fun createInvite(name: String): PairingCode
}

data class PairingCode(
  val name: String,
  val endpoint: String,
  val pin: String,
  val invite: String,
  val expires: Double,
) {
  @Serializable
  private data class QrPayload(
    val endpoint: String,
    val pin: String,
    val invite: String,
  )

  val qrPayload: String
    get() = CheersJson.encodeToString(
      QrPayload.serializer(),
      QrPayload(endpoint = endpoint, pin = pin, invite = invite),
    )

  companion object {
    fun validDeviceName(name: String): Boolean {
      val trimmed = name.trim()
      if (trimmed.isEmpty() || trimmed.codePointCount(0, trimmed.length) > 100) return false
      return trimmed.codePoints().noneMatch { cp ->
        Character.getType(cp) == Character.CONTROL.toInt() ||
          (cp != ' '.code && Character.isWhitespace(cp))
      }
    }
  }
}

class SharedAPI(connection: SharedConnection) : InboxTransport {
  private val baseUrl: HttpUrl
  private val token: String
  private val pin: String
  private val client: OkHttpClient

  init {
    val uri = runCatching { URI(connection.endpoint) }.getOrNull()
    val url = connection.endpoint.toHttpUrlOrNull()
    val host = uri?.host
    val scheme = uri?.scheme
    val validLoopback = scheme == "http" && connection.pin.isEmpty() &&
      host in setOf("localhost", "127.0.0.1", "[::1]", "::1")
    if (
      uri == null || url == null || host.isNullOrEmpty() ||
      uri.userInfo != null || uri.rawQuery != null || uri.rawFragment != null ||
      (scheme != "https" && !validLoopback)
    ) {
      throw SharedAPIException("Enter an HTTPS server address. HTTP is limited to loopback.")
    }
    val digest = connection.pin.replace(":", "").lowercase()
    if (connection.pin.isNotEmpty() && (digest.length != 64 || !digest.all { it.isHexDigit() })) {
      throw SharedAPIException("Use the server certificate’s SHA-256 fingerprint.")
    }
    if (connection.token.isEmpty() || !connection.token.all { it.code in 33..126 }) {
      throw SharedAPIException("Enter a device token.")
    }
    baseUrl = url
    token = connection.token
    pin = digest
    client = buildClient(pin)
  }

  private suspend fun request(
    path: String,
    query: Map<String, String> = emptyMap(),
    body: String? = null,
    pairing: Boolean = false,
  ): String? = withContext(Dispatchers.IO) {
    val urlBuilder = baseUrl.newBuilder().addPathSegments(path)
    for ((k, v) in query) {
      urlBuilder.addQueryParameter(k, v)
    }
    val reqBuilder = Request.Builder()
      .url(urlBuilder.build())
      .header("Authorization", "Bearer $token")
    if (body != null) {
      val mediaType = "application/json; charset=utf-8".toMediaType()
      reqBuilder.post(body.toRequestBody(mediaType))
    } else {
      reqBuilder.get()
    }
    val callClient = if (path == "v1/questions") {
      client.newBuilder().callTimeout(5, TimeUnit.SECONDS).build()
    } else {
      client
    }
    val response = try {
      callClient.newCall(reqBuilder.build()).execute()
    } catch (e: SSLPeerUnverifiedException) {
      if (pin.isNotEmpty()) {
        throw SharedAPIException("Connection cancelled. Check the server certificate fingerprint.")
      }
      throw SharedAPIException("TLS verification failed. Check the server certificate.")
    } catch (e: CertificateException) {
      if (pin.isNotEmpty()) {
        throw SharedAPIException("Connection cancelled. Check the server certificate fingerprint.")
      }
      throw SharedAPIException("TLS verification failed. Check the server certificate.")
    } catch (e: IOException) {
      if (pin.isNotEmpty() && e.cause is CertificateException) {
        throw SharedAPIException("Connection cancelled. Check the server certificate fingerprint.")
      }
      throw SharedAPIException("Offline. Check your network and server connection.")
    }
    response.use { res ->
      val text = res.body?.string().orEmpty()
      when (res.code) {
        200 -> text
        304 -> if (body == null) null else throw SharedAPIException("Unexpected response from the inbox server.")
        401, 403 -> {
          if (pairing) {
            throw SharedAPIException("This code has expired or was already used. Generate a new code and scan again.")
          }
          throw SharedAPIException("Access denied. Check the device token or pair again.")
        }
        404 -> {
          when (path) {
            "v1/questions" -> throw SharedAPIException("Questions require Cheers server 3.4 or newer.")
            "v1/invites" -> throw SharedAPIException("Pairing from a client requires a newer Cheers server.")
            else -> throw SharedAPIException("The inbox server returned HTTP 404.")
          }
        }
        400 -> {
          when (path) {
            "v1/questions" -> throw SharedAPIException("Invalid question or reply. Check the length and choices.")
            "v1/invites" -> throw SharedAPIException("Use a printable device name of 1–100 characters.")
            else -> throw SharedAPIException("The inbox server returned HTTP 400.")
          }
        }
        else -> throw SharedAPIException("The inbox server returned HTTP ${res.code}.")
      }
    }
  }

  @Serializable
  private data class PairReply(val token: String)

  internal suspend fun redeemInvite(): String {
    val data = request("v1/pair", body = "", pairing = true)
      ?: throw SharedAPIException("The server didn’t return a device token.")
    val reply = runCatching { CheersJson.decodeFromString<PairReply>(data) }.getOrNull()
    if (reply == null || reply.token.isEmpty() || reply.token == token) {
      throw SharedAPIException("The server didn’t return a device token.")
    }
    return reply.token
  }

  override suspend fun fetch(revision: String?): SharedSnapshot? {
    val params = linkedMapOf("questions" to "1")
    if (revision != null) params["revision"] = revision
    val data = request("v1/inbox", query = params)
    if (data == null) {
      if (revision != null) return null
      throw SharedAPIException("Server did not return the initial inbox.")
    }
    val snapshot = runCatching { CheersJson.decodeFromString<SharedSnapshot>(data) }.getOrNull()
      ?: throw SharedAPIException("Invalid inbox snapshot.")
    val validIds = snapshot.items.mapTo(HashSet(snapshot.items.size)) { it.id }
    val valid = snapshot.revision.isNotEmpty() &&
      isValidUuid(snapshot.device.id) &&
      validIds.size == snapshot.items.size &&
      snapshot.items.all { item ->
        isValidUuid(item.id) &&
          isValidUuid(item.deviceID) &&
          item.deviceName != null &&
          item.date in 0.0..253_402_300_799.0 &&
          (item.progress == null || item.progress in 0..100)
      }
    if (!valid) throw SharedAPIException("Invalid inbox snapshot.")
    return snapshot
  }

  @Serializable
  private data class ChangesBody(val changes: List<SharedChange>)

  @Serializable
  private data class Confirmation(val ok: Boolean)

  override suspend fun send(changes: List<SharedChange>) {
    val payload = CheersJson.encodeToString(ChangesBody.serializer(), ChangesBody(changes))
    val data = request("v1/changes", body = payload)
      ?: throw SharedAPIException("Changes were not confirmed by the server.")
    val confirmation = runCatching { CheersJson.decodeFromString<Confirmation>(data) }.getOrNull()
    if (confirmation?.ok != true) {
      throw SharedAPIException("Changes were not confirmed by the server.")
    }
  }

  override suspend fun question(command: QuestionRequest): QuestionResult {
    val payload = CheersJson.encodeToString(QuestionRequest.serializer(), command)
    val data = request("v1/questions", body = payload)
      ?: throw SharedAPIException("Missing question response.")
    val result = runCatching { CheersJson.decodeFromString<QuestionResult>(data) }.getOrNull()
      ?: throw SharedAPIException("Missing question response.")
    if (!isValidUuid(result.id) || (command.id != null && command.id != result.id)) {
      throw SharedAPIException("Unexpected question ID.")
    }
    return result
  }

  @Serializable
  private data class InviteRequestBody(val name: String)

  @Serializable
  private data class InviteReplyBody(val invite: String, val expires: Double)

  override suspend fun createInvite(name: String): PairingCode {
    val trimmed = name.trim()
    if (!PairingCode.validDeviceName(trimmed)) {
      throw SharedAPIException("Use a printable device name of 1–100 characters.")
    }
    if (baseUrl.scheme != "https") {
      throw SharedAPIException("QR pairing requires an HTTPS server.")
    }
    val payload = CheersJson.encodeToString(InviteRequestBody.serializer(), InviteRequestBody(trimmed))
    val data = request("v1/invites", body = payload)
      ?: throw SharedAPIException("The server didn’t return a valid pairing code.")
    val reply = runCatching { CheersJson.decodeFromString<InviteReplyBody>(data) }.getOrNull()
    val validInvite = reply != null &&
      reply.invite.toByteArray(Charsets.UTF_8).size == 43 &&
      reply.invite.all {
        it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_'
      }
    if (!validInvite) {
      throw SharedAPIException("The server didn’t return a valid pairing code.")
    }
    val endpoint = baseUrl.toString().trimEnd('/')
    return PairingCode(
      name = trimmed,
      endpoint = endpoint,
      pin = pin,
      invite = reply!!.invite,
      expires = reply.expires,
    )
  }

  companion object {
    fun isValidUuid(value: String?): Boolean {
      if (value == null || value.length != 36) return false
      return runCatching { UUID.fromString(value) }.isSuccess
    }

    internal fun sha256Hex(bytes: ByteArray): String =
      MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    private fun buildClient(pin: String): OkHttpClient {
      val builder = OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .cache(null)
        .cookieJar(CookieJar.NO_COOKIES)
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .writeTimeout(12, TimeUnit.SECONDS)
        .callTimeout(30, TimeUnit.SECONDS)

      if (pin.isNotEmpty()) {
        val trustManager = object : X509TrustManager {
          override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) = Unit
          override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
            val leaf = chain.firstOrNull()
              ?: throw CertificateException("Missing server certificate")
            if (sha256Hex(leaf.encoded) != pin) {
              throw CertificateException("Certificate fingerprint mismatch")
            }
          }
          override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
        }
        val sslContext = SSLContext.getInstance("TLS")
        sslContext.init(null, arrayOf<TrustManager>(trustManager), SecureRandom())
        builder.sslSocketFactory(sslContext.socketFactory, trustManager)
        builder.hostnameVerifier(HostnameVerifier { _, session ->
          val leaf = runCatching { session.peerCertificates.firstOrNull() }.getOrNull() as? X509Certificate
          leaf != null && sha256Hex(leaf.encoded) == pin
        })
      }
      return builder.build()
    }

    private fun Char.isHexDigit(): Boolean =
      this in '0'..'9' || this in 'a'..'f' || this in 'A'..'F'
  }
}
