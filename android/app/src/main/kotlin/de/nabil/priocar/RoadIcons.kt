package de.nabil.priocar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.graphics.Typeface
import kotlin.math.roundToInt

/** A steady flash symbol, aligned to the top right of a camera or radar. */
internal fun Canvas.cameraFlash(cx: Float, cy: Float, height: Float, color: Int, edge: Int) {
    save()
    translate(cx, cy)
    scale(height / 20f, height / 20f)
    val flash = Path().apply {
        moveTo(-1f, -10f)
        lineTo(6.7f, -10f)
        lineTo(1.4f, -2.6f)
        lineTo(7f, -2.6f)
        lineTo(-4.4f, 10f)
        lineTo(-1.6f, .8f)
        lineTo(-7f, .8f)
        close()
    }
    val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        this.color = edge
        strokeJoin = Paint.Join.ROUND
        strokeWidth = 3.8f
        style = Paint.Style.FILL_AND_STROKE
    }
    drawPath(flash, pen)
    pen.color = color
    pen.style = Paint.Style.FILL
    drawPath(flash, pen)
    restore()
}

/** Screen-facing artwork shared by the phone, review drives and Android Auto. */
class RoadIcons(context: Context) {
    private val scale = context.resources.displayMetrics.density
    private val dpi = context.resources.displayMetrics.densityDpi
    private val cache = mutableMapOf<String, Bitmap>()
    private val ink = 0xff161b29.toInt()
    private val blue = 0xff136aff.toInt()

    @Synchronized
    fun get(icon: String): Bitmap = cache.getOrPut(icon) {
        val dp = when (icon) {
            "car", "goal" -> 48
            "home", "work" -> 36
            "dot" -> 34
            "camera", "mobile" -> 34
            "active", "activeMobile" -> 42
            else -> 42
        }
        val size = (dp * scale).roundToInt().coerceAtLeast(1)
        val image = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        image.density = dpi
        val canvas = Canvas(image)
        // Place pins touch (24,48). Other icons pivot around (24,24).
        canvas.scale(size / 48f, size / 48f)
        when (icon) {
            "car" -> pointer(canvas)
            "dot" -> location(canvas)
            "goal", "home", "work" -> place(canvas, icon)
            "camera", "mobile", "active", "activeMobile" -> warning(
                canvas,
                mobile = icon == "mobile" || icon == "activeMobile",
                active = icon == "active" || icon == "activeMobile"
            )
            else -> if (icon.isStopIcon()) place(canvas, icon) else signal(canvas, icon)
        }
        image
    }

    private fun fill(argb: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = argb }

    private fun gradient(top: Int, bottom: Int) = fill(top).apply {
        shader = LinearGradient(24f, 4f, 24f, 42f, top, bottom, Shader.TileMode.CLAMP)
    }

    private fun stroke(argb: Int, width: Float) = fill(argb).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        strokeWidth = width
    }

    private fun rim() = fill(Color.WHITE).apply {
        setShadowLayer(2.1f, 0f, 1.2f, 0x68141d33)
    }

    private fun location(c: Canvas) {
        c.drawCircle(24f, 24f, 23f, fill(0x30136aff))
        c.drawCircle(24f, 24f, 15f, rim())
        c.drawCircle(24f, 24f, 11.6f, gradient(0xff46baff.toInt(), 0xff0348ef.toInt()))
    }

    private fun pointer(c: Canvas) {
        val arrow = Path().apply {
            moveTo(22.5f, 5.7f)
            quadTo(24f, 2.6f, 25.5f, 5.7f)
            lineTo(40.9f, 38.8f)
            quadTo(42.4f, 42.2f, 39.1f, 40.7f)
            lineTo(24f, 33.6f)
            lineTo(8.9f, 40.7f)
            quadTo(5.6f, 42.2f, 7.1f, 38.8f)
            close()
        }
        c.drawPath(arrow, rim().apply {
            style = Paint.Style.FILL_AND_STROKE
            strokeJoin = Paint.Join.ROUND
            strokeWidth = 4.8f
        })
        c.drawPath(arrow, gradient(0xff50c8ff.toInt(), blue))
        c.save()
        c.clipPath(arrow)
        // The two facets share a ridge along the direction of travel.
        c.drawPath(Path().apply {
            moveTo(24f, 3f)
            lineTo(43f, 42f)
            lineTo(24f, 27.5f)
            close()
        }, gradient(0xff2598ff.toInt(), 0xff063dca.toInt()))
        c.drawPath(Path().apply {
            moveTo(5f, 42f)
            lineTo(24f, 27.5f)
            lineTo(43f, 42f)
            lineTo(24f, 36f)
            close()
        }, fill(0xff083bb2.toInt()))
        c.restore()
    }

    private fun place(c: Canvas, icon: String) {
        // A circular crown and centre at every density. Only the lower half
        // tapers, ending exactly at the SDK's bottom-centre anchor (24, 48).
        val pin = Path().apply {
            addArc(7.5f, 2f, 40.5f, 35f, 180f, 180f)
            cubicTo(40.5f, 29.7f, 28.5f, 36f, 24.9f, 47.15f)
            quadTo(24.6f, 48f, 24f, 48f)
            quadTo(23.4f, 48f, 23.1f, 47.15f)
            cubicTo(19.5f, 36f, 7.5f, 29.7f, 7.5f, 18.5f)
            close()
        }
        val face = when (icon) {
            "goal" -> 0xffea4335.toInt()
            "home", "work" -> 0xff495575.toInt()
            else -> 0xff1555ce.toInt()
        }
        if (icon != "goal") c.drawPath(pin, stroke(Color.WHITE, 3f))
        c.drawPath(pin, fill(face).apply {
            setShadowLayer(1.7f, 0f, .8f, 0x50201419)
        })
        when (icon) {
            "goal" -> c.drawCircle(24f, 18.5f, 6.1f, fill(0xffa50e0e.toInt()))
            "home" -> c.drawPath(Path().apply {
                moveTo(13.5f, 18f)
                lineTo(24f, 9.5f)
                lineTo(34.5f, 18f)
                lineTo(32f, 18f)
                lineTo(32f, 27f)
                lineTo(26.5f, 27f)
                lineTo(26.5f, 20f)
                lineTo(21.5f, 20f)
                lineTo(21.5f, 27f)
                lineTo(16f, 27f)
                lineTo(16f, 18f)
                close()
            }, fill(Color.WHITE))
            "work" -> {
                c.drawRoundRect(20f, 10.5f, 28f, 16f, 1.5f, 1.5f, stroke(Color.WHITE, 2.4f))
                c.drawRoundRect(13.5f, 13.5f, 34.5f, 26.5f, 2.5f, 2.5f, fill(Color.WHITE))
                c.drawRect(13.5f, 18.5f, 34.5f, 20.5f, fill(face))
                c.drawRoundRect(22f, 18f, 26f, 22f, .8f, .8f, fill(Color.WHITE))
            }
            else -> {
                val digit = fill(Color.WHITE).apply {
                    typeface = Typeface.create("sans-serif", Typeface.BOLD)
                    textSize = 23f
                    textAlign = Paint.Align.CENTER
                }
                c.drawText(icon.last().toString(), 24f, 18.5f - (digit.ascent() + digit.descent()) / 2f, digit)
            }
        }
    }

    private fun warning(c: Canvas, mobile: Boolean, active: Boolean) {
        // Ink on amber for the closest match, amber on ink for context.
        val accent = if (mobile) 0xffff9148.toInt() else 0xffffbf3e.toInt()
        val face = if (active) {
            gradient(if (mobile) 0xffffb16b.toInt() else 0xffffdb71.toInt(), accent)
        } else {
            gradient(0xff303949.toInt(), ink)
        }
        val glyph = if (active) ink else accent
        c.drawRoundRect(3f, 3f, 45f, 45f, 13f, 13f, rim())
        c.drawRoundRect(5.5f, 5.5f, 42.5f, 42.5f, 10.5f, 10.5f, face)
        c.save()
        c.translate(-2f, 1.8f)
        if (mobile) {
            // Radar sweep. Distinct from a camera even without the orange tint.
            val sweep = stroke(glyph, 2.9f)
            c.drawArc(11.9f, 11.9f, 36.1f, 36.1f, -23f, 306f, false, sweep)
            c.drawArc(17.4f, 17.4f, 30.6f, 30.6f, -10f, 280f, false, stroke(glyph, 2.4f))
            c.drawLine(24f, 24f, 33.3f, 14.7f, sweep)
            c.drawCircle(24f, 24f, 3f, fill(glyph))
            c.drawCircle(30.5f, 29.5f, 2.1f, fill(glyph))
        } else {
            val body = fill(glyph)
            c.drawRoundRect(11.5f, 16.3f, 36.5f, 33.8f, 4.2f, 4.2f, body)
            c.drawPath(Path().apply {
                moveTo(16.2f, 17f)
                lineTo(18.9f, 13.4f)
                quadTo(19.4f, 12.7f, 20.6f, 12.7f)
                lineTo(27.4f, 12.7f)
                quadTo(28.6f, 12.7f, 29.1f, 13.4f)
                lineTo(31.8f, 17f)
                close()
            }, body)
            c.drawCircle(24f, 24.6f, 6.4f, face)
            c.drawCircle(24f, 24.6f, 3.9f, body)
        }
        c.restore()
        // Clear edge contrast even when the nearby marker inverts its colours.
        c.cameraFlash(37.4f, 12.3f, 18.5f, 0xffffe566.toInt(), ink)
    }

    private fun signal(c: Canvas, phase: String) {
        c.drawRoundRect(12.8f, 2f, 35.2f, 46f, 9.4f, 9.4f, rim())
        c.drawRoundRect(14.9f, 4.1f, 33.1f, 43.9f, 7.3f, 7.3f,
            gradient(0xff242b3a.toInt(), 0xff0d121c.toInt()))
        val off = fill(0xff4a5361.toInt())
        fun lamp(y: Float, color: Int, lit: Boolean) {
            if (!lit) {
                c.drawCircle(24f, y, 4.3f, off)
                return
            }
            c.drawCircle(24f, y, 8.6f, fill(color).apply {
                shader = RadialGradient(24f, y, 8.6f, color, color and 0xffffff, Shader.TileMode.CLAMP)
            })
            c.drawCircle(24f, y, 5.5f, fill(color))
            c.drawCircle(24f, y, 5f, stroke(0x66ffffff, 1f))
        }
        lamp(12.1f, 0xffff394b.toInt(), phase == "red" || phase == "prepare")
        lamp(24f, 0xffffbd25.toInt(), phase == "amber" || phase == "prepare")
        lamp(35.9f, 0xff16ed92.toInt(), phase == "green")
    }
}
