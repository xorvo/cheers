package com.xorvo.cheers.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.io.IOException
import java.security.KeyStore
import java.util.UUID
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.serialization.Serializable

@Serializable
data class Pairing(
  val connection: SharedConnection,
  val device: SharedDevice,
)

interface CredentialStorage {
  fun load(): Pairing?
  fun save(pairing: Pairing)
  fun remove()
}

/**
 * Encrypts the pairing credentials with a device-only AES-256-GCM key in AndroidKeyStore
 * and writes them into noBackupFilesDir (never cloud-backed up or transferred).
 */
class AndroidKeystoreCredentialStore(
  context: Context,
  private val keyAlias: String = "com.xorvo.cheers.pairing.v1",
) : CredentialStorage {
  private val file = File(File(context.noBackupFilesDir, "SharedQueue"), "pairing.enc")

  override fun load(): Pairing? {
    if (!file.exists()) return null
    val raw = file.readBytes()
    if (raw.size <= IV_LENGTH) throw IOException("Corrupt credential store.")
    val iv = raw.copyOfRange(0, IV_LENGTH)
    val ciphertext = raw.copyOfRange(IV_LENGTH, raw.size)
    val cipher = Cipher.getInstance(TRANSFORMATION)
    cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(TAG_BITS, iv))
    val plaintext = cipher.doFinal(ciphertext).toString(Charsets.UTF_8)
    return CheersJson.decodeFromString(Pairing.serializer(), plaintext)
  }

  override fun save(pairing: Pairing) {
    val parent = file.parentFile ?: throw IOException("Missing credential directory.")
    if (!parent.exists() && !parent.mkdirs()) throw IOException("Couldn't create credential directory.")
    val plaintext = CheersJson.encodeToString(Pairing.serializer(), pairing).toByteArray(Charsets.UTF_8)
    val cipher = Cipher.getInstance(TRANSFORMATION)
    cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
    val iv = cipher.iv
    val ciphertext = cipher.doFinal(plaintext)
    val combined = ByteArray(iv.size + ciphertext.size)
    System.arraycopy(iv, 0, combined, 0, iv.size)
    System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
    atomicWrite(file, combined)
  }

  override fun remove() {
    if (file.exists() && !file.delete()) {
      throw IOException("Couldn't delete credentials.")
    }
  }

  private fun getOrCreateKey(): SecretKey {
    val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
    val existing = keyStore.getKey(keyAlias, null) as? SecretKey
    if (existing != null) return existing
    val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
    val spec = KeyGenParameterSpec.Builder(
      keyAlias,
      KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
    )
      .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
      .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
      .setKeySize(256)
      .build()
    generator.init(spec)
    return generator.generateKey()
  }

  companion object {
    private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val IV_LENGTH = 12
    private const val TAG_BITS = 128
  }
}

@Serializable
data class CachedInbox(
  val snapshot: SharedSnapshot,
  val pending: List<SharedChange> = emptyList(),
  val notifications: PushSettings? = null,
  val notificationsPending: Boolean? = null,
  val dismissedIDs: Set<String>? = null,
  // Tracks IDs already seen or alerted locally on Android so background sync never double-notifies.
  val seenItemIDs: Set<String>? = null,
) {
  /**
   * Reapply edits made while a fetch was in flight, including unacknowledged
   * operations after a restart. Keep their original opIDs for safe retries.
   */
  val visible: List<SharedItem>
    get() {
      if (pending.isEmpty()) return snapshot.items
      val changesById = pending.groupBy { it.id }
      return snapshot.items.mapNotNull { original ->
        var row = original
        for (edit in changesById[row.id].orEmpty()) {
          if (edit.kind == "delete") return@mapNotNull null
          if (edit.read != null) row = row.copy(read = edit.read)
          if (edit.pinned != null) row = row.copy(pinned = edit.pinned)
        }
        row
      }
    }
}

class QueueFile(val file: File) {
  fun save(queue: CachedInbox) {
    val parent = file.parentFile ?: throw IOException("Missing queue directory.")
    if (!parent.exists() && !parent.mkdirs()) throw IOException("Couldn't create queue directory.")
    val encoded = CheersJson.encodeToString(CachedInbox.serializer(), queue).toByteArray(Charsets.UTF_8)
    atomicWrite(file, encoded)
  }

  fun load(): CachedInbox? {
    if (!file.exists()) return null
    val text = file.readText(Charsets.UTF_8)
    return CheersJson.decodeFromString(CachedInbox.serializer(), text)
  }

  fun remove() {
    if (file.exists() && !file.delete()) {
      throw IOException("Couldn't remove queue cache.")
    }
  }

  companion object {
    fun default(context: Context): QueueFile =
      QueueFile(File(File(context.noBackupFilesDir, "SharedQueue"), "inbox.json"))
  }
}

internal fun atomicWrite(target: File, bytes: ByteArray) {
  if (target.isDirectory) throw IOException("Target path is a directory: ${target.path}")
  val parent = target.parentFile ?: throw IOException("Missing parent directory.")
  val temp = File(parent, ".${target.name}.${UUID.randomUUID()}.tmp")
  try {
    temp.outputStream().use { out ->
      out.write(bytes)
      out.fd.sync()
    }
    if (!temp.renameTo(target)) {
      if (target.exists() && target.isDirectory) {
        throw IOException("Cannot replace directory ${target.path}")
      }
      target.outputStream().use { out ->
        out.write(bytes)
        out.fd.sync()
      }
      temp.delete()
    }
  } catch (e: Exception) {
    temp.delete()
    throw e
  }
}
