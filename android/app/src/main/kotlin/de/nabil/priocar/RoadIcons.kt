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

/** One vector drawing for the map pins, media artwork and projected badge. */
private object CameraMarker {
    private const val ROOT_THREE = 1.7320508f

    // Insetting an equilateral triangle by d shortens its altitude by 3d.
    // Soften the upper corners only. The lower vertex stays exactly at (24,48).
    private fun triangle(inset: Float, trim: Float) = Path().apply {
        val half = 22.5f - ROOT_THREE * inset
        val tip = 48f - 2f * inset
        val top = tip - ROOT_THREE * half
        val left = 24f - half
        val right = 24f + half
        moveTo(24f, tip)
        lineTo(left + trim, top + ROOT_THREE * trim)
        quadTo(left, top, left + 2f * trim, top)
        lineTo(right - 2f * trim, top)
        quadTo(right, top, right - trim, top + ROOT_THREE * trim)
        close()
    }

    private val outline = triangle(0f, 1.9f)
    private val face = triangle(1.76f, .93f)
    private val sparkle = Path().apply {
        moveTo(39.5f, 2.2f)
        cubicTo(40.4f, 6.95f, 41.7f, 8.3f, 46.1f, 9.3f)
        cubicTo(41.7f, 10.3f, 40.4f, 11.65f, 39.5f, 16.4f)
        cubicTo(38.6f, 11.65f, 37.3f, 10.3f, 32.9f, 9.3f)
        cubicTo(37.3f, 8.3f, 38.6f, 6.95f, 39.5f, 2.2f)
        close()
    }
    private val white = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
    private val rim = Paint(white).apply { setShadowLayer(1.35f, 0f, .55f, 0x5015202e) }

    private class Red(argb: Int) {
        val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = argb }
        val edge = Paint(fill).apply {
            style = Paint.Style.FILL_AND_STROKE
            strokeJoin = Paint.Join.ROUND
            strokeWidth = 3.2f
        }
    }

    private val fixed = Red(0xffe52234.toInt())
    private val temporary = Red(0xfff1372b.toInt())

    fun draw(canvas: Canvas, mobile: Boolean) {
        val red = if (mobile) temporary else fixed
        canvas.drawPath(outline, rim)
        canvas.drawPath(face, red.fill)
        canvas.drawPath(sparkle, red.edge)
        canvas.drawPath(sparkle, white)
    }
}

internal fun Canvas.cameraMarker(left: Float, top: Float, size: Float) {
    save()
    translate(left, top)
    scale(size / 48f, size / 48f)
    CameraMarker.draw(this, mobile = false)
    restore()
}

/** Screen-facing artwork shared by the phone, review drives and Android Auto. */
class RoadIcons(context: Context) {
    private val scale = context.resources.displayMetrics.density
    private val dpi = context.resources.displayMetrics.densityDpi
    private val cache = mutableMapOf<String, Bitmap>()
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
        // Place and camera pins touch (24,48). Other icons pivot around (24,24).
        canvas.scale(size / 48f, size / 48f)
        when (icon) {
            "car" -> pointer(canvas)
            "dot" -> location(canvas)
            "goal", "home", "work" -> place(canvas, icon)
            "camera", "active" -> CameraMarker.draw(canvas, mobile = false)
            "mobile", "activeMobile" -> CameraMarker.draw(canvas, mobile = true)
            else -> if (icon.isStopIcon()) place(canvas, icon) else signal(canvas, icon)
        }
        image
    }

    /** A local label inside the triangle keeps the tip and halo unchanged. */
    fun cameraCount(icon: String, count: Int): Bitmap {
        val image = get(icon).copy(Bitmap.Config.ARGB_8888, true)
        val ink = fill(Color.WHITE).apply {
            typeface = Typeface.DEFAULT_BOLD
            textAlign = Paint.Align.CENTER
            textSize = when { count < 10 -> 17f; count < 100 -> 14f; else -> 11f }
        }
        Canvas(image).apply {
            scale(image.width / 48f, image.height / 48f)
            drawText(count.toString(), 23.8f, 20.25f - (ink.ascent() + ink.descent()) / 2f, ink)
        }
        return image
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
