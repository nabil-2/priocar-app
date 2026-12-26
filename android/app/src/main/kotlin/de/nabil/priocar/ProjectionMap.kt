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
import android.os.SystemClock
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

/** Keep the mapped road limit in the same unit as the phone and signal panel. */
internal data class ProjectionLimit(val kmh: Int) {
    companion object {
        fun read(data: Map<*, *>): ProjectionLimit? {
            fun integer(value: Any?, max: Int): Int? = when (value) {
                is Int -> value.takeIf { it in 1..max }
                is Long -> value.takeIf { it in 1L..max.toLong() }?.toInt()
                else -> null
            }
            val kmh = integer(data["roadLimitKmh"], 300) ?: return null
            data["roadLimitMph"]?.let {
                val original = integer(it, 185) ?: return null
                if ((original * 1.609344).roundToInt() != kmh) return null
            }
            return ProjectionLimit(kmh)
        }
    }
}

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
    private var roadLimit: ProjectionLimit? = null
    private var night = false
    private val controls = ProjectionCamera()
    private val drag = ProjectionDrag()
    private var waitingForScale = false
    private var lastOrbitDrag = -1L
    private val pan = Runnable {
        waitingForScale = false
        moveMap()
    }
    var mapAction = CarMapAction.FOLLOW
        private set
    private var lastCamera: RoadCamera? = null
    private var closed = false
    // A deliberate press belongs only to this display. Shared automatic
    // events (route boundaries, live signals) still require a stop.
    private var fresh = false
    private val stationary get() = fresh && (frame?.speedMps ?: Double.MAX_VALUE) <= 1.5 / 3.6
    private var manual = false
    private var rolling = false
    private val endRolling = Runnable { dismissFocus() }
    private var dismissed = false
    var focused = false
        private set
    var canOrbit = false
        private set
    var focusVersion = 0L
        private set
    var onActionsChanged: (() -> Unit)? = null
    private val expireFocus = Runnable {
        fresh = false
        orbitOff()
        render()
    }

    private fun orbitOff() {
        main.removeCallbacks(endRolling)
        if (manual || focused) cancelPan()
        manual = false
        rolling = false
    }

    fun startOrbit() {
        if (closed || !canOrbit || focused) return
        cancelPan()
        manual = true
        rolling = !stationary
        if (rolling) main.postDelayed(endRolling, 10000)
        render()
    }

    fun dismissFocus() {
        if (closed) return
        dismissed = frame?.focus == true
        orbitOff()
        if (focused) render()
    }

    private fun focusState(allowed: Boolean, show: Boolean) {
        if (canOrbit == allowed && focused == show) return
        canOrbit = allowed
        focused = show
        focusVersion++
        onActionsChanged?.invoke()
    }

    private val clearPanel = Runnable {
        panel = null
        roadLimit = null
        render()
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
        render()
    }

    override fun onStableAreaChanged(stableArea: Rect) {
        stable.set(stableArea)
        render()
    }

    private fun layout(layer: MapOverlay) {
        val area = Rect(screen)
        if (!visible.isEmpty && !area.intersect(visible)) area.setEmpty()
        if (!stable.isEmpty && !area.intersect(stable)) area.setEmpty()
        layer.insets(area)
    }

    override fun onSurfaceDestroyed(surfaceContainer: SurfaceContainer) {
        val returned = surfaceContainer.surface
        if (returned !== surface) returned?.release()
        detach()
    }

    @JvmOverloads
    fun update(frame: RoadFrame?, panel: PanelFrame?, night: Boolean, canFocus: Boolean = false,
               fullRoute: List<RoadPoint> = emptyList(), roadLimit: ProjectionLimit? = null) {
        if (closed) return
        main.removeCallbacks(expireFocus)
        if (frame?.focus != true) dismissed = false
        if (frame?.avatar != this.frame?.avatar) orbitOff()
        fresh = canFocus && frame?.camera != null && frame.speedMps in 0.0..100.0 &&
            frame.avatar in AvatarMesh.models && frame.pins.any { it.id == "car" }
        if (fresh) main.postDelayed(expireFocus, 2200)
        if (!fresh || manual && !rolling && (frame?.speedMps ?: 0.0) > 1.5 / 3.6) orbitOff()
        main.removeCallbacks(clearPanel)
        main.removeCallbacks(clearPosition)
        if (night != this.night) dropMap()
        this.night = night
        this.frame = frame?.takeIf { it.camera != null }
        this.panel = panel?.takeIf { this.frame != null }
        this.roadLimit = roadLimit?.takeIf { this.frame != null }
        if (this.panel != null || this.roadLimit != null) main.postDelayed(clearPanel, 2200)
        if (this.frame != null) main.postDelayed(clearPosition, 7000)
        else {
            cancelPan()
            controls.recenter(resetZoom = false)
        }
        controls.routes(if (this.frame != null) fullRoute else emptyList(),
            this.frame?.route.orEmpty(), this.frame?.access.orEmpty())
        render()
    }

    private var aerialCredit = ""

    private fun updateMapCredit(layer: MapOverlay) {
        val data = frame
        if (data?.satellite != true) aerialCredit = ""
        layer.mapCredit = listOfNotNull(
            "EOX · Copernicus · ${aerialCredit.ifBlank { "DOP DE" }}".takeIf { data?.satellite == true },
            "Mapzen".takeIf { data?.terrain == true },
            (if (data?.tomTom == true) "© TomTom" else "Verkehr").takeIf { data?.traffic == true }
        ).joinToString(" · ")
    }

    private fun render(scaling: Boolean = false) {
        if (mapAction != controls.action) {
            mapAction = controls.action
            onActionsChanged?.invoke()
        }
        val content = root ?: return
        val data = frame
        val input = data?.camera
        val layer = overlay ?: return
        // A limit belongs to the current road, never to the whole route.
        updateMapCredit(layer)
        layer.routeCredit = data?.routeSource
        layer.status(input != null, panel, night, roadLimit.takeUnless { controls.overview })
        layout(layer)
        if (input == null) {
            // Do not leave an invisible orbit or old position running.
            if (lastCamera != null) road?.render(RoadFrame(null, emptyList(), emptyList()))
            road?.view?.visibility = View.INVISIBLE
            lastCamera = null
            focusState(false, false)
            return
        }
        val density = content.resources.displayMetrics.density
        val bounds = if (controls.overview) layer.closeViewport() ?: layer.viewport() else layer.viewport()
        val camera = controls.camera(input, bounds.width() / density, bounds.height() / density)
        val map = road ?: run {
            val events = object : RoadEvents {
                override fun gesture() {}
                override fun choose(lat: Double, lon: Double) {}
                override fun failure() { overlay?.failed(true) }
                override fun loaded() { overlay?.failed(false) }
                override fun aerialCredit(credit: String) {
                    if (frame?.satellite != true || credit == aerialCredit) return
                    aerialCredit = credit
                    overlay?.let(::updateMapCredit)
                }
            }
            NativeRoad(content.context, events, night, camera).also {
                road = it
                content.addView(it.view, 0, FrameLayout.LayoutParams(-1, -1))
                it.start()
                it.resume()
                overlay?.failed(false)
            }
        }
        map.view.visibility = View.VISIBLE
        val closeArea = if (fresh && controls.following) layer.closeViewport() else null
        if (closeArea == null) orbitOff()
        val show = closeArea != null && (manual || (stationary && data.focus && !dismissed))
        if (focused && !show) cancelPan()
        val changed = show != focused
        focusState(closeArea != null, show)
        // Capture the current camera before easing into the narrower orbit
        // viewport. Moving to the new padding first would jump past the badge.
        // A countdown-only update must not restart an in-flight camera ease.
        // Copy the entire decoded frame so speed survives camera-less deltas.
        val command = camera.takeUnless { it == lastCamera && !changed }
        map.viewport(if (show) checkNotNull(closeArea) else bounds, deferPosition = show || command != null)
        // The first location frame can carry animate=false for its lifetime
        // while parked. Host controls still animate on an existing surface.
        val next = command?.copy(animate = !scaling && !controls.detached && lastCamera != null)
        map.render(data.copy(camera = next,
            route = controls.route, focus = show,
            slowOrbit = show && (if (manual) !rolling else data.slowOrbit),
            approachingStop = closeArea != null && data.approachingStop && !dismissed,
            focusTop = 0f, focusBottom = 0f))
        lastCamera = camera
    }

    fun zoom(delta: Double) = zoom(delta, scaling = false)

    private fun zoom(delta: Double, scaling: Boolean) {
        if (closed || !delta.isFinite()) return
        cancelPan()
        if (delta == 0.0) return
        val view = lastCamera ?: frame?.camera ?: return
        dismissFocus()
        controls.zoom(if (scaling) road?.interrupt(view) ?: view else view, delta)
        render(scaling)
    }

    override fun onScale(focusX: Float, focusY: Float, scaleFactor: Float) {
        // Ignore the pinch midpoint. It describes the fingers, not a new
        // destination for the tracking camera.
        if (scaleFactor > 0) zoom(log2(scaleFactor.toDouble()), scaling = true)
    }

    override fun onClick(x: Float, y: Float) {
        if (focused && !closed) dismissFocus()
    }

    override fun onScroll(distanceX: Float, distanceY: Float) {
        if (closed || lastCamera == null) return
        val now = SystemClock.uptimeMillis()
        // Keep the pinch grace period for the first movement of a drag.
        // Once rotating, forward even fine adjustments at the host's rate.
        val rotating = focused && lastOrbitDrag >= 0 && now - lastOrbitDrag < 200
        val slop = if (controls.detached || rotating) 0f else 6f * dpi / 160f
        if (!drag.add(distanceX, distanceY, now, slop)) return
        when {
            controls.detached || rotating -> moveMap()
            !waitingForScale -> waitingForScale = main.postDelayed(pan, 64)
        }
    }

    private fun cancelPan() {
        main.removeCallbacks(pan)
        waitingForScale = false
        lastOrbitDrag = -1L
        drag.clear()
    }

    private fun moveMap() {
        val (dx, dy) = drag.take() ?: return
        if (focused) {
            // SurfaceCallback reports scroll distances, opposite to the
            // finger's travel. Both are in pixels of the projected surface.
            if (canOrbit && road?.rotateOrbit(-dx, -dy) == true) {
                lastOrbitDrag = SystemClock.uptimeMillis()
                return
            }
            dismissFocus()
            return
        }
        val view = lastCamera ?: return
        val map = road ?: return
        val current = map.interrupt(view)
        val point = map.panTarget(dx, dy) ?: return
        controls.pan(current, point)
        render()
    }

    fun cycle() {
        if (closed) return
        cancelPan()
        dismissFocus()
        controls.cycle()
        render()
    }

    @JvmOverloads
    fun recenter(resetZoom: Boolean = true) {
        cancelPan()
        dismissFocus()
        controls.recenter(resetZoom)
        render()
    }

    private fun dropMap() {
        aerialCredit = ""
        val map = road ?: return
        road = null
        lastCamera = null
        map.pause()
        map.stop()
        root?.removeView(map.view)
        map.destroy()
    }

    private fun detach(keep: Surface? = null) {
        cancelPan()
        orbitOff()
        focusState(false, false)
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
        onActionsChanged = null
        main.removeCallbacks(expireFocus)
        main.removeCallbacks(clearPanel)
        main.removeCallbacks(clearPosition)
        panel = null
        roadLimit = null
        frame = null
        controls.routes(emptyList(), emptyList())
        detach()
    }
}

/** Draw directly at display resolution, with no full-screen bitmap per tick. */
internal class MapOverlay(context: Context) : View(context) {
    private val safe = Rect()
    private val dp = resources.displayMetrics.density
    private val ink = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG)
    private val medium = Typeface.create("sans-serif-medium", Typeface.NORMAL)
    private val bold = Typeface.create("sans-serif", Typeface.BOLD)
    private val light = 0xffbbc8d8.toInt()
    private val amber = 0xffffc365.toInt()
    private var located = false
    private var failure = false
    private var night = false
    private var panel: PanelFrame? = null
    private var roadLimit: ProjectionLimit? = null

    fun insets(area: Rect) {
        if (area == safe) return
        safe.set(area)
        invalidate()
    }

    fun failed(state: Boolean) {
        failure = state
        invalidate()
    }

    @JvmOverloads
    fun status(located: Boolean, panel: PanelFrame?, night: Boolean, roadLimit: ProjectionLimit? = null): Boolean {
        if (this.located == located && this.panel == panel && this.night == night &&
            this.roadLimit == roadLimit) return false
        val changed = hasBadge() != hasBadge(panel)
        this.located = located
        this.night = night
        this.panel = panel
        this.roadLimit = roadLimit
        invalidate()
        return changed
    }

    private fun hasBadge(data: PanelFrame? = panel) =
        data?.phase != null || data?.metres != null || data?.queueMetres != null

    // Scale down on the smallest panes only. Even with both credit lines the
    // car must fit between the warning card and the attribution.
    private val unit get() = min(dp, min(safe.width() / 210f, safe.height() / (176f + extraCredits)))
    private fun compact(w: Float, h: Float) = h < 190f + extraCredits || w < 430f && h < 350f
    var mapCredit: String = ""
        set(value) {
            if (value != field) {
                field = value
                invalidate()
            }
        }

    var routeCredit: String? = null
        set(value) {
            if (value != field) {
                field = value
                invalidate()
            }
        }
    private val routeCreditHeight get() = if (routeCredit == null) 0f else 17f
    private val extraCredits get() = routeCreditHeight + (if (mapCredit.isEmpty()) 0f else 13f)
    private fun creditHeight(w: Float) = extraCredits + (if (w < 270f) 32f else 19f)

    /** Keep both the enlarged signal and the car outside host chrome, the
     * badge and the attribution. Reserve the *largest* badge so the layout
     * stays still when a street or an arrival estimate appears. */
    fun closeViewport(): Rect? {
        val area = Rect(safe)
        if (area.isEmpty) return null
        val scale = unit
        val w = area.width() / scale
        val h = area.height() / scale
        area.bottom -= (creditHeight(w) * scale).roundToInt()
        if (hasBadge()) {
            val small = compact(w, h)
            val left = Rect(area)
            left.right -= ((if (small) 180 else 200) * scale).roundToInt()
            val below = Rect(area)
            below.top += ((if (small) 88 else 160) * scale).roundToInt()
            area.set(if (min(left.width(), left.height()) >= min(below.width(), below.height()))
                left else below)
        }
        // On very small host panes keep the ordinary navigation view.
        return area.takeIf { it.width() >= dp * 160 && it.height() >= dp * 120 }
    }

    // Reserve road space only when a narrow host leaves the badge directly
    // above the marker. Timer changes must never move the camera.
    fun viewport(): Rect {
        val result = Rect(safe)
        if (result.isEmpty) return result
        val scale = unit
        val w = result.width() / scale
        val h = result.height() / scale
        result.bottom -= (creditHeight(w) * scale).roundToInt()
        if (hasBadge() && w < 430f) {
            val edge = if (compact(w, h)) 83f else 154f
            val available = result.height() / scale
            val shift = (2 * (edge + 26) - available).coerceIn(0f, available - 72f)
            result.top += (shift * scale).roundToInt()
        }
        return result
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
        // The host already gives the specific reason (GPS, permission, demo
        // or another navigation session). A second waiting label can conflict.
        if (!located) {
            canvas.drawColor(if (night) 0xff172332.toInt() else 0xffe6edf2.toInt())
            return
        }
        if (safe.isEmpty) return
        canvas.save()
        canvas.clipRect(safe)
        val scale = unit
        canvas.translate(safe.left.toFloat(), safe.top.toFloat())
        canvas.scale(scale, scale)
        val w = safe.width() / scale
        val h = safe.height() / scale
        if (failure) {
            ink.color = 0xff263c50.toInt()
            val half = min(112f, w / 2 - 8)
            canvas.drawRoundRect(w/2-half, h/2-21, w/2+half, h/2+21, 12f, 12f, ink)
            canvas.line("Karte nicht verfügbar", w / 2, h / 2, 17f, half * 2 - 14, Color.WHITE)
        }
        credit(canvas, w, h)
        if (!failure) {
            val small = compact(w, h)
            roadLimit?.let { limitSign(canvas, it, h - creditHeight(w) + routeCreditHeight, small) }
            panel?.let { badge(canvas, it, w, small) }
        }
        canvas.restore()
    }

    // Keep the sign above the credit line at lower left. Even in the
    // smallest host pane (210 × 176) its top clears the compact warning.
    private fun limitSign(canvas: Canvas, limit: ProjectionLimit, bottom: Float, small: Boolean) {
        val radius = if (small) 22f else 26f
        val x = radius + if (small) 6f else 10f
        val y = bottom - x
        ink.color = 0x40000000
        canvas.drawCircle(x, y + 1.5f, radius + 1f, ink)
        val face = if (night) 0xffe6eaf0.toInt() else Color.WHITE
        ink.color = face
        canvas.drawCircle(x, y, radius, ink)
        ink.color = 0xffd91f35.toInt()
        canvas.drawCircle(x, y, radius * .95f, ink)
        ink.color = face
        canvas.drawCircle(x, y, radius * .77f, ink)
        val black = 0xff131720.toInt()
        canvas.line(limit.kmh.toString(), x, y - radius * .19f, radius * .85f, radius * 1.20f, black, true)
        canvas.line("km/h", x, y + radius * .36f, radius * .44f, radius * 1.04f, black, true)
    }

    private fun credit(canvas: Canvas, w: Float, h: Float) {
        val split = w < 270f
        val length = if (split) 148f else 260f
        val center = w - length / 2 - 4
        val color = if (night) light else 0xff243545.toInt()
        ink.color = if (night) 0xe6152433.toInt() else 0xe6ffffff.toInt()
        val top = h - creditHeight(w)
        // Keep route estimates visually distinct from the basemap and any
        // independently enabled traffic layer, including in the cluster.
        routeCredit?.let { source ->
            val width = min(length, w - 62)
            canvas.drawRoundRect(w - width - 4, top, w - 4, top + routeCreditHeight, 4f, 4f, ink)
            canvas.line("Verkehr · $source", w - width / 2 - 4, top + 8.5f, 13f, width - 8, color)
            ink.color = if (night) 0xe6152433.toInt() else 0xe6ffffff.toInt()
        }
        canvas.drawRoundRect(w - length - 4, top + routeCreditHeight, w - 4, h - 2, 4f, 4f, ink)
        if (mapCredit.isNotEmpty()) {
            canvas.line(mapCredit, center, top + routeCreditHeight + 9f, 11f, length - 8, color)
        }
        if (split) {
            canvas.line("© OpenMapTiles.org", center, h - 23f, 11f, length - 8, color)
            canvas.line("© OpenStreetMap (ODbL)", center, h - 10f, 11f, length - 8, color)
        } else {
            canvas.line("© OpenMapTiles.org · © OpenStreetMap (ODbL)", center,
                h - 10.5f, 11f, length - 8, color)
        }
    }

    private fun badge(canvas: Canvas, data: PanelFrame, available: Float, compact: Boolean) {
        if (!hasBadge(data)) return
        val phase = data.phase
        val queue = data.queueMetres
        val arrival = data.arrival?.takeUnless { compact }
        val timer = data.seconds?.takeIf { data.target != null }
        val speed = data.speed?.takeIf { timer != null && data.bound != null }
        val camera = data.metres
        val street = data.street?.takeUnless { compact }
        val current = when (data.signal) {
            "green" -> 0xff5aecb2.toInt()
            "red" -> 0xffff7772.toInt()
            else -> amber
        }
        val wide = speed != null || camera != null || queue != null || arrival != null
        val w = when {
            !wide -> 100f
            compact -> 168f
            else -> 184f
        }
        val h = when {
            phase == null && queue == null -> 0f
            compact && (queue != null || timer != null) -> 46f
            queue != null -> 54f
            timer == null -> 36f
            else -> 62f
        } + if (arrival == null) 0f else 24f
        val cameraRow = if (compact) 30f else 36f
        val total = h + if (camera == null) 0f else cameraRow + if (street == null) 0f else 21f
        val inset = if (compact) 6f else 10f
        canvas.translate(available - w - inset, inset)
        ink.color = 0x30000000
        canvas.drawRoundRect(-1f, 2f, w + 1, total + 3, 14f, 14f, ink)
        ink.color = 0xff141e2c.toInt()
        canvas.drawRoundRect(0f, 0f, w, total, 13f, 13f, ink)
        if (queue != null) {
            if (phase != null) {
                ink.color = current
                canvas.drawCircle(15f, h * .31f, 5f, ink)
                canvas.line(phase, 52f, h * .31f, 16f, 62f, current, true)
            }
            canvas.line("$queue m", if (phase == null) w/2 else w * .74f,
                h * .31f, 19f, w * .43f, Color.WHITE, true)
            canvas.line("Stockender Verkehr", w/2, h * .74f, 15f, w - 16, light)
        } else if (phase != null) {
            val mid = if (speed == null) w/2 else w/4
            val label = if (timer == null) phase else "Bis ${data.target}"
            val y = if (timer == null) 18f else if (compact) 11f else 15f
            ink.color = current
            canvas.drawCircle(mid - 33, y, 5f, ink)
            canvas.line(label, mid + 6, y, if (timer == null) 17f else 14f,
                62f, if (timer == null) current else light, true)
            val prefix = if (data.uncertain) "≈" else ""
            val color = if (data.uncertain) amber else Color.WHITE
            val baseline = if (compact) 32f else 42f
            val size = if (compact) 23f else 29f
            val timeWidth = if (speed == null) w - 12 else w / 2 - 8
            if (timer != null) canvas.line("$prefix$timer s", mid, baseline, size, timeWidth, color, true)
            if (speed != null) {
                ink.color = 0xff38475b.toInt()
                canvas.drawRect(w/2, 9f, w/2 + 1, if (compact) 37f else 53f, ink)
                val bound = if (data.bound == "max") "max." else "min."
                canvas.line("$bound km/h", w * .75f, y, 14f, w/2 - 8, light, true)
                canvas.line("$prefix$speed", w * .75f, baseline, size, w/2 - 8, color, true)
            }
            arrival?.let {
                it.symbol(canvas, 17f, h - 14f, 7f)
                canvas.line(it.label, w/2 + 10, h - 14f, 14f, w - 36, it.accent, true)
            }
        }
        if (camera == null) return
        if (h > 0) {
            ink.color = 0xff38475b.toInt()
            canvas.drawRect(10f, h, w - 10, h + 1, ink)
        }
        val y = h + cameraRow / 2
        canvas.cameraMarker(8f, y - 11f, 24f)
        canvas.line("$camera m", 68f, y, 18f, 66f, amber, true)
        val direction = when (data.compass) {
            "N" -> "Nord"
            "NO" -> "Nordost"
            "O" -> "Ost"
            "SO" -> "Südost"
            "S" -> "Süd"
            "SW" -> "Südwest"
            "W" -> "West"
            "NW" -> "Nordwest"
            else -> "Blitzer"
        }
        canvas.line(direction, (w + 99) / 2, y, 15f, w - 112, light)
        street?.let {
            ink.textSize = 15f
            ink.typeface = bold
            val label = TextUtils.ellipsize(it, ink, w - 18, TextUtils.TruncateAt.END)
            canvas.line(label.toString(), w/2, h + cameraRow + 6, 15f, w - 18, Color.WHITE, true)
        }
    }
}
