package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import java.io.ByteArrayOutputStream

/** A road laid out for the centre crop in Android's wide media player.
 * SystemUI overlays its own text, transport button and output-device label.
 * No live data is embedded in the background or cached across updates. */
internal object PhoneArtwork {
    val png: ByteArray by lazy {
        val image = Bitmap.createBitmap(800, 800, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        val pen = Paint(Paint.ANTI_ALIAS_FLAG)
        pen.shader = LinearGradient(
            20f, 530f, 780f, 220f, 0xff10151d.toInt(), 0xff294c73.toInt(), Shader.TileMode.CLAMP
        )
        canvas.drawPaint(pen)
        pen.shader = null
        pen.style = Paint.Style.STROKE
        val road = Path().apply {
            moveTo(40f, 870f)
            cubicTo(120f, 532f, 729f, 613f, 565f, 366f)
            cubicTo(406f, 125f, 765f, 220f, 812f, -70f)
        }
        fun stroke(width: Float, color: Int) {
            pen.strokeWidth = width
            pen.color = color
            canvas.drawPath(road, pen)
        }
        stroke(162f, 0x224899e6)
        stroke(128f, 0x886eafff.toInt())
        stroke(121f, 0xff182c47.toInt())
        pen.pathEffect = DashPathEffect(floatArrayOf(21f, 18f), 0f)
        stroke(4f, 0xaab5d9ff.toInt())
        pen.pathEffect = null
        pen.style = Paint.Style.FILL
        pen.color = 0xff91c5ff.toInt()
        canvas.translate(578f, 393f)
        canvas.rotate(-25f)
        canvas.drawPath(Path().apply {
            moveTo(0f, -51f)
            lineTo(42f, 43f)
            lineTo(0f, 23f)
            lineTo(-42f, 43f)
            close()
        }, pen)
        ByteArrayOutputStream().use { out ->
            image.compress(Bitmap.CompressFormat.PNG, 100, out)
            image.recycle()
            out.toByteArray()
        }
    }
}
