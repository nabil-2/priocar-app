package de.nabil.priocar

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Typeface
import android.view.View
import android.widget.FrameLayout
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style

internal class FuelMapFactory(private val owner: LifecycleOwner, private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        FuelMap(context, owner, MethodChannel(messenger, "priocar/fuel-map/$viewId"), args as Map<*, *>)
}

/** A flat, independent map. The channel carries display labels, never a credential or a provider URL. */
private class FuelMap(context: Context, private val owner: LifecycleOwner, private val channel: MethodChannel,
                      args: Map<*, *>) : PlatformView, DefaultLifecycleObserver {
    private val night = args["night"] == true
    private val host = FrameLayout(context)
    private val surface: MapView
    private val pins = FuelPins(night, context.resources.displayMetrics.density, context.resources.configuration.fontScale)
    private var map: MapLibreMap? = null
    private var closed = false
    private var started = false
    private var resumed = false
    private var ready = false
    private var listening = false
    private var failed = false
    private var moving = false
    private var pending: CameraPosition? = null

    private val overlay = object : View(context) {
        override fun onDraw(canvas: Canvas) {
            val road = map ?: return
            if (ready && !closed) pins.draw(canvas, width, height, road.projection::toScreenLocation)
        }
    }

    private fun camera(p: Map<*, *>) = CameraPosition.Builder()
        .target(LatLng(p.number("lat").coerceIn(-85.0, 85.0), p.number("lon").coerceIn(-180.0, 180.0)))
        .zoom(p.number("zoom").coerceIn(2.0, 19.0)).build()

    init {
        MapLibre.getInstance(context.applicationContext)
        OfflineTiles.prepareMap(context.applicationContext)
        surface = MapView(context, MapLibreMapOptions.createFromAttributes(context)
            .textureMode(true).logoEnabled(false).attributionEnabled(false).compassEnabled(false)
            .foregroundLoadColor(if (night) 0xff172332.toInt() else 0xffedf0f2.toInt())
            .camera(camera(args)))
        host.addView(surface)
        host.addView(overlay)
        surface.onCreate(null)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "center" -> result.success(center())
                "pins" -> {
                    pins.replace(call.arguments)
                    overlay.invalidate()
                    result.success(null)
                    // The view can finish loading before Flutter attaches the channel.
                    if (!listening) {
                        listening = true
                        if (failed) channel.invokeMethod("failed", null) else idle()
                    }
                }
                "move" -> {
                    pending = camera(call.arguments as Map<*, *>)
                    applyMove()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        surface.addOnDidFailLoadingMapListener {
            if (!closed) {
                failed = true
                channel.invokeMethod("failed", null)
            }
        }
        surface.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> surface.post { idle() } }
        surface.getMapAsync { road ->
            if (closed) return@getMapAsync
            map = road
            road.setMinZoomPreference(2.0)
            road.uiSettings.isRotateGesturesEnabled = false
            road.uiSettings.isTiltGesturesEnabled = false
            road.addOnCameraMoveStartedListener {
                moving = true
                if (!closed) channel.invokeMethod("moving", null)
            }
            road.addOnCameraMoveListener { overlay.invalidate() }
            road.addOnCameraIdleListener {
                moving = false
                idle()
            }
            // Let MapLibre resolve pan, pinch and double tap before testing the drawn labels.
            road.addOnMapClickListener { point ->
                if (center() == null) return@addOnMapClickListener false
                val id = pins.hit(road.projection.toScreenLocation(point)) ?: return@addOnMapClickListener false
                channel.invokeMethod("select", id)
                true
            }
            val day = context.assets.open("road-style.json").bufferedReader().use { it.readText() }
            road.setStyle(Style.Builder().fromJson(if (night) nightStyle(day) else day)) { style ->
                if (closed) return@setStyle
                style.showBuildings3d(false)
                ready = true
                applyMove()
            }
        }
        owner.lifecycle.addObserver(this)
    }

    private fun applyMove() {
        val road = map ?: return
        if (!ready || !resumed || closed) return
        val target = pending
        if (target != null) {
            road.moveCamera(CameraUpdateFactory.newCameraPosition(target))
            pending = null
        }
        idle()
    }

    private fun center(): List<Double>? {
        if (closed || failed || !resumed || !ready || moving || pending != null ||
            surface.width == 0 || surface.height == 0) return null
        val target = map?.cameraPosition?.target ?: return null
        return listOf(target.latitude, target.longitude)
    }

    private fun idle() {
        val point = center() ?: return
        overlay.invalidate()
        val zoom = map?.cameraPosition?.zoom ?: return
        channel.invokeMethod("idle", point + zoom)
    }

    override fun getView() = host
    override fun onStart(owner: LifecycleOwner) {
        if (!started && !closed) { surface.onStart(); started = true }
    }
    override fun onResume(owner: LifecycleOwner) {
        if (!resumed && !closed) {
            surface.onResume()
            resumed = true
            applyMove()
        }
    }
    override fun onPause(owner: LifecycleOwner) {
        if (resumed) {
            resumed = false
            moving = false
            map?.cancelTransitions()
            surface.onPause()
        }
    }
    override fun onStop(owner: LifecycleOwner) {
        if (started) { surface.onStop(); started = false }
    }
    override fun onDestroy(owner: LifecycleOwner) = dispose()
    override fun dispose() {
        if (closed) return
        closed = true
        owner.lifecycle.removeObserver(this)
        channel.setMethodCallHandler(null)
        onPause(owner)
        onStop(owner)
        map = null
        surface.onDestroy()
        host.removeAllViews()
    }
}

/** Draw directly in screen pixels. No per-price bitmaps, glyph downloads or changes to navigation layers.
 * Reserve space for the selected station first. Crowded locations retain a dot and a list entry. */
internal class FuelPins(night: Boolean, private val dp: Float, fontScale: Float) {
    private class Pin(val id: Int, val point: LatLng, val label: String, val selected: Boolean, val width: Float) {
        val box = RectF()
        var anchor = PointF()
    }

    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = Typeface.DEFAULT_BOLD
        textSize = 16f * dp * fontScale.coerceIn(1f, 1.4f)
        textAlign = Paint.Align.CENTER
    }
    private val ink = Paint(Paint.ANTI_ALIAS_FLAG)
    private val nozzle = Path().apply {
        moveTo(2f,-1f)
        lineTo(4f,-1f)
        quadTo(6f,-1f,6f,1f)
        lineTo(6f,4f)
        cubicTo(6f,6.6f,9f,6.6f,9f,4f)
        lineTo(9f,-3.5f)
        lineTo(5.5f,-7f)
    }

    // Unknown, expired and keyless POIs are still selectable stations.
    // A pump silhouette remains legible even when no price can be shown.
    private fun pump(canvas: Canvas, pin: Pin) {
        val saved = canvas.save()
        canvas.translate(pin.box.centerX(),pin.box.centerY())
        canvas.scale(dp,dp)
        ink.color = if (pin.selected) accentText else accent
        canvas.drawRoundRect(-8f,-9f,3f,8f,1.8f,1.8f,ink)
        canvas.drawRoundRect(-10f,6.5f,5f,9f,.8f,.8f,ink)
        ink.style = Paint.Style.STROKE
        ink.strokeWidth = 1.8f
        canvas.drawPath(nozzle,ink)
        ink.style = Paint.Style.FILL
        canvas.drawCircle(8f,-3.8f,1.9f,ink)
        ink.color = if (pin.selected) accent else background
        canvas.drawRoundRect(-6f,-6.8f,1f,-2.3f,.6f,.6f,ink)
        canvas.restoreToCount(saved)
    }
    private val background = if (night) 0xff1b2431.toInt() else 0xffffffff.toInt()
    private val foreground = if (night) 0xfff3f6fb.toInt() else 0xff122033.toInt()
    private val accent = if (night) 0xff91c5ff.toInt() else 0xff075bc9.toInt()
    private val accentText = if (night) 0xff002f5c.toInt() else 0xffffffff.toInt()
    private val height = text.descent() - text.ascent() + 10 * dp
    private val baseline = height / 2 - (text.ascent() + text.descent()) / 2
    private var pins = emptyList<Pin>()
    private val dots = ArrayList<Pin>()
    private val labels = ArrayList<Pin>()

    fun replace(rows: Any?) {
        dots.clear()
        labels.clear()
        pins = (rows as? List<*>).orEmpty().mapNotNull { item ->
            val row = item as? List<*> ?: return@mapNotNull null
            if (row.size != 5) return@mapNotNull null
            val id = row[0] as? Int ?: return@mapNotNull null
            val lat = (row[1] as? Number)?.toDouble() ?: return@mapNotNull null
            val lon = (row[2] as? Number)?.toDouble() ?: return@mapNotNull null
            val label = row[3] as? String ?: return@mapNotNull null
            if (lat !in -85.0..85.0 || lon !in -180.0..180.0 || label.length !in 1..10) return@mapNotNull null
            Pin(id, LatLng(lat, lon), label, row[4] == true, maxOf(44 * dp, text.measureText(label) + 18 * dp))
        }.sortedByDescending { it.selected }
    }

    fun draw(canvas: Canvas, width: Int, viewport: Int, project: (LatLng) -> PointF) {
        dots.clear()
        labels.clear()
        // The search centre is below every price, even during gestures.
        val x = width * .5f
        val y = viewport * .5f
        ink.color = 0xffcc3917.toInt()
        ink.strokeWidth = 1.5f * dp
        canvas.drawLine(x - 6 * dp,y,x + 6 * dp,y,ink)
        canvas.drawLine(x,y - 6 * dp,x,y + 6 * dp,ink)
        val margin = 3 * dp
        for (pin in pins) {
            val p = project(pin.point)
            if (p.x !in 0f..width.toFloat() || p.y !in 0f..viewport.toFloat()) continue
            pin.anchor = p
            dots.add(pin)
            ink.color = background
            canvas.drawCircle(p.x, p.y, 5 * dp, ink)
            ink.color = accent
            canvas.drawCircle(p.x, p.y, 3.5f * dp, ink)
            val rightmost = width - margin - pin.width
            if (rightmost < margin) continue
            val left = (p.x - pin.width / 2).coerceIn(margin, rightmost)
            val top = if (p.y >= height + 10 * dp + margin) p.y - height - 10 * dp else p.y + 10 * dp
            if (top + height + margin > viewport) continue
            val box = pin.box
            box.set(left, top, left + pin.width, top + height)
            if (labels.none { other ->
                val b = other.box
                b.intersects(box.left - 5 * dp, box.top - 14 * dp, box.right + 5 * dp, box.bottom + 14 * dp)
            }) labels.add(pin)
        }
        for (pin in labels) {
            val box = pin.box
            val p = pin.anchor
            ink.color = accent
            ink.strokeWidth = 3 * dp
            canvas.drawLine(p.x, p.y, p.x.coerceIn(box.left + 6 * dp, box.right - 6 * dp), box.centerY(), ink)
            ink.color = if (pin.selected) accent else background
            canvas.drawRoundRect(box, 10 * dp, 10 * dp, ink)
            ink.color = if (pin.selected) accentText else accent
            ink.style = Paint.Style.STROKE
            ink.strokeWidth = if (pin.selected) 2 * dp else 1.5f * dp
            canvas.drawRoundRect(box, 10 * dp, 10 * dp, ink)
            ink.style = Paint.Style.FILL
            text.color = if (pin.selected) accentText else foreground
            if (pin.label == "–") pump(canvas,pin)
            else canvas.drawText(pin.label, box.centerX(), box.top + baseline, text)
        }
    }

    fun hit(p: PointF): Int? {
        labels.firstOrNull { it.box.contains(p.x, p.y) }?.let { return it.id }
        var best: Int? = null
        var distance = 18 * dp * 18 * dp
        for (pin in dots) {
            val dx = pin.anchor.x - p.x
            val dy = pin.anchor.y - p.y
            val d = dx * dx + dy * dy
            if (d < distance) {
                best = pin.id
                distance = d
            }
        }
        return best
    }
}
