package de.nabil.priocar

import android.graphics.*
import android.text.TextPaint
import android.text.TextUtils
import kotlin.math.min
import kotlin.math.roundToInt

/** Forecast at the line. Never use the arrival tint for the measured lamp. */
enum class Arrival(val label: String, val tint: Int, val accent: Int) {
    FITS("Passt voraussichtlich", 0xff103932.toInt(), 0xff6af0bd.toInt()),
    BORDERLINE("Wechsel möglich", 0xff3d321f.toInt(), 0xffffce7a.toInt()),
    STOP("Halt einplanen", 0xff43281f.toInt(), 0xffffa46b.toInt());

    fun symbol(canvas: Canvas, x: Float, y: Float, radius: Float) {
        val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = accent
            strokeWidth = radius * .32f
            strokeCap = Paint.Cap.ROUND
        }
        fun line(x1: Float, y1: Float, x2: Float, y2: Float) =
            canvas.drawLine(x + x1 * radius, y + y1 * radius, x + x2 * radius, y + y2 * radius, pen)
        when (this) {
            FITS -> {
                line(-.83f, -.02f, -.25f, .56f)
                line(-.25f, .56f, .83f, -.56f)
            }
            BORDERLINE -> {
                line(-.85f, -.38f, .85f, -.38f)
                line(.85f, -.38f, .45f, -.78f)
                line(.85f, .38f, -.85f, .38f)
                line(-.85f, .38f, -.45f, .78f)
            }
            STOP -> {
                line(-.37f, -.62f, -.37f, .62f)
                line(.37f, -.62f, .37f, .62f)
            }
        }
    }
}

/** A complete, immutable frame. An absent value clears the preceding value. */
data class PanelFrame(
    val signal: String? = null,
    val seconds: Int? = null,
    val bound: String? = null,
    val speed: Int? = null,
    val metres: Int? = null,
    val street: String? = null,
    val direction: Double? = null,
    val uncertain: Boolean = false,
    val queueMetres: Int? = null,
    val arrival: Arrival? = null
) {
    companion object {
        fun read(data: Map<*, *>): PanelFrame {
            val signal = data["signal"] as? String
            val bound = when (signal) {
                "red" -> "max"
                "green" -> "min"
                else -> null
            }
            val queue = (data["queueMetres"] as? Number)?.toDouble()
                ?.takeIf { it in 1.0..250.0 }?.roundToInt()
            val arrival = if (bound == null || queue != null) null else when (data["arrival"]) {
                "fits" -> Arrival.FITS
                "borderline" -> Arrival.BORDERLINE
                "stop" -> Arrival.STOP
                else -> null
            }
            val seconds = (data["seconds"] as? Number)?.toInt()
                ?.takeIf { queue == null && bound != null && it in 1..160 }
            val speed = (data["kmh"] as? Number)?.toInt()?.takeIf {
                seconds != null && data["bound"] == bound && it in 1..100
            }
            val metres = (data["metres"] as? Number)?.toInt()?.takeIf { it in 0..1800 }
            val street = (data["street"] as? String)?.trim()?.take(140)?.takeIf { metres != null && it.isNotBlank() }
            val direction = (data["direction"] as? Number)?.toDouble()?.takeIf {
                metres != null && it.isFinite() && it >= 0 && it < 360
            }
            val uncertain = seconds != null && data["uncertain"] == true
            return PanelFrame(signal, seconds, bound, speed, metres, street, direction, uncertain, queue, arrival)
        }
    }

    val target get() = when (signal) {
        "red" -> "Grün"
        "green" -> "Rot"
        else -> null
    }
    val compass get() = direction?.let {
        listOf("N", "NO", "O", "SO", "S", "SW", "W", "NW")[(it / 45).roundToInt() % 8]
    }
    private val qualifier get() = if (uncertain) "ca. " else ""
    val timer get() = if (seconds == null) "–" else "$qualifier$seconds s"
    val velocity get() = if (speed == null) "–" else "$qualifier$speed km/h"
    val phase get() = when (signal) {
        "red" -> "Rot"
        "green" -> "Grün"
        "amber" -> "Gelb"
        "prepare" -> "Rot-Gelb"
        else -> null
    }
    val title get() = when {
        queueMetres != null -> listOfNotNull(phase, "$queueMetres m", "Stockender Verkehr").joinToString(" · ")
        seconds != null && target != null -> "$target in $timer  ·  " +
            (if (speed == null) "–" else "$bound. $velocity")
        signal == "red" -> "Ampel rot"
        signal == "green" -> "Ampel grün"
        signal == "amber" || signal == "prepare" -> "Signal wechselt"
        metres != null -> "Kamera voraus"
        else -> "Fahrtanzeige aktiv"
    }
    val detail get() = metres?.let {
        listOfNotNull("$it m", street, compass?.let { c -> "Richtung $c" }).joinToString(" · ")
    } ?: arrival?.label.orEmpty()

    // Keep the warning distance visible without an unbounded street name
    // in the collapsed notification. The complete artwork retains it.
    internal val compact: Pair<String, String> get() {
        val camera = metres?.let { "Blitzer · $it m" }
        val lamp = when {
            queueMetres != null ->
                listOfNotNull(phase, "Rückstau $queueMetres m").joinToString(" · ")
            uncertain && seconds != null && target != null && speed != null ->
                "$target in ≈${seconds}s · $bound. ≈${speed}km/h"
            seconds != null && target != null ->
                "$target in $timer" + if (speed == null) "" else " · $bound. $velocity"
            phase != null -> "Ampel $phase"
            else -> null
        }
        return when {
            lamp != null -> lamp to (camera ?: arrival?.label.orEmpty())
            camera != null -> camera to ""
            else -> "Fahrtanzeige aktiv" to "Derzeit keine Hinweise"
        }
    }

    internal val hasHint get() = phase != null || metres != null || queueMetres != null
}

/** Device-pixel rendering at the requested aspect ratio, without scaled bitmap icons. */
object PanelArt {
    private val background = 0xff10151d.toInt()
    private val line = 0xff38475b.toInt()
    private val muted = 0xffbbc8d8.toInt()
    private val green = 0xff6af0bd.toInt()
    private val red = 0xffff827d.toInt()
    private val amber = 0xffffc363.toInt()
    private val bold = Typeface.create("sans-serif-medium", Typeface.BOLD)
    private val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)

    @JvmStatic fun draw(frame: PanelFrame, width: Int, height: Int): Bitmap {
        val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        val w = width.toFloat()
        val h = height.toFloat()
        val unit = min(w / 2, h)
        val margin = unit * .09f
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
        fun text(value: String, x: Float, y: Float, size: Float, color: Int, max: Float,
                 align: Paint.Align = Paint.Align.CENTER, strong: Boolean = true) {
            paint.typeface = if (strong) bold else medium
            paint.textSize = size
            paint.color = color
            paint.style = Paint.Style.FILL
            paint.textAlign = align
            val length = paint.measureText(value)
            if (length > max * .97f) {
                val fit = max * .94f / length
                paint.textSize = size * (if (strong) fit else fit.coerceAtLeast(.76f))
            }
            val clipped = if (strong) value else TextUtils.ellipsize(value, paint, max, TextUtils.TruncateAt.END).toString()
            canvas.drawText(clipped, x, y - (paint.ascent() + paint.descent()) / 2, paint)
        }
        fun divider(x: Float, y: Float, x2: Float, y2: Float) {
            paint.color = line
            paint.strokeWidth = (unit * .006f).coerceAtLeast(1f)
            canvas.drawLine(x, y, x2, y2, paint)
        }
        val hasCamera = frame.metres != null
        val short = w / h > 2.45f
        val top = if (hasCamera) h * (if (short) .60f else .56f) else h
        val radius = unit * .095f
        paint.color = background
        canvas.drawRoundRect(0f, 0f, w, h, radius, radius, paint)
        frame.arrival?.let {
            // Only tint the signal half, leaving the speed and camera unchanged.
            canvas.save()
            canvas.clipRect(0f, 0f, w / 2, top)
            paint.color = it.tint
            canvas.drawRoundRect(0f, 0f, w, h, radius, radius, paint)
            canvas.restore()
            it.symbol(canvas, w * .25f, top * .89f, min(w * .034f, top * .066f))
        }
        val measure = min(top, w * .5f)
        val left = w * .25f
        val right = w * .75f
        val center = top / 2
        val labelY = center - measure * .226f
        val numberY = center + measure * .086f
        val mainSize = measure * .47f
        val small = measure * .14f
        val available = w * .445f
        val color = when (frame.signal) {
            "red" -> red
            "green" -> green
            "prepare", "amber" -> amber
            else -> muted
        }
        if (frame.queueMetres != null) {
            val name = frame.phase?.uppercase() ?: "AMPEL"
            text(name, w / 2 + small / 2, labelY, small, muted, w * .75f)
            if (frame.phase != null) {
                paint.color = color
                canvas.drawCircle(w / 2 - paint.measureText(name) / 2 - small * .34f,
                    labelY, small * .345f, paint)
            }
            text("${frame.queueMetres} m", w / 2, center + measure * .045f,
                measure * .31f, Color.WHITE, w * .8f)
            text("Stockender Verkehr", w / 2, center + measure * .31f, small, muted, w * .87f)
        } else {
            divider(w / 2, center - measure * .32f, w / 2, center + measure * .32f)
            val label = when(frame.signal) {
                "red" -> "BIS GRÜN"
                "green" -> "BIS ROT"
                else -> "AMPEL"
            }
            // The dot shows the measured phase. The label names the *next* phase.
            val lamp = if (frame.signal != null) small * 1.15f else 0f
            text(label, left + lamp/2, labelY, small, muted, available - lamp)
            if (lamp > 0) {
                paint.color = color
                canvas.drawCircle(left - (paint.measureText(label) + lamp) / 2 + small * .34f,
                    labelY, small * .345f, paint)
            }
            val speedLabel = when(frame.bound) {
                "min" -> "MIN. KM/H"
                "max" -> "MAX. KM/H"
                else -> "KM/H"
            }
            text(speedLabel, right, labelY, small, muted, available)
            val prefix = if (frame.uncertain) "≈" else ""
            val numberColor = if (frame.uncertain) amber else Color.WHITE
            if (frame.seconds == null) {
                text("–", left, numberY, mainSize, Color.WHITE, available)
            } else {
                // Reserve the smaller seconds suffix before sizing the number.
                // Neither two nor three-digit countdowns may be ellipsized.
                val digits = "$prefix${frame.seconds}"
                paint.typeface = bold
                paint.textSize = mainSize
                val fitted = mainSize * min(1f, (available * .94f) / (paint.measureText(digits) + mainSize * .36f))
                val suffix = fitted * .36f
                text(digits, left - suffix/2, numberY, fitted, numberColor, available - suffix)
                val end = left + (paint.measureText(digits) - suffix) / 2
                text("s", end + fitted * .055f, numberY + fitted * .145f,
                    fitted * .48f, if (frame.uncertain) amber else muted, suffix, Paint.Align.LEFT)
            }
            val speed = frame.speed?.let { "$prefix$it" }
            text(speed ?: "–", right, numberY, mainSize, if (speed == null) Color.WHITE else numberColor, available)
        }
        if (!hasCamera) return image

        divider(margin, top, w - margin, top)
        val bottom = h - top
        val wide = short && !frame.street.isNullOrEmpty()
        val cameraY = top + bottom * (if (wide || frame.street == null) .5f else .315f)
        val scale = min(bottom, w * .40f)
        val icon = scale * (if (short) .45f else .256f)
        val start = margin * 1.35f
        val marker = icon * 1.16f
        canvas.cameraMarker(start, cameraY - marker * .46f, marker)
        val end = w - start
        var streetEnd = end
        val cameraSize = scale * (if (short) .41f else .28f)
        if (frame.direction != null) {
            val compass = frame.compass!!
            val dirSize = cameraSize * .78f
            text(compass, end, cameraY, dirSize, amber, w*.14f, Paint.Align.RIGHT)
            val x = end - paint.measureText(compass) - dirSize*.81f
            val r = dirSize * .60f
            canvas.save()
            canvas.rotate(frame.direction.toFloat(), x, cameraY)
            val arrow = Path().apply {
                moveTo(x, cameraY-r)
                lineTo(x+.68f*r, cameraY+.80f*r)
                lineTo(x, cameraY+.52f*r)
                lineTo(x-.68f*r, cameraY+.80f*r)
                close()
            }
            canvas.drawPath(arrow,paint)
            canvas.restore()
            streetEnd = x - dirSize
        }
        val distanceX = start + icon * 1.36f
        val maxDistance = if (wide) w*.255f else streetEnd - distanceX
        text("${frame.metres} m", distanceX, cameraY, cameraSize, amber, maxDistance, Paint.Align.LEFT)
        if (!frame.street.isNullOrEmpty()) {
            val x = if (wide) distanceX + paint.measureText("${frame.metres} m") + margin else start
            val y = if (wide) cameraY else top+bottom*.726f
            text(frame.street, x, y, cameraSize*.83f, Color.WHITE,
                (if(wide) streetEnd else end) - x, Paint.Align.LEFT, false)
        }
        return image
    }
}
