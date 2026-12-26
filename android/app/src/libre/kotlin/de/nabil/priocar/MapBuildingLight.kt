package de.nabil.priocar

import android.os.Handler
import android.os.Looper
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.light.Light
import org.maplibre.android.style.light.Position

/** Main-thread binding owned by just one map. No lighting work per building,
 * no frame clock, and no global state shared between phone and projection. */
internal class MapBuildingLight {
    private class Original(light: Light) {
        private val anchor = light.anchor
        private val position = light.position
        private val color = light.color
        private val intensity = light.intensity

        fun restore(light: Light) {
            light.setAnchor(anchor)
            light.setPosition(position)
            light.setColor(color)
            light.setIntensity(intensity)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var style: Style? = null
    private var road: MapLibreMap? = null
    private var frames: FlagFrames? = null
    private var original: Original? = null
    private var weather: RoadWeather? = null
    private var night = false
    private var applied = 0L
    private var expiry = 0L
    private val timeout = Runnable { apply(System.currentTimeMillis()) }

    fun clear() {
        val old = style ?: return
        handler.removeCallbacks(timeout)
        frames?.daylight = null
        // A style replacement may already have detached the previous Light.
        runCatching {
            if (old.isFullyLoaded) {
                old.light?.let { original?.restore(it) }
                road?.triggerRepaint()
            }
        }
        original = null
        style = null
        road = null
        frames = null
        weather = null
    }

    fun update(map: MapLibreMap, current: Style?, models: FlagFrames?, w: RoadWeather?, dark: Boolean) {
        if (w == null || current == null) {
            clear()
            return
        }
        val now = System.currentTimeMillis()
        if (style === current && weather === w && frames === models && dark == night &&
            now >= applied && now < expiry) return
        if (style !== current || frames !== models) clear()
        if (!w.current(now) || !current.isFullyLoaded) {
            clear()
            return
        }
        style = current
        road = map
        frames = models
        weather = w
        night = dark
        apply(now)
    }

    private fun apply(now: Long) {
        val current = style ?: return
        val w = weather ?: return
        val sample = BuildingLight.sample(w, now, night)
        if (sample == null || !current.isFullyLoaded) {
            clear()
            return
        }
        handler.removeCallbacks(timeout)
        applied = now
        expiry = BuildingLight.nextExpiry(w, now)
        handler.postDelayed(timeout, expiry - now)
        frames?.daylight = sample.asUniforms()
        runCatching {
            current.light?.let { light ->
                if (original == null) original = Original(light)
                light.setAnchor("map")
                light.setPosition(Position.fromPosition(1.5f, sample.azimuth.toFloat(), sample.polar.toFloat()))
                light.setColor(sample.color)
                light.setIntensity(sample.intensity)
            }
            road?.triggerRepaint()
        }.onFailure { clear() }
    }
}
