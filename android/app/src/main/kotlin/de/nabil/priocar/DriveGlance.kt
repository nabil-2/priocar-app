package de.nabil.priocar

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import android.view.View
import java.util.Locale
import kotlin.math.min

/** Draw the same warning triangle as the map. Scale the pair together, so even
 * the longest distance in the small window retains its complete unit. */
internal fun Canvas.cameraDistance(text: String, paint: Paint, cx: Float, cy: Float,
                                 size: Float, available: Float) {
    if (available <= 0f || size <= 0f) return
    paint.typeface = Typeface.DEFAULT_BOLD
    paint.textAlign = Paint.Align.LEFT
    paint.color = android.graphics.Color.WHITE
    paint.textSize = size
    val space = size * 1.24f
    val width = space + paint.measureText(text)
    val ratio = min(1f, available / width)
    save()
    translate(cx - width * ratio * .5f, cy)
    scale(ratio, ratio)
    cameraMarker(0f, -size * .55f, size * 1.08f)
    drawText(text, space, -(paint.ascent() + paint.descent()) * .5f, paint)
    restore()
}

internal enum class Indicator { STATUS, CAPSULE, OFF }

internal data class DisplayOptions(
    val picture: Boolean = false,
    val indicator: Indicator = Indicator.OFF,
    val useSignal: Boolean = false
) {
    companion object {
        fun read(data: Map<*, *>) = DisplayOptions(data["picture"] == true, when (data["indicator"]) {
            "status" -> Indicator.STATUS
            "capsule" -> Indicator.CAPSULE
            else -> Indicator.OFF
        }, data["value"] == "signal")
    }
}

/** Short labels use the current phase, never the predicted phase at arrival. */
internal data class DriveGlance(
    val panel: PanelFrame = PanelFrame(),
    val fixed: Boolean = false,
    val turn: CarTurn? = null,
    val glyph: String = ""
) {
    val camera: String get() = when (val m = panel.metres) {
        null -> "–"
        in 0..999 -> "${m}m"
        else -> String.format(Locale.GERMAN, "%.1fkm", m / 1000.0)
    }
    val signal: String get() {
        val light = when (panel.signal) {
            "red" -> "🔴"
            "green" -> "🟢"
            "amber" -> "🟡"
            "prepare" -> "🔴🟡"
            else -> return "🚦–"
        }
        val seconds = panel.seconds ?: return light
        return light + (if (panel.uncertain) "≈" else "") + "${seconds}s"
    }

    val primary get() = turn?.let {
        when {
            it.offRoute -> "Route verlassen"
            it.lanes?.intermediate == true -> distance(it.lanes.meters)
            it.cue.substringBefore(" · ") == "Ziel erreicht" -> "Ziel erreicht"
            else -> listOf(glyph, distance(it.next)).filter { text -> text.isNotEmpty() }.joinToString(" ")
        }
    }.orEmpty()

    val speedHint get() = panel.speed?.let { speed ->
        "${panel.bound}. " + (if (panel.uncertain) "≈" else "") + "$speed km/h"
    }

    val description get() = listOfNotNull(
        if (!fixed) "Warte auf GPS" else null,
        panel.phase,
        panel.title,
        panel.detail,
        turn?.let { if (it.offRoute) "Route verlassen" else "${distance(it.next)} · ${it.cue}" },
        turn?.lanes?.let { lane ->
            val selected = lane.markings.mapIndexedNotNull { i, mark ->
                (i + 1).takeIf { mark.directions.any { it.isRecommended } }
            }
            "Spurwahl in ${distance(lane.meters)}, von links ${selected.joinToString()}"
        }
    ).filter { it.isNotBlank() }.joinToString(" · ")

    companion object {
        fun distance(m: Int): String = if (m < 1000) "$m m"
            else String.format(Locale.GERMAN, "%.1f km", m / 1000.0)

        fun read(data: Map<*, *>, frame: PanelFrame): DriveGlance {
            if (data["fix"] != true) return DriveGlance()
            val nav = data["turnInfo"] as? Map<*, *> ?: return DriveGlance(frame, true)
            val metres = (nav["turn"] as? Number)?.toDouble()
            if (metres == null || metres !in 0.0..50000000.0) return DriveGlance(frame, true)
            val turn = CarTurn.read(nav)
            val type = nav["type"] as? String ?: ""
            val glyph = when {
                turn.offRoute -> "!"
                type == "approach" -> "◎"
                type == "arrive" || turn.cue.startsWith("Ziel") -> "⚑"
                type.contains("roundabout") || type.contains("rotary") -> "↺"
                else -> when (nav["modifier"]) {
                    "uturn" -> if (turn.lanes?.let { !it.intermediate && it.rightUTurn } == true) "↷" else "↶"
                    "right", "sharp right" -> "→"
                    "left", "sharp left" -> "←"
                    "slight left" -> "↖"
                    "slight right" -> "↗"
                    "straight" -> "↑"
                    else -> ""
                }
            }
            return DriveGlance(frame, true, turn, glyph)
        }
    }
}

/** Opaque by design. Neither the map nor a previously open settings page or
 * keyboard should show through the small floating activity. */
internal class DriveMini(context: Context) : View(context) {
    private val pen = TextPaint(Paint.ANTI_ALIAS_FLAG)
    var glance = DriveGlance()
        set(value) {
            if (field == value) return
            field = value
            contentDescription = value.description
            invalidate()
        }

    init {
        contentDescription = glance.description
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        setBackgroundColor(INK)
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val factor = min(width / 400f, height / 240f)
        if (factor <= 0f) return
        canvas.save()
        canvas.translate((width - 400 * factor) / 2f, (height - 240 * factor) / 2f)
        canvas.scale(factor, factor)
        val frame = glance.panel
        val nav = glance.turn
        fun label(value: String, x: Float, y: Float, size: Float, span: Float,
                  color: Int = WHITE, centre: Boolean = false, regular: Boolean = false) {
            pen.typeface = if (regular) Typeface.DEFAULT else Typeface.DEFAULT_BOLD
            pen.textSize = size
            pen.color = color
            pen.textAlign = if (centre) Paint.Align.CENTER else Paint.Align.LEFT
            val actual = pen.measureText(value)
            if (actual > span) pen.textSize = (size * span / actual).coerceAtLeast(size * .82f)
            val clipped = TextUtils.ellipsize(value, pen, span, TextUtils.TruncateAt.END)
            canvas.drawText(clipped, 0, clipped.length, x, y, pen)
        }
        val top = if (nav == null) 8f else 124f
        val middle = if (nav == null) 117f else 178f
        for (x in listOf(8f,204f)) {
            pen.color = if (x == 8f) 0xff1a2c38.toInt() else 0xff312934.toInt()
            canvas.drawRoundRect(x, top, x + 188f, 232f, 20f, 20f, pen)
        }
        val signal = when {
            frame.queueMetres != null -> "Stau · ${frame.queueMetres} m"
            frame.speed != null -> glance.speedHint.orEmpty()
            frame.seconds != null -> "bis ${frame.target}"
            else -> frame.phase ?: if (glance.fixed) "Ampel" else "Warte auf GPS"
        }
        val size = if (nav == null) 48f else 41f
        if (nav == null) {
            label("Ampel",102f,53f,28f,160f,MUTED,true,true)
            label("Blitzer",298f,53f,28f,160f,MUTED,true,true)
        }
        label(glance.signal,102f,middle,size,168f,WHITE,true)
        canvas.cameraDistance(glance.camera, pen, 298f, middle - size * .34f, size, 168f)
        val line = if (nav == null) 174f else 214f
        label(if (nav == null && signal == "Ampel") "–" else signal,102f,line,27f,171f,MUTED,true)
        label(frame.street ?: if (nav == null) "–" else "Blitzer",298f,line,27f,170f,MUTED,true)
        if (nav == null) {
            val extra = if (frame.seconds != null) "bis ${frame.target}" else ""
            if (extra != signal) label(extra,102f,209f,24f,166f,MUTED,true,true)
            label(frame.compass ?: "",298f,209f,24f,166f,MUTED,true,true)
        } else {
            pen.color = if (nav.offRoute) 0xff673a2c.toInt() else 0xff00594b.toInt()
            canvas.drawRoundRect(8f,8f,392f,117f,20f,20f,pen)
            val lanes = nav.lanes
            val earlier = lanes?.intermediate == true
            val cue = nav.cue.substringBefore(" · ")
            val road = nav.cue.substringAfter(" · ", "").trim()
            val title = glance.primary
            val row = when {
                earlier -> "Spurwahl · dann ${glance.glyph} ${DriveGlance.distance(nav.next)}"
                nav.offRoute || cue == "Ziel erreicht" -> ""
                cue.startsWith("Im Kreisverkehr") -> cue.removePrefix("Im Kreisverkehr die ").removeSuffix(" nehmen")
                road.isNotEmpty() && glance.glyph.isNotEmpty() -> road
                else -> cue
            }
            val room = if (lanes == null) 0f else min(208f, lanes.markings.size * 48f)
            pen.typeface = Typeface.DEFAULT_BOLD
            pen.textSize = 46f
            val titleSize = 46f * min(1f,(349f-room) / pen.measureText(title).coerceAtLeast(1f))
            label(title,24f,if (row.isEmpty()) 76f else 57f,titleSize,352f-room)
            if (lanes != null) {
                val scale = room / (lanes.markings.size * 40)
                canvas.save()
                canvas.translate(377f-room, 40f-scale*18)
                canvas.scale(scale,scale)
                TurnLanes.paintLanes(canvas, lanes.markings)
                canvas.restore()
            }
            label(row,24f,98f,31f,352f,WHITE,regular=true)
        }
        canvas.restore()
    }

    companion object {
        private val INK = 0xff0a131c.toInt()
        private val MUTED = 0xffd0e0e9.toInt()
        private const val WHITE = -1
    }
}
