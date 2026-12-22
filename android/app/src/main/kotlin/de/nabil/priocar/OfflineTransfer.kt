package de.nabil.priocar

import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.concurrent.TimeUnit

/** Resumable, identity-encoded HTTPS transfer. Publish only verified files.
 * A strong validator ties every partial file to exactly one server revision. */
internal object OfflineTransfer {
    private val client = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS).readTimeout(25, TimeUnit.SECONDS)
        .followSslRedirects(false).build()

    fun fetch(url: String, dest: File, maxSize: Long, unavailable: String, verify: (File) -> Unit,
              progress: (Long, Long) -> Unit) {
        val dir = checkNotNull(dest.parentFile)
        val segment = dest.nameWithoutExtension
        dir.mkdirs()
        val part = File(dir, "$segment.part")
        val tag = File(dir, "$segment.tag")
        val stamp = File(dir, "$segment.installed")
        val date = File(dir, "$segment.date")
        val pendingDate = File(dir, "$segment.pending")
        val resumeTag = tag.takeIf { it.isFile }?.readText()?.takeIf { it.startsWith('"') }
        val offset = if (resumeTag != null) part.length() else 0L
        val request = Request.Builder().url(url)
            .header("User-Agent", "PrioCar/2.11.0 (Android; github.com/nabil-2/priocar-app)")
            .header("Accept-Encoding", "identity")
        if (offset > 0) {
            request.header("Range", "bytes=$offset-").header("If-Range", resumeTag!!)
        } else if (dest.isFile && stamp.isFile) {
            request.header("If-None-Match", stamp.readText())
        }
        client.newCall(request.build()).execute().use { response ->
            when (response.code) {
                304 -> if (dest.isFile) {
                    dest.setLastModified(System.currentTimeMillis())
                    progress(dest.length(), dest.length())
                    return
                } else throw IOException()
                404 -> throw IllegalArgumentException(unavailable)
                416 -> {
                    // Interrupted after the final byte, or a smaller upstream release.
                    if (offset > 0 && response.header("Content-Range") == "bytes */$offset" &&
                        response.header("ETag") == resumeTag) {
                        verify(part)
                        progress(offset, offset)
                        replace(part, dest, tag, stamp, date, pendingDate)
                        return
                    }
                    part.delete()
                    tag.delete()
                    throw IOException()
                }
                200, 206 -> Unit
                else -> throw IOException()
            }
            val body = response.body ?: throw IOException()
            val resume = response.code == 206
            val start = if (resume) offset else 0L
            val total = body.contentLength() + start
            val etag = response.header("ETag")
            if (body.contentLength() <= 0 || total !in 200L..maxSize) throw IOException()
            if (resume && (offset <= 0 || resumeTag != etag ||
                response.header("Content-Range") != "bytes $start-${total - 1}/$total")) {
                part.delete()
                tag.delete()
                throw IOException()
            }
            if (!resume) {
                if (part.exists() && !part.delete()) throw IOException()
                tag.writeText(etag.orEmpty())
                pendingDate.delete()
                response.headers.getDate("Last-Modified")?.let {
                    pendingDate.writeText(it.toInstant().atZone(java.time.ZoneOffset.UTC).toLocalDate().toString())
                }
            }
            if (dir.usableSpace < total - start + 24_000_000L)
                throw IllegalArgumentException("Zu wenig Speicher. Bitte Platz schaffen und fortsetzen.")
            var written = start
            progress(written, total)
            FileOutputStream(part, resume).use { output ->
                val buffer = ByteArray(64 * 1024)
                val input = body.byteStream()
                var reported = written
                while (true) {
                    val n = input.read(buffer)
                    if (n < 0) break
                    output.write(buffer, 0, n)
                    written += n
                    if (written - reported >= 256 * 1024) {
                        reported = written
                        progress(written, total)
                    }
                }
                output.fd.sync()
            }
            if (written != total) throw IOException()
            progress(total, total)
            verify(part)
            progress(total, total)
            replace(part, dest, tag, stamp, date, pendingDate)
        }
    }

    private fun replace(part: File, dest: File, tag: File, stamp: File, date: File, pendingDate: File) {
        stamp.delete()
        date.delete()
        Files.move(part.toPath(), dest.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        if (pendingDate.isFile) pendingDate.renameTo(date)
        if (tag.length() > 0) tag.renameTo(stamp) else tag.delete()
    }
}
