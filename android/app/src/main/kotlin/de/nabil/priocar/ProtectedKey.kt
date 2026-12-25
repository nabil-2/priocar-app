package de.nabil.priocar

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.DataInputStream
import java.io.FileOutputStream
import java.nio.channels.Channels
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.StandardCopyOption
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Delete the retired credential without reading it or touching the Routes or TomTom keys. */
internal fun removeRetiredCredential(context: Context) {
    try {
        val migrations = context.getSharedPreferences("migrations", Context.MODE_PRIVATE)
        if (migrations.getBoolean("removedNavigationV1", false)) return
        ProtectedKey("de.nabil.priocar.navigation.v1", "navigation-key.v1").clear(context)
        if (context.deleteSharedPreferences("navigation")) {
            migrations.edit().putBoolean("removedNavigationV1", true).apply()
        }
    } catch (_: Exception) {
        // Storage or Keystore may be temporarily unavailable. Retry on the next launch.
    }
}

/** Call on a worker thread. Only an absent file means no credential was saved. */
internal class ProtectedKey @JvmOverloads constructor(
    private val alias: String,
    private val fileName: String,
    private val lengths: IntRange = 39..39,
    private val valid: (String) -> Boolean = syntax::matches
) {
    companion object {
        private const val STORE = "AndroidKeyStore"
        private const val IV_BYTES = 12
        private const val TAG_BITS = 128
        val syntax = Regex("^AIza[A-Za-z0-9_-]{35}$")
    }

    fun exists(context: Context) = Files.exists(context.noBackupFilesDir.toPath().resolve(fileName))

    private fun store() = KeyStore.getInstance(STORE).apply { load(null) }

    private fun secret(create: Boolean): SecretKey {
        val existing = store().getKey(alias, null)
        if (existing != null) return existing as SecretKey
        check(create) { "Key storage unavailable" }
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val spec = KeyGenParameterSpec.Builder(alias, purposes)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
            init(spec)
            generateKey()
        }
    }

    @Synchronized
    fun read(context: Context): String? {
        val file = context.noBackupFilesDir.toPath().resolve(fileName)
        val channel = try {
            Files.newByteChannel(file)
        } catch (_: NoSuchFileException) {
            return null
        }
        val iv = ByteArray(IV_BYTES)
        // The Routes key keeps its IV + 39 bytes + GCM tag format.
        // Bound provider-specific lengths before allocating or decrypting.
        val encrypted = DataInputStream(Channels.newInputStream(channel)).use { input ->
            val length = channel.size() - IV_BYTES - TAG_BITS / 8
            check(length in lengths.first.toLong()..lengths.last.toLong()) { "Invalid key storage" }
            val payload = ByteArray(length.toInt() + TAG_BITS / 8)
            input.readFully(iv)
            input.readFully(payload)
            check(input.read() == -1) { "Invalid key storage" }
            payload
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secret(false), GCMParameterSpec(TAG_BITS, iv))
        val bytes = cipher.doFinal(encrypted)
        return try {
            String(bytes, Charsets.US_ASCII).also {
                check(valid(it)) { "Invalid stored key" }
            }
        } finally {
            bytes.fill(0)
        }
    }

    @Synchronized
    fun save(context: Context, key: String) {
        require(key.length in lengths && valid(key)) { "Invalid key format" }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        // Android Keystore generates a fresh IV for each encryption.
        cipher.init(Cipher.ENCRYPT_MODE, secret(true))
        val iv = cipher.iv
        val bytes = key.toByteArray(Charsets.US_ASCII)
        val encrypted = try {
            cipher.doFinal(bytes)
        } finally {
            bytes.fill(0)
        }
        check(iv.size == IV_BYTES && encrypted.size == key.length + TAG_BITS / 8)
        val dir = context.noBackupFilesDir.toPath()
        val pending = dir.resolve("$fileName.new")
        try {
            FileOutputStream(pending.toFile()).use {
                it.write(iv)
                it.write(encrypted)
                it.fd.sync()
            }
            // Same directory, no non-atomic fallback or delete-before-rename.
            Files.move(pending, dir.resolve(fileName), StandardCopyOption.ATOMIC_MOVE,
                StandardCopyOption.REPLACE_EXISTING)
        } finally {
            Files.deleteIfExists(pending)
        }
    }

    @Synchronized
    fun clear(context: Context) {
        val dir = context.noBackupFilesDir.toPath()
        Files.deleteIfExists(dir.resolve("$fileName.new"))
        Files.deleteIfExists(dir.resolve(fileName))
        val ks = store()
        if (ks.containsAlias(alias)) ks.deleteEntry(alias)
    }
}
