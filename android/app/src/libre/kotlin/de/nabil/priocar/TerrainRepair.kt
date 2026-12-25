package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.ByteArrayOutputStream
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Hamburg's Terrarium raster has a narrow trough at 10° E. Around Speersort
 * it drops from 23 m to 13 m and back within a few pixels. The same
 * fractional loss repeats down the sheet, including above unrelated roads.
 * Fix the height samples before either the SDK hillshade or our mesh reads
 * them. Never smooth ordinary slopes, invalid pixels or a revised dataset.
 */
internal object TerrainRepair {
    const val VERSION = "priocar_dem=2"
    private const val SIDE = 256
    private val path = Regex("""(14|15)/(\d+)/(\d+)\.png""")

    fun correct(url: String, data: ByteArray): ByteArray {
        if (data.size !in 32..393216 || !url.startsWith(TerrainStyle.BASE)) return data
        val match = path.matchEntire(url.removePrefix(TerrainStyle.BASE).substringBefore('?')) ?: return data
        val zoom = match.groupValues[1].toIntOrNull() ?: return data
        val x = match.groupValues[2].toIntOrNull() ?: return data
        val y = match.groupValues[3].toIntOrNull() ?: return data
        val left: Int
        val right: Int
        when {
            zoom == 15 && x == 17294 && y in 10558..10621 -> { left = 53; right = 58 }
            zoom == 14 && x == 8647 && y in 5279..5310 -> { left = 26; right = 29 }
            else -> return data
        }
        val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, opts)
        if (opts.outWidth != SIDE || opts.outHeight != SIDE || opts.outMimeType != "image/png") return data
        opts.inJustDecodeBounds = false
        opts.inScaled = false
        opts.inMutable = true
        opts.inPreferredConfig = Bitmap.Config.ARGB_8888
        val image = BitmapFactory.decodeByteArray(data, 0, data.size, opts) ?: return data
        try {
            val width = right - left + 1
            val strip = IntArray(width * SIDE)
            image.getPixels(strip, 0, width, left, 0, width, SIDE)
            if (!repair(strip, width)) return data
            image.setPixels(strip, 0, width, left, 0, width, SIDE)
            val result = ByteArrayOutputStream(data.size)
            return if (image.compress(Bitmap.CompressFormat.PNG, 100, result)) result.toByteArray() else data
        } finally {
            image.recycle()
        }
    }

    private fun repair(strip: IntArray, width: Int): Boolean {
        fun height(i: Int) = (strip[i] and 0xffffff) - 0x800000
        val ratios = if (width == 6) doubleArrayOf(.83, .58, .67, .92) else doubleArrayOf(.68, .82)
        val matching = BooleanArray(SIDE)
        var evidence = 0
        for (row in 0 until SIDE) {
            val start = row * width
            if ((0 until width).any { strip[start + it] ushr 24 != 255 }) continue
            val west = height(start)
            val east = height(start + width - 1)
            if (abs(west - east) > max(2 * 256, abs(west + east) / 8)) continue
            val fits = ratios.indices.all { j ->
                val expected = west + (east - west) * (j + 1.0) / (width - 1)
                abs(height(start + j + 1) - expected * ratios[j]) <= max(96.0, abs(expected) * .10)
            }
            if (fits) {
                matching[row] = true
                if (abs(west + east) > 4 * 256) evidence++
            }
        }
        // A single real dip is not a sheet seam.
        if (evidence < 20) return false
        for (row in 0 until SIDE) if (matching[row]) {
            val start = row * width
            val west = height(start)
            val east = height(start + width - 1)
            for (j in 1 until width - 1) {
                val value = west + ((east - west) * j.toDouble() / (width - 1)).roundToInt()
                strip[start + j] = 0xff000000.toInt() or (0x800000 + value)
            }
        }
        return true
    }
}
