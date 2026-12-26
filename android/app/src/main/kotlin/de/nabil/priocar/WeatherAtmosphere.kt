package de.nabil.priocar

import android.animation.ValueAnimator
import android.graphics.PointF
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngQuad
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.PropertyFactory.rasterFadeDuration
import org.maplibre.android.style.layers.RasterLayer
import org.maplibre.android.style.sources.ImageSource
import kotlin.math.*

/** One instance per surface. A foreground Android view would also colour
 * street names and route cues. Instead this local texture sits above the
 * base map, but below footprints, roads and all navigation layers. */
internal class WeatherAtmosphere {
    companion object {
        const val ID = "drive-atmosphere"
    }

    private val handler = Handler(Looper.getMainLooper())
    private var style: Style? = null
    private var map: MapLibreMap? = null
    private var source: ImageSource? = null
    private var camera: CameraPosition? = null
    // Also used by the vehicle, including cover detected on this map.
    var weather: RoadWeather? = null
        private set
    private var width = 0
    private var height = 0
    // Keep a narrow margin around the screen between moving camera updates.
    private val padX get() = width / 24
    private val padY get() = height / 24
    private var dark = false
    private var fast = true
    private var speed = 0.0
    private var blend = WeatherBlend()
    private var canvas: WeatherCanvas? = null
    private var last = 0L
    private var due = Long.MAX_VALUE
    private var move = false
    private var redraw = false
    private var moving = false
    private var lastProbe = -1000L
    private var lastPoint: RoadPoint? = null
    private var sheltered = false
    private var level = 0
    private var still = false
    private val draw = Runnable {
        due = Long.MAX_VALUE
        try {
            render()
        } catch (_: RuntimeException) {
            // A style can be detached while a posted update is waiting.
            // Never interrupt the map or route because an effect failed.
            clear()
        }
    }

    fun clear() {
        if (style == null) return
        handler.removeCallbacks(draw)
        due = Long.MAX_VALUE
        val old = style
        style = null
        source = null
        map = null
        canvas = null
        weather = null
        camera = null
        blend = WeatherBlend()
        last = 0L
        moving = false
        lastPoint = null
        sheltered = false
        lastProbe = -1000L
        if (old?.isFullyLoaded == true) {
            runCatching { old.removeLayer(ID) }
            runCatching { old.removeSource(ID) }
        }
    }

    fun update(view: MapView, road: MapLibreMap, position: CameraPosition, current: Style?,
               frame: RoadFrame?, night: Boolean) {
        val w = frame?.weather
        if (w == null || !w.current(System.currentTimeMillis()) || position.zoom < 5 ||
            position.target == null || current?.isFullyLoaded != true ||
            view.width < 2 || view.height < 2) {
            clear()
            return
        }
        if (current !== style) clear()
        style = current
        map = road
        val now = SystemClock.uptimeMillis()
        val sizeChanged = width != view.width || height != view.height
        width = view.width
        height = view.height
        if (sizeChanged || camera != position) {
            val previous = camera
            move = true
            if (sizeChanged || previous == null ||
                previous.bearing != position.bearing || previous.tilt != position.tilt ||
                !previous.padding.contentEquals(position.padding)) redraw = true
            camera = position
        }
        val cover = w.covered || mappedCover(road,frame,w,position,now)
        val effective = if (cover == w.covered) w else w.copy(covered = true)
        val pressure = ThermalProbe.level
        val reduced = effective.reducedMotion || pressure >= 2 || !ValueAnimator.areAnimatorsEnabled()
        if (effective != weather || night != dark || pressure != level || reduced != still ||
            fast != frame.performanceMode) redraw = true
        val entering = cover && weather?.covered != true
        weather = effective
        dark = night
        speed = frame.speedMps
        fast = frame.performanceMode
        level = pressure
        still = reduced
        if (move || redraw) schedule(if (entering) now else max(now,last+interval()))
    }

    // Supplement missing route information using already drawn roads only.
    // A crossing above a tunnel is ambiguous. Do not select a level there.
    private fun mappedCover(road: MapLibreMap, frame: RoadFrame, w: RoadWeather,
                            camera: CameraPosition, now: Long): Boolean {
        if (camera.zoom < 14 || w.kindAt(System.currentTimeMillis()) <= 0) {
            sheltered = false
            lastPoint = null
            return false
        }
        val car = frame.pins.firstOrNull { it.id == "car" }?.point ?: return false
        if (now-lastProbe < 450 || car == lastPoint && now-lastProbe < 3000) return sheltered
        lastProbe = now
        lastPoint = car
        sheltered = runCatching {
            val at = road.projection.toScreenLocation(LatLng(car.lat, car.lon))
            if (at.x !in 0f..width.toFloat() || at.y !in 0f..height.toFloat()) return@runCatching false
            val ways = road.queryRenderedFeatures(at,"street","local")
            ways.isNotEmpty() && ways.all { way ->
                fun value(key: String) = way.properties()?.get(key)?.takeIf { it.isJsonPrimitive }?.asString
                value("brunnel") == "tunnel" || value("tunnel") == "yes" ||
                    value("covered") in listOf("yes","arcade","colonnade")
            }
        }.getOrDefault(false)
        return sheltered
    }

    private fun interval() = when {
        still -> 100L
        level > 0 || !fast -> 80L
        else -> 45L
    }

    private fun schedule(at: Long) {
        if (due <= at) return
        if (due != Long.MAX_VALUE) handler.removeCallbacks(draw)
        due = at
        handler.postAtTime(draw,at)
    }

    private fun render() {
        val current = style ?: return
        val road = map ?: return
        val w = weather ?: return
        val pose = camera ?: return
        val now = System.currentTimeMillis()
        val elapsed = SystemClock.uptimeMillis()
        if (!w.current(now) || !current.isFullyLoaded) {
            clear()
            return
        }
        // A thermal change may arrive while the camera and GPS are still.
        val pressure = ThermalProbe.level
        val reduced = w.reducedMotion || pressure >= 2 || !ValueAnimator.areAnimatorsEnabled()
        if (pressure != level || reduced != still) redraw = true
        level = pressure
        still = reduced
        val previous = source
        if (move || previous == null) {
            val projection = road.projection
            fun point(x: Int, y: Int) = projection.fromScreenLocation(PointF(x.toFloat(),y.toFloat()))
            val right = width + padX
            val bottom = height + padY
            val corners = LatLngQuad(point(-padX,-padY),point(right,-padY),
                point(right,bottom),point(-padX,bottom))
            move = false
            if (previous != null) {
                previous.setCoordinates(corners)
            } else {
                if (current.getLayer("footprints") == null) {
                    clear()
                    return
                }
                val first = paint(w,pose,road,now,elapsed)
                val image = ImageSource(ID,corners,first)
                current.addSource(image)
                current.addLayerBelow(RasterLayer(ID,ID).withProperties(rasterFadeDuration(0f)), "footprints")
                source = image
            }
        }
        if (previous != null && (redraw || moving || expired(w,now))) {
            previous.setImage(paint(w,pose,road,now,elapsed))
        }
        last = elapsed
        if (moving) {
            schedule(elapsed+interval())
        } else {
            // Static scenes sleep until a changed pose, new input or expiry.
            var deadline = w.utcMillis+90001L
            if (w.kindUntil > now) deadline = min(deadline,w.kindUntil)
            if (w.rateUntil > now) deadline = min(deadline,w.rateUntil)
            if (w.stationUntil > now) deadline = min(deadline,w.stationUntil)
            schedule(elapsed+max(1L,deadline-now))
        }
    }

    private fun expired(w: RoadWeather, now: Long) =
        w.kindUntil in 1..now || w.rateUntil in 1..now || w.stationUntil in 1..now

    private fun paint(w: RoadWeather, pose: CameraPosition, road: MapLibreMap, now: Long, elapsed: Long): android.graphics.Bitmap {
        redraw = false
        val target = road.projection.toScreenLocation(checkNotNull(pose.target))
        val h = height + 2*padY
        val cx = (target.x.toDouble()+padX)/h
        val cy = (target.y.toDouble()+padY)/h
        val seconds = if (!still && moving) (elapsed-last)/1000.0 else 0.0
        blend.update(w,now,elapsed,pose.bearing,still)
        moving = !still && (blend.wet || blend.moving)
        val sky = WeatherCanvas.Sky(SkyModel.light(w),pose.bearing,pose.tilt,cx,cy,dark,
            blend.cloud,blend.haze,height.toDouble()/h)
        val longSide = when {
            level >= 2 -> 288
            level > 0 || !fast -> 368
            else -> 512
        }
        val painter = canvas ?: WeatherCanvas().also { canvas = it }
        return painter.render(width+2*padX,h,longSide,sky,blend,seconds,speed)
    }
}
