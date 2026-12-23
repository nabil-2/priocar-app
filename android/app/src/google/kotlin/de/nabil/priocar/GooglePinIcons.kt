package de.nabil.priocar

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.SystemClock
import android.util.LruCache
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.BitmapDescriptor
import com.google.android.gms.maps.model.BitmapDescriptorFactory
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.Marker
import com.google.android.gms.maps.model.MarkerOptions
import kotlin.math.roundToInt

/** Shared by free driving and Google guidance. Google rounds the anchor to
 * a bitmap pixel. Keep the point fixed and move only the billboard above it. */
internal class GooglePinIcons(context: Context, private val map: () -> GoogleMap?) {
    private val source = RoadIcons(context)
    private val scale = context.resources.displayMetrics.density
    private val padding = (CameraBob.MAX_LIFT * scale).roundToInt().coerceAtLeast(1)
    private val cache = LruCache<String, BitmapDescriptor>(64)
    private val cameras = mutableMapOf<String, Target>()
    private val visible = ArrayList<Target>()
    private val bob = CameraBob(::lift)
    private var resumed = false
    private var performance = true
    private var disabled = false
    private var dirty = false
    private var nextBounds = 0L
    private var cursor = 0
    private var remaining = 0
    private var lastPixel = -1

    private class Target(val marker: Marker, var point: LatLng, val height: Int, var pixel: Int)

    private fun icon(pin: RoadPin): BitmapDescriptor {
        cache.get(pin.icon)?.let { return it }
        val original = source.get(pin.icon)
        // The tip is at the bottom of the square. A transparent strip keeps
        // the raised anchor inside [0,1] without changing the triangle's size.
        val bitmap = if (!pin.isCamera) original else {
            Bitmap.createBitmap(original.width, original.height + padding, Bitmap.Config.ARGB_8888).apply {
                density = original.density
                Canvas(this).drawBitmap(original, 0f, 0f, null)
            }
        }
        return BitmapDescriptorFactory.fromBitmap(bitmap).also { cache.put(pin.icon, it) }
    }

    private fun pixel(dp: Float) = (dp * scale).roundToInt().coerceIn(0, padding)

    private fun anchor(height: Int, px: Int) = (height + px).toFloat() / (height + padding)

    private fun anchor(pin: RoadPin) = if (pin.isCamera) {
        anchor(source.get(pin.icon).height, pixel(bob.lift))
    } else pin.anchor.y

    fun add(ready: GoogleMap, pin: RoadPin): Marker? {
        val point = LatLng(pin.point.lat, pin.point.lon)
        val marker = ready.addMarker(MarkerOptions().position(point).flat(false)
            .anchor(.5f, anchor(pin)).icon(icon(pin)).zIndex(pin.level.toFloat())
            .rotation(pin.rotation.toFloat())) ?: return null
        if (pin.isCamera) track(marker, pin, point)
        return marker
    }

    fun changed(marker: Marker, old: RoadPin, pin: RoadPin) {
        if (old.icon != pin.icon) {
            marker.setIcon(icon(pin))
            marker.setAnchor(.5f, anchor(pin))
            if (pin.isCamera) track(marker, pin, LatLng(pin.point.lat, pin.point.lon))
            else if (old.isCamera) forget(pin.id)
        } else if (pin.isCamera && old.point != pin.point) {
            // Preserve the actual pixel from the last successful anchor write.
            cameras[pin.id]?.point = LatLng(pin.point.lat, pin.point.lon)
            dirty = true
        }
    }

    private fun track(marker: Marker, pin: RoadPin, point: LatLng) {
        cameras[pin.id] = Target(marker, point, source.get(pin.icon).height, pixel(bob.lift))
        dirty = true
    }

    fun forget(id: String) {
        if (cameras.remove(id) != null) dirty = true
    }

    fun update(performanceMode: Boolean) {
        performance = performanceMode
        if (dirty) {
            visible.clear()
            remaining = 0
            dirty = cameras.isNotEmpty()
        }
        if (!disabled) bob.update(resumed && cameras.isNotEmpty(), performance)
    }

    fun resume() {
        resumed = true
        dirty = true
        update(performance)
        lift(bob.lift)
    }

    fun pause() {
        resumed = false
        visible.clear()
        if (!disabled) bob.update(false)
    }

    private fun lift(dp: Float) {
        if (!resumed || disabled || cameras.isEmpty()) return
        val px = pixel(dp)
        if (!dirty && lastPixel == px && remaining == 0) return
        val now = SystemClock.uptimeMillis()
        if (dirty || (cameras.size > 12 && now >= nextBounds)) {
            // A long route can contain hundreds of warnings. Sample one
            // bounding box, never issue a projection call for every marker.
            val bounds = if (cameras.size <= 12) null else runCatching {
                map()?.projection?.visibleRegion?.latLngBounds
            }.getOrNull()
            nextBounds = now + 250L
            visible.clear()
            for (target in cameras.values) {
                if (bounds == null || bounds.contains(target.point)) visible.add(target)
            }
            dirty = false
            remaining = visible.size
        }
        if (lastPixel != px) {
            lastPixel = px
            remaining = visible.size
        }
        // Spread dense overviews across frames, keeping the cursor when
        // the lift changes so the tail of a long list is never starved.
        var budget = if (performance) 32 else 16
        while (remaining > 0 && budget > 0) {
            if (cursor >= visible.size) cursor = 0
            val target = visible[cursor++]
            remaining--
            if (target.pixel == px) continue
            try {
                target.marker.setAnchor(.5f, anchor(target.height, px))
            } catch (_: RuntimeException) {
                // A renderer going away must never end turn-by-turn guidance.
                disabled = true
                bob.destroy()
                visible.clear()
                return
            }
            target.pixel = px
            budget--
        }
    }

    fun trim() = cache.evictAll()

    fun destroy() {
        disabled = true
        bob.destroy()
        cameras.clear()
        visible.clear()
        trim()
    }
}
