package de.nabil.priocar

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.DataInputStream
import java.io.FileOutputStream
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.StandardCopyOption
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Call on a worker thread. Only an absent file means no credential was saved. */
object NavigationKey {
    private const val STORE = "AndroidKeyStore"
    private const val ALIAS = "de.nabil.priocar.navigation.v1"
    private const val FILE = "navigation-key.v1"
    private const val IV_BYTES = 12
    private const val TAG_BITS = 128
    private const val KEY_BYTES = 39
    private val syntax = Regex("^AIza[A-Za-z0-9_-]{35}$")

    private fun store() = KeyStore.getInstance(STORE).apply { load(null) }

    private fun secret(create: Boolean): SecretKey {
        val existing = store().getKey(ALIAS, null)
        if (existing != null) return existing as SecretKey
        check(create) { "Navigation key storage unavailable" }
        val purposes = KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        val spec = KeyGenParameterSpec.Builder(ALIAS, purposes)
            .setKeySize(256)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
            init(spec)
            generateKey()
        }
    }

    @JvmStatic
    @Synchronized
    fun read(context: Context): String? {
        val file = context.noBackupFilesDir.toPath().resolve(FILE)
        val stream = try {
            Files.newInputStream(file)
        } catch (_: NoSuchFileException) {
            return null
        }
        val iv = ByteArray(IV_BYTES)
        val encrypted = ByteArray(KEY_BYTES + TAG_BITS / 8)
        DataInputStream(stream).use {
            it.readFully(iv)
            it.readFully(encrypted)
            check(it.read() == -1) { "Invalid navigation key storage" }
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secret(false), GCMParameterSpec(TAG_BITS, iv))
        val bytes = cipher.doFinal(encrypted)
        return try {
            String(bytes, Charsets.US_ASCII).also {
                check(syntax.matches(it)) { "Invalid stored navigation key" }
            }
        } finally {
            bytes.fill(0)
        }
    }

    @JvmStatic
    @Synchronized
    fun save(context: Context, key: String) {
        require(syntax.matches(key)) { "Invalid navigation key format" }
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
        check(iv.size == IV_BYTES && encrypted.size == KEY_BYTES + TAG_BITS / 8)
        val dir = context.noBackupFilesDir.toPath()
        val pending = dir.resolve("$FILE.new")
        try {
            FileOutputStream(pending.toFile()).use {
                it.write(iv)
                it.write(encrypted)
                it.fd.sync()
            }
            // Same directory, no non-atomic fallback or delete-before-rename.
            Files.move(pending, dir.resolve(FILE), StandardCopyOption.ATOMIC_MOVE,
                StandardCopyOption.REPLACE_EXISTING)
        } finally {
            Files.deleteIfExists(pending)
        }
    }

    @JvmStatic
    @Synchronized
    fun clear(context: Context) {
        val dir = context.noBackupFilesDir.toPath()
        Files.deleteIfExists(dir.resolve("$FILE.new"))
        Files.deleteIfExists(dir.resolve(FILE))
        val ks = store()
        if (ks.containsAlias(ALIAS)) ks.deleteEntry(ALIAS)
    }
}
