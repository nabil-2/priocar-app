package de.nabil.priocar

import android.content.Context
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.view.View

/** A raised signal face. Only the live phase redraws the lenses; the orbit
 * moves the whole panel as a composited layer, independent of tile loading. */
internal class FocusSignal(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private var phase = "unknown"

    init {
        rotationY = -9f
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    fun display(icon: String, centerX: Float, centerY: Float, size: Float) {
        x = centerX - layoutParams.width / 2f
        y = centerY - layoutParams.height / 2f
        scaleX = size / layoutParams.height
        scaleY = scaleX
        visibility = VISIBLE
        if (phase != icon) {
            phase = icon
            invalidate()
        }
    }

    private fun shade(x: Float, y: Float, right: Float, bottom: Float, from: Long, to: Long) {
        paint.color = -1
        paint.shader = LinearGradient(x, y, right, bottom, from.toInt(), to.toInt(), Shader.TileMode.CLAMP)
    }

    private fun color(value: Long) {
        paint.shader = null
        paint.color = value.toInt()
    }

    override fun onDraw(canvas: Canvas) = with(canvas) {
        scale(width / 54f, height / 96f)
        // Rounded metal housing with a visible recessed side and front lip.
        color(0x43031629)
        drawRoundRect(7f, 4f, 51f, 96f, 10f, 10f, paint)
        shade(45f, 2f, 47f, 92f, 0xff8292a2, 0xff101924)
        drawRoundRect(6f, 3f, 50f, 94f, 9f, 9f, paint)
        shade(5f, 2f, 30f, 91f, 0xffe6f4fa, 0xff6c7889)
        drawRoundRect(5f, 1f, 44f, 93f, 9f, 9f, paint)
        shade(8f, 5f, 40f, 75f, 0xff435164, 0xff19212c)
        drawRoundRect(6.6f, 2.6f, 42.4f, 91.4f, 7.5f, 7.5f, paint)
        color(0xff919dad)
        for (x in listOf(11f, 38f)) {
            drawCircle(x, 8f, 1.1f, paint)
            drawCircle(x, 86f, 1.1f, paint)
        }
        lens(this, 20f, if (phase == "red" || phase == "prepare") 0xffff394b else null)
        lens(this, 47f, if (phase == "amber" || phase == "prepare") 0xffffbd25 else null)
        lens(this, 74f, if (phase == "green") 0xff16ed92 else null)
    }

    private fun lens(c: Canvas, cy: Float, lit: Long?) = with(c) {
        save()
        translate(24.5f, cy)
        shade(0f, -12f, 0f, 13f, 0xff0a0e14, 0xff6e7c8e)
        drawCircle(0f, 0f, 12.5f, paint)
        color(0xff05080e)
        drawCircle(0f, 0f, 11.6f, paint)
        val visor = Path().apply {
            moveTo(-13f, 2f)
            cubicTo(-15f, -19f, 10f, -18f, 12.5f, -3f)
            lineTo(11f, 2f)
            cubicTo(8f, -12f, -10f, -12f, -13f, 2f)
            close()
        }
        shade(-13f, 0f, 10f, 0f, 0xff697889, 0xff070e17)
        drawPath(visor, paint)
        if (lit == null) {
            shade(0f, -9f, 0f, 8f, 0xff121924, 0xff31404f)
        } else {
            paint.shader = RadialGradient(0f, 0f, 18f, lit.toInt(), lit.toInt() and 0xffffff,
                Shader.TileMode.CLAMP)
            drawCircle(0f, 0f, 18f, paint)
            paint.shader = RadialGradient(-2f, -3f, 12f, intArrayOf(0xfffaffef.toInt(),
                lit.toInt(), lit.toInt()), floatArrayOf(0f, .52f, 1f), Shader.TileMode.CLAMP)
        }
        drawCircle(0f, 0f, 9.6f, paint)
        restore()
    }
}
