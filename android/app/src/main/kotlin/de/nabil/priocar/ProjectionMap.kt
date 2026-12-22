package de.nabil.priocar

import android.app.Presentation
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.os.Handler
import android.os.Looper
import android.text.TextPaint
import android.text.TextUtils
import android.util.Log
import android.view.Surface
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.widget.FrameLayout
import androidx.car.app.SurfaceCallback
import androidx.car.app.SurfaceContainer
import kotlin.math.log2
import kotlin.math.min
import kotlin.math.roundToInt

/** One main-thread projection per car session. The host owns the template and
 * its buttons. Only map content is rendered into the supplied surface. */
internal class ProjectionMap(private val context: Context) : SurfaceCallback {
    private val main = Handler(Looper.getMainLooper())
    private var display: VirtualDisplay? = null
    private var presentation: Presentation? = null
    private var surface: Surface? = null
    private var root: FrameLayout? = null
    private var road: NativeRoad? = null
    private var overlay: MapOverlay? = null
    private val screen = Rect()
    private val stable = Rect()
    private val visible = Rect()
    private var dpi = 160
    private var frame: RoadFrame? = null
    private var panel: PanelFrame? = null
    private var night = false
    private var zoomOffset = 0.0
    private var browsing: RoadCamera? = null
    private var lastCamera: RoadCamera? = null
    private var closed = false
    private val clearPanel = Runnable {
        panel = null
        overlay?.status(frame != null, null, night)
    }
    private val clearPosition = Runnable { update(null, null, night) }

    override fun onSurfaceAvailable(surfaceContainer: SurfaceContainer) {
        val next = surfaceContainer.surface
        val w = surfaceContainer.width
        val h = surfaceContainer.height
        val density = surfaceContainer.dpi.takeIf { it > 0 } ?: 160
        if (closed || next == null || !next.isValid || w <= 0 || h <= 0) {
            detach()
            next?.release()
            return
        }
        try {
            // A host can replace the Surface without a destruction callback.
            // Keep the loaded tiles when the display metrics are unchanged.
            if (display != null && presentation?.isShowing == true &&
                w == screen.width() && h == screen.height() && dpi == density) {
                if (surface !== next) {
                    display?.surface = next
                    surface?.release()
                    surface = next
                }
                return
            }
            detach(keep = next)
            screen.set(0, 0, w, h)
            dpi = density
            surface = next
            val app = context.applicationContext
            val manager = checkNotNull(app.getSystemService(DisplayManager::class.java))
            val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
                DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
            val virtual = checkNotNull(manager.createVirtualDisplay("PrioCar", w, h, dpi, next, flags))
            display = virtual
            val window = Presentation(app, virtual.display)
            presentation = window
            window.requestWindowFeature(Window.FEATURE_NO_TITLE)
            window.window?.addFlags(WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE)
            // Construct every view with the car display's metrics, not the handset's.
            val content = FrameLayout(window.context)
            root = content
            overlay = MapOverlay(window.context).also { content.addView(it) }
            window.setContentView(content)
            window.show()
            render()
        } catch (e: RuntimeException) {
            Log.w("PrioCar", "Projection display unavailable", e)
            detach()
            next.release()
        }
    }

    override fun onVisibleAreaChanged(visibleArea: Rect) {
        visible.set(visibleArea)
        layout()
    }

    override fun onStableAreaChanged(stableArea: Rect) {
        stable.set(stableArea)
        layout()
    }

    private fun layout() {
        val area = Rect(screen)
        if (!visible.isEmpty && !area.intersect(visible)) area.setEmpty()
        if (!stable.isEmpty && !area.intersect(stable)) area.setEmpty()
        overlay?.insets(area)
        if (area.height() > 80) area.bottom -= min((20 * dpi / 160f).roundToInt(), area.height() / 6)
        road?.viewport(area)
    }

    override fun onSurfaceDestroyed(surfaceContainer: SurfaceContainer) {
        val returned = surfaceContainer.surface
        if (returned !== surface) returned?.release()
        detach()
    }

    fun update(frame: RoadFrame?, panel: PanelFrame?, night: Boolean) {
        if (closed) return
        main.removeCallbacks(clearPanel)
        main.removeCallbacks(clearPosition)
        if (night != this.night) dropMap()
        this.night = night
        this.frame = frame?.takeIf { it.camera != null }
        this.panel = panel?.takeIf { this.frame != null }
        if (this.panel != null) main.postDelayed(clearPanel, 2200)
        if (this.frame != null) main.postDelayed(clearPosition, 7000)
        else browsing = null
        render()
    }

    private fun render() {
        val content = root ?: return
        val data = frame
        val input = data?.camera
        overlay?.status(input != null, panel, night)
        if (input == null) {
            // Do not display a prior position or the phone's initial city.
            road?.view?.visibility = View.INVISIBLE
            lastCamera = null
            layout()
            return
        }
        val camera = browsing ?: input.copy(zoom = (input.zoom + zoomOffset).coerceIn(5.0, 21.0))
        val map = road ?: run {
            val events = object : RoadEvents {
                override fun gesture() {}
                override fun choose(lat: Double, lon: Double) {}
                override fun failure() { overlay?.failed(true) }
                override fun loaded() { overlay?.failed(false) }
            }
            NativeRoad(content.context, events, night, camera).also {
                road = it
                content.addView(it.view, 0, FrameLayout.LayoutParams(-1, -1))
                it.start()
                it.resume()
                overlay?.failed(false)
                layout()
            }
        }
        map.view.visibility = View.VISIBLE
        // A countdown-only update must not restart an in-flight camera ease.
        val command = camera.takeUnless { it == lastCamera }
        map.render(data.copy(camera = command))
        lastCamera = camera
    }

    fun zoom(delta: Double) {
        if (closed || !delta.isFinite()) return
        val centre = browsing
        if (centre != null) {
            browsing = centre.copy(zoom = (centre.zoom + delta).coerceIn(5.0, 21.0))
        } else {
            val base = frame?.camera?.zoom ?: return
            zoomOffset = (base + zoomOffset + delta).coerceIn(5.0, 21.0) - base
        }
        render()
    }

    override fun onScale(focusX: Float, focusY: Float, scaleFactor: Float) {
        if (scaleFactor > 0) zoom(log2(scaleFactor.toDouble()))
    }

    override fun onScroll(distanceX: Float, distanceY: Float) {
        if (!distanceX.isFinite() || !distanceY.isFinite()) return
        val view = lastCamera ?: return
        val point = road?.panTarget(distanceX, distanceY) ?: return
        if (point.lat !in -85.0..85.0 || point.lon !in -180.0..180.0) return
        browsing = view.copy(target = point, animate = false)
        render()
    }

    fun recenter() {
        browsing = null
        zoomOffset = 0.0
        render()
    }

    private fun dropMap() {
        val map = road ?: return
        road = null
        lastCamera = null
        map.pause()
        map.stop()
        root?.removeView(map.view)
        map.destroy()
    }

    private fun detach(keep: Surface? = null) {
        dropMap()
        presentation?.dismiss()
        presentation = null
        root = null
        overlay = null
        display?.release()
        display = null
        if (surface !== keep) surface?.release()
        surface = null
        visible.setEmpty()
        stable.setEmpty()
        screen.setEmpty()
    }

    fun close() {
        closed = true
        main.removeCallbacks(clearPanel)
        main.removeCallbacks(clearPosition)
        panel = null
        frame = null
        detach()
    }
}

/** Draw directly at display resolution, with no full-screen bitmap per tick. */
private class MapOverlay(context: Context) : View(context) {
    private val safe = Rect()
    private val dp = resources.displayMetrics.density
    private val ink = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
    private val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    private val bold = Typeface.create("sans-serif", Typeface.BOLD)
    private val light = 0xffc7dae6.toInt()
    private val amber = 0xffffc365.toInt()
    private var located = false
    private var failure = false
    private var night = false
    private var panel: PanelFrame? = null

    fun insets(area: Rect) {
        if (area == safe) return
        safe.set(area)
        invalidate()
    }

    fun failed(state: Boolean) {
        failure = state
        invalidate()
    }

    fun status(located: Boolean, panel: PanelFrame?, night: Boolean) {
        if (this.located == located && this.panel == panel && this.night == night) return
        this.located = located
        this.night = night
        this.panel = panel
        invalidate()
    }

    private fun Canvas.line(value: String, x: Float, y: Float, size: Float, max: Float,
                            color: Int, strong: Boolean = false) {
        if (max <= 0) return
        ink.textAlign = Paint.Align.CENTER
        ink.color = color
        ink.typeface = if (strong) bold else medium
        ink.textSize = size
        val width = ink.measureText(value)
        if (width > max) ink.textSize *= max / width
        drawText(value, x, y - (ink.ascent() + ink.descent()) / 2, ink)
    }

    override fun onDraw(canvas: Canvas) {
        if (!located) canvas.drawColor(if (night) 0xff172332.toInt() else 0xffe6edf2.toInt())
        if (safe.isEmpty) return
        canvas.save()
        canvas.clipRect(safe)
        val unit = min(dp, min(safe.width() / 210f, safe.height() / 176f))
        canvas.translate(safe.left.toFloat(), safe.top.toFloat())
        canvas.scale(unit, unit)
        val w = safe.width() / unit
        val h = safe.height() / unit
        if (!located || failure) {
            val label = if (located) "Karte nicht verfügbar" else "Warte auf Standort"
            ink.color = 0xff263c50.toInt()
            val half = min(112f, w / 2 - 8)
            canvas.drawRoundRect(w/2-half, h/2-21, w/2+half, h/2+21, 12f, 12f, ink)
            canvas.line(label, w / 2, h / 2, 17f, half * 2 - 14, Color.WHITE)
        }
        if (located) {
            val credit = "OpenFreeMap · © OpenMapTiles · © OpenStreetMap"
            val length = min(w - 8, 276f)
            ink.color = if (night) 0xe6152433.toInt() else 0xe6ffffff.toInt()
            canvas.drawRoundRect(w - length - 4, h - 19, w - 4, h - 2, 4f, 4f, ink)
            canvas.line(credit, w - length / 2 - 4, h - 10.5f, 11f, length - 8,
                if (night) light else 0xff243545.toInt())
            if (!failure) panel?.let { badge(canvas, it, w) }
        }
        canvas.restore()
    }

    private fun badge(canvas: Canvas, data: PanelFrame, available: Float) {
        val phase = data.phase
        val queue = data.queueMetres
        val arrival = data.arrival
        if (phase == null && data.metres == null && queue == null) return
        val current = when (data.signal) {
            "green" -> 0xff5aecb2.toInt()
            "red" -> 0xffff7772.toInt()
            else -> amber
        }
        val timer = data.seconds?.takeIf { data.target != null }
        val speed = data.speed?.takeIf { timer != null && data.bound != null }
        val camera = data.metres
        val w = if (speed != null || camera != null || queue != null || arrival != null) 190f else 104f
        val h = when {
            queue != null -> 60f
            phase == null -> 0f
            timer == null -> 42f
            else -> 69f
        } + if (arrival == null) 0f else 22f
        val total = h + if (camera == null) 0 else if (data.street == null) 38 else 60
        canvas.translate(available - w - 10f, 10f)
        ink.color = 0x30000000
        canvas.drawRoundRect(-1f, 2f, w + 1, total + 3, 15f, 15f, ink)
        ink.color = 0xff102331.toInt()
        canvas.drawRoundRect(0f, 0f, w, total, 14f, 14f, ink)
        if (queue != null) {
            if (phase != null) {
                ink.color = current
                canvas.drawCircle(17f, 18f, 5f, ink)
                canvas.line(phase, 56f, 18f, 16f, 65f, current, true)
            }
            canvas.line("$queue m", if (phase == null) w/2 else 136f, 18f, 20f, 82f, Color.WHITE, true)
            canvas.line("Stockender Verkehr", w/2, 42f, 16f, w - 18, light)
        } else if (phase != null) {
            val mid = if (speed == null) w/2 else 49f
            val label = if (timer == null) phase else "BIS ${data.target!!.uppercase()}"
            val y = if (timer == null) 21f else 17f
            ink.color = current
            canvas.drawCircle(mid - 35, y, 5f, ink)
            canvas.line(label, mid + 7, y, if (timer == null) 17f else 13f,
                66f, if (timer == null) current else light, true)
            val prefix = if (data.uncertain) "≈" else ""
            val color = if (data.uncertain) amber else Color.WHITE
            if (timer != null) canvas.line("$prefix$timer s", mid, 45f, 29f, 82f, color, true)
            if (speed != null) {
                ink.color = 0xff37505f.toInt()
                canvas.drawRect(97f, 12f, 98f, 57f, ink)
                val bound = if (data.bound == "max") "MAX." else "MIN."
                canvas.line("$bound KM/H", 144f, 17f, 13f, 77f, light, true)
                canvas.line("$prefix$speed", 144f, 45f, 29f, 77f, color, true)
            }
            arrival?.let {
                it.symbol(canvas, 18f, h - 15f, 7f)
                canvas.line(it.label, 105f, h - 15f, 14f, 150f, it.accent, true)
            }
        }
        if (camera == null) return
        if (h > 0) {
            ink.color = 0xff37505f.toInt()
            canvas.drawRect(10f, h, w - 10, h + 1, ink)
        }
        val y = h + 19f
        ink.color = amber
        canvas.drawRoundRect(11f, y - 6, 30f, y + 7, 3f, 3f, ink)
        canvas.drawRect(16f, y - 8, 25f, y - 5, ink)
        ink.color = 0xff102331.toInt()
        canvas.drawCircle(20.5f, y, 4f, ink)
        ink.color = amber
        canvas.drawCircle(20.5f, y, 2f, ink)
        canvas.line("$camera m", 68f, y, 17f, 66f, amber, true)
        val direction = data.compass?.let { "Richtung $it" } ?: "Blitzer"
        canvas.line(direction, 142f, y, 14f, 80f, light)
        data.street?.let {
            ink.textSize = 14f
            ink.typeface = bold
            val label = TextUtils.ellipsize(it, ink, w - 18, TextUtils.TruncateAt.END)
            canvas.line(label.toString(), w / 2, h + 43, 16f, w - 18, Color.WHITE, true)
        }
    }
}
