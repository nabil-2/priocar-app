package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import androidx.car.app.model.CarIcon
import androidx.car.app.navigation.model.Lane
import androidx.car.app.navigation.model.LaneDirection
import androidx.car.app.navigation.model.LaneDirection.*
import androidx.car.app.navigation.model.Step
import androidx.core.graphics.drawable.IconCompat
import kotlin.math.abs

/** Preserves the same left-to-right slots for the instrument cluster and the
 * template. AndroidX requires a matching image for every set of lane data. */
internal data class TurnLanes(
    val meters: Int, val intermediate: Boolean, val seconds: Long?, val markings: List<Lane>
) {
    val rightUTurn get() = !intermediate && markings.any { lane ->
        lane.directions.any { it.isRecommended && it.shape == SHAPE_U_TURN_RIGHT }
    }

    fun step(): Step = Step.Builder("Spurwahl").also(::attach).build()

    fun attach(builder: Step.Builder) {
        for (lane in markings) builder.addLane(lane)
        builder.setLanesImage(image(markings))
    }

    companion object {
        // Each row starts with the index of the recommended branch or -1.
        // Never discard an individual lane, which would shift all later ones.
        fun read(data: Any?, meters: Int, intermediate: Boolean, seconds: Long?): TurnLanes? {
            val rows = data as? List<*> ?: return null
            if (rows.size !in 1..8) return null
            var recommended = false
            var marked = false
            val lanes = rows.map { raw ->
                val row = raw as? List<*> ?: return null
                if (row.size !in 2..5) return null
                val index = row[0] as? Int ?: return null
                if (index !in -1 until row.lastIndex) return null
                val lane = Lane.Builder()
                if (index >= 0) recommended = true
                val shapes = mutableSetOf<Int>()
                for (i in 1..row.lastIndex) {
                    val shape = when (row[i]) {
                        "none" -> if (row.size == 2) SHAPE_UNKNOWN else return null
                        "straight" -> SHAPE_STRAIGHT
                        "left" -> SHAPE_NORMAL_LEFT
                        "right" -> SHAPE_NORMAL_RIGHT
                        "slightLeft" -> SHAPE_SLIGHT_LEFT
                        "slightRight" -> SHAPE_SLIGHT_RIGHT
                        "sharpLeft" -> SHAPE_SHARP_LEFT
                        "sharpRight" -> SHAPE_SHARP_RIGHT
                        "uLeft" -> SHAPE_U_TURN_LEFT
                        "uRight" -> SHAPE_U_TURN_RIGHT
                        else -> return null
                    }
                    if (!shapes.add(shape)) return null
                    if (shape != SHAPE_UNKNOWN) marked = true
                    lane.addDirection(LaneDirection.create(shape, index == i - 1))
                }
                lane.build()
            }
            if (!recommended || !marked) return null
            return TurnLanes(meters, intermediate, seconds, lanes)
        }

        // Do not re-render the image every time the distance changes.
        private var last: Pair<List<Lane>, CarIcon>? = null

        @Synchronized private fun image(lanes: List<Lane>): CarIcon {
            last?.let { if (it.first == lanes) return it.second }
            val bitmap = Bitmap.createBitmap(lanes.size * 62, 72, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            canvas.scale(1.55f, 2f)
            paintLanes(canvas, lanes)
            val icon = CarIcon.Builder(IconCompat.createWithBitmap(bitmap)).build()
            last = lanes to icon
            return icon
        }

        /** Same markings and recommended branches on the dashboard and in PiP.
         * Each column uses a 40 x 36 logical canvas. */
        internal fun paintLanes(canvas: Canvas, lanes: List<Lane>) {
            canvas.save()
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                strokeCap = Paint.Cap.ROUND
                strokeJoin = Paint.Join.ROUND
            }
            for (lane in lanes) {
                val arrows = lane.directions
                val active = arrows.any { it.isRecommended }
                paint.style = Paint.Style.FILL
                paint.color = if (active) 0xffbcffe5.toInt() else 0xff004a3c.toInt()
                canvas.drawRoundRect(1f, 1f, 39f, 35f, 6f, 6f, paint)
                val left = arrows.any { angle(it.shape) < 0 }
                val right = arrows.any { angle(it.shape) > 0 }
                canvas.save()
                canvas.translate(if (left == right) 20f else if (left) 25f else 15f, 0f)
                paint.style = Paint.Style.STROKE
                for (arrow in arrows.sortedBy { it.isRecommended }) {
                    paint.strokeWidth = if (arrow.isRecommended) 3f else 2.3f
                    paint.color = when {
                        arrow.isRecommended -> 0xff003d32.toInt()
                        active -> 0xff72988c.toInt()
                        else -> 0xffa4c4bd.toInt()
                    }
                    drawArrow(canvas, arrow.shape, paint)
                }
                canvas.restore()
                canvas.translate(40f, 0f)
            }
            canvas.restore()
        }

        private fun angle(shape: Int) = when (shape) {
            SHAPE_SLIGHT_LEFT -> -45
            SHAPE_SLIGHT_RIGHT -> 45
            SHAPE_NORMAL_LEFT -> -90
            SHAPE_NORMAL_RIGHT -> 90
            SHAPE_SHARP_LEFT -> -135
            SHAPE_SHARP_RIGHT -> 135
            SHAPE_U_TURN_LEFT -> -180
            SHAPE_U_TURN_RIGHT -> 180
            else -> 0
        }

        private fun drawArrow(canvas: Canvas, shape: Int, paint: Paint) {
            if (shape == SHAPE_UNKNOWN) {
                for (y in 10..24 step 7) canvas.drawLine(0f, y.toFloat(), 0f, y + 2f, paint)
                return
            }
            canvas.save()
            val degrees = angle(shape)
            if (degrees < 0) canvas.scale(-1f, 1f)
            val path = Path().apply { moveTo(0f, 28f) }
            fun tip(x: Float, y: Float, dx: Float, dy: Float) {
                path.lineTo(x, y)
                path.moveTo(x - dx + dy, y - dy - dx)
                path.lineTo(x, y)
                path.lineTo(x - dx - dy, y - dy + dx)
            }
            when (abs(degrees)) {
                0 -> tip(0f, 7f, 0f, -5f)
                45 -> {
                    path.lineTo(0f, 22f)
                    tip(13.5f, 8.5f, 3.4f, -3.4f)
                }
                90 -> {
                    path.lineTo(0f, 22f)
                    path.quadTo(0f, 16f, 6f, 16f)
                    tip(14f, 16f, 5f, 0f)
                }
                135 -> {
                    path.lineTo(0f, 14f)
                    path.quadTo(0f, 8f, 5f, 13f)
                    tip(12f, 20f, 3.4f, 3.4f)
                }
                180 -> {
                    path.lineTo(0f, 14f)
                    path.cubicTo(0f, 6f, 11f, 6f, 11f, 14f)
                    tip(11f, 23f, 0f, 4.5f)
                }
            }
            canvas.drawPath(path, paint)
            canvas.restore()
        }
    }
}
