package de.nabil.priocar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import kotlin.math.roundToInt

/** Centre-anchored marker artwork shared by both native map renderers. */
class RoadIcons(context: Context) {
    private val scale = context.resources.displayMetrics.density
    private val dpi = context.resources.displayMetrics.densityDpi
    private val cache = mutableMapOf<String, Bitmap>()
    private val ink = 0xff132739.toInt()
    private val azure = 0xff147aff.toInt()
    private val gold = 0xffffc84b.toInt()
    private val orange = 0xffff9140.toInt()

    @Synchronized
    fun get(icon: String): Bitmap = cache.getOrPut(icon) {
        val dp = when (icon) {
            "car" -> 48
            "dot" -> 30
            "goal" -> 38
            "camera", "mobile" -> 34
            "active", "activeMobile" -> 42
            else -> 40
        }
        val size = (dp * scale).roundToInt().coerceAtLeast(1)
        val image = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        image.density = dpi
        val canvas = Canvas(image)
        // Every glyph uses the same 48-unit square and rotates about (24, 24).
        canvas.scale(size / 48f, size / 48f)
        when (icon) {
            "car" -> pointer(canvas)
            "dot" -> {
                canvas.drawCircle(24f, 24f, 23f, fill(0x33147aff))
                canvas.drawCircle(24f, 24f, 16f, whiteBase())
                canvas.drawCircle(24f, 24f, 12.5f, fill(azure))
            }
            "goal" -> flag(canvas)
            "camera", "mobile", "active", "activeMobile" -> warning(
                canvas,
                mobile = icon == "mobile" || icon == "activeMobile",
                active = icon == "active" || icon == "activeMobile"
            )
            else -> signal(canvas, icon)
        }
        image
    }

    private fun fill(argb: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = argb
    }

    private fun stroke(argb: Int, width: Float) = fill(argb).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        strokeWidth = width
    }

    private fun whiteBase() = fill(Color.WHITE).apply {
        setShadowLayer(1.7f, 0f, 1.1f, 0x6606233e)
    }

    private fun pointer(c: Canvas) {
        val arrow = Path().apply {
            moveTo(23.05f, 5.7f)
            quadTo(24f, 3.65f, 24.95f, 5.7f)
            lineTo(40.6f, 39.9f)
            quadTo(41.55f, 42.1f, 39.3f, 41.1f)
            lineTo(24f, 34.25f)
            lineTo(8.7f, 41.1f)
            quadTo(6.45f, 42.1f, 7.4f, 39.9f)
            close()
        }
        c.drawPath(arrow, whiteBase().apply {
            style = Paint.Style.FILL_AND_STROKE
            strokeJoin = Paint.Join.ROUND
            strokeWidth = 4.7f
        })
        c.drawPath(arrow, fill(azure).apply {
            shader = LinearGradient(
                24f, 5f, 24f, 40f, 0xff2eabff.toInt(), 0xff0762f4.toInt(), Shader.TileMode.CLAMP
            )
        })
        // A faint ridge and a deeper blue folded tail keep the point readable
        // against the blue route, including when the marker is rotated.
        c.drawPath(Path().apply {
            moveTo(24f, 5.5f)
            lineTo(40.2f, 39.9f)
            lineTo(24f, 28.5f)
            close()
        }, fill(0x241038c4))
        c.drawPath(Path().apply {
            moveTo(24f, 28.5f)
            lineTo(40.45f, 40.55f)
            lineTo(24f, 34.25f)
            lineTo(7.55f, 40.55f)
            close()
        }, fill(0xff064acb.toInt()))
    }

    private fun badge(c: Canvas, color: Int) {
        c.drawCircle(24f, 24f, 21f, whiteBase())
        c.drawCircle(24f, 24f, 18.6f, fill(color))
    }

    private fun flag(c: Canvas) {
        badge(c, 0xffe73742.toInt())
        c.drawLine(16.8f, 13.5f, 16.8f, 35f, stroke(Color.WHITE, 2.8f))
        c.drawPath(Path().apply {
            moveTo(17f, 14f)
            cubicTo(24f, 10.1f, 26f, 18.5f, 34f, 14.5f)
            lineTo(34f, 26f)
            cubicTo(26f, 30f, 24f, 21.6f, 17f, 25.5f)
            close()
        }, fill(Color.WHITE))
    }

    private fun warning(c: Canvas, mobile: Boolean, active: Boolean) {
        val accent = if (mobile) orange else gold
        badge(c, ink)
        if (active) c.drawCircle(24f, 24f, 17.2f, stroke(accent, 2.6f))
        if (mobile) {
            // Radar sweep with a small off-axis return.
            val sweep = stroke(accent, 2.3f)
            c.drawArc(12f, 12f, 36f, 36f, -90f, 48f, true, fill(0x62ff913a))
            c.drawCircle(24f, 24f, 12f, sweep)
            c.drawCircle(24f, 24f, 6.3f, stroke(accent, 1.7f))
            c.drawLine(24f, 24f, 32.9f, 16f, sweep)
            c.drawCircle(24f, 24f, 2.2f, fill(accent))
            c.drawCircle(18.6f, 28f, 2.4f, fill(Color.WHITE))
        } else {
            val body = fill(accent)
            c.drawRoundRect(12.1f, 16.4f, 35.9f, 33.2f, 3.5f, 3.5f, body)
            c.drawRoundRect(18.5f, 13.3f, 29.5f, 21f, 2f, 2f, body)
            c.drawCircle(24f, 24.5f, 6.25f, fill(ink))
            c.drawCircle(24f, 24.5f, 3.45f, body)
            c.drawCircle(32.4f, 20f, 1.25f, fill(ink))
        }
    }

    private fun signal(c: Canvas, phase: String) {
        c.drawRoundRect(13.6f, 2.5f, 34.4f, 45.5f, 8.6f, 8.6f, whiteBase())
        c.drawRoundRect(15.7f, 4.6f, 32.3f, 43.4f, 6.5f, 6.5f, fill(ink))
        val off = fill(0xff455867.toInt())
        fun lamp(y: Float, color: Int, lit: Boolean) {
            if (lit) {
                c.drawCircle(24f, y, 5.35f, fill(color))
                c.drawCircle(22.55f, y - 1.6f, 1.45f, fill(0x66ffffff))
            } else {
                c.drawCircle(24f, y, 4.35f, off)
            }
        }
        lamp(12f, 0xffff4949.toInt(), phase == "red" || phase == "prepare")
        lamp(24f, 0xffffbd25.toInt(), phase == "amber" || phase == "prepare")
        lamp(36f, 0xff28ee91.toInt(), phase == "green")
    }
}
