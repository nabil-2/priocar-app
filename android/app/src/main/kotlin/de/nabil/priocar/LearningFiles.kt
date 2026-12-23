package de.nabil.priocar

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.io.InputStreamReader
import java.nio.charset.CharacterCodingException
import java.time.LocalDate
import java.util.concurrent.Executors

/** Apply the byte limit even to pipes and providers with no reported size. */
internal class LearningDocument(private val limit: Int = 16 * 1024 * 1024) {
    class TooLarge : IOException()

    fun encode(text: String): ByteArray {
        if (text.length > limit) throw TooLarge()
        val bytes = text.encodeToByteArray(throwOnInvalidSequence = true)
        if (bytes.size > limit) throw TooLarge()
        return bytes
    }

    fun read(source: InputStream): String {
        val limited = object : FilterInputStream(source) {
            private var left = limit

            override fun read(bytes: ByteArray, offset: Int, length: Int): Int {
                val count = super.read(bytes, offset, minOf(length, left + 1))
                if (length > 0 && count == 0) throw IOException()
                if (count > left) throw TooLarge()
                if (count > 0) left -= count
                return count
            }

            override fun read(): Int {
                val byte = super.read()
                if (byte >= 0 && left-- <= 0) throw TooLarge()
                return byte
            }
        }
        // A decoder defaults to REPORT. Never replace a damaged junction id.
        return InputStreamReader(limited, Charsets.UTF_8.newDecoder()).readText()
    }
}

/** One user-selected document, no persisted URI permissions or saved JSON in Bundles. */
internal class LearningFiles(activity: Activity, messenger: BinaryMessenger) {
    private companion object {
        const val PICK = 0x4C46
        val worker = Executors.newSingleThreadExecutor()
    }

    private class Request(val result: MethodChannel.Result) {
        var bytes: ByteArray? = null
        var picking = false
    }

    private val channel = MethodChannel(messenger, "priocar/learning-files")
    private val document = LearningDocument()
    private val resolver = activity.applicationContext.contentResolver
    private val main = Handler(Looper.getMainLooper())
    private var host: Activity? = activity
    private var pending: Request? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "write" && call.method != "read") {
                result.notImplemented()
            } else if (pending != null) {
                result.error("busy", "Eine Datei wird bereits verarbeitet.", null)
            } else {
                val request = Request(result)
                pending = request
                if (call.method == "read") pick(request)
                else runIo(request, {
                    document.encode(requireNotNull(call.arguments as? String))
                }) { bytes ->
                    request.bytes = bytes
                    pick(request)
                }
            }
        }
    }

    private fun pick(request: Request) {
        try {
            val activity = checkNotNull(host)
            check(!activity.isFinishing && !activity.isDestroyed)
            val write = request.bytes != null
            val intent = Intent(if (write) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("application/json")
            if (write) intent.putExtra(Intent.EXTRA_TITLE, "PrioCar-Lerndaten-${LocalDate.now()}.json")
            request.picking = true
            activity.startActivityForResult(intent, PICK)
        } catch (_: Exception) {
            fail(request)
        }
    }

    fun onResult(code: Int, status: Int, data: Intent?): Boolean {
        if (code != PICK) return false
        val request = pending?.takeIf { it.picking } ?: return true
        request.picking = false
        if (status == Activity.RESULT_CANCELED) {
            finish(request, null)
            return true
        }
        runIo(request, {
            check(status == Activity.RESULT_OK)
            val uri = requireNotNull(data?.data)
            require(uri.scheme == ContentResolver.SCHEME_CONTENT && !uri.authority.isNullOrEmpty())
            val bytes = request.bytes
            if (bytes == null) {
                checkNotNull(resolver.openInputStream(uri)).use { document.read(it) }
            } else {
                checkNotNull(resolver.openOutputStream(uri, "wt")).use { it.write(bytes) }
                true
            }
        }) { finish(request, it) }
        return true
    }

    private fun <T> runIo(request: Request, action: () -> T, success: (T) -> Unit) {
        worker.execute {
            try {
                val value = action()
                main.post { if (pending === request) success(value) }
            } catch (error: Exception) {
                val code = when (error) {
                    is LearningDocument.TooLarge -> "too_large"
                    is CharacterCodingException -> "invalid_utf8"
                    else -> "file_io"
                }
                main.post { fail(request, code) }
            }
        }
    }

    private fun fail(request: Request, code: String = "file_io") {
        if (pending !== request) return
        pending = null
        request.result.error(code, "Datei konnte nicht verarbeitet werden.", null)
    }

    private fun finish(request: Request, value: Any?) {
        if (pending !== request) return
        pending = null
        request.result.success(value)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        host = null
        pending?.let { finish(it, null) }
    }
}
