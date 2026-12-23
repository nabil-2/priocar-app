package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Rect
import android.util.Log
import org.maplibre.android.camera.CameraPosition
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/** Matched views from AvatarFilmTest, using the ordinary orbit and one drag. */
internal class LandCruiserRoof {
    data class Shot(val ms: Long, val label: String, val paint: Int = 0, val doors: Int = 0)

    // The paint catalogue sends zero for the original sand finish.
    val shots = listOf(
        Shot(200, "start"),
        Shot(2050, "orbit-1"),
        Shot(3900, "orbit-2"),
        Shot(7450, "orbit-3"),
        Shot(8950, "orbit-4"),
        Shot(9300, "sand"),
        Shot(9800, "black", 0x14161b),
        Shot(10300, "white", 0xf3f5f9),
        Shot(10800, "red", 0xed1120),
        Shot(11300, "ocean", 0x1664b1),
        Shot(11800, "green", 0x087952),
        Shot(12300, "open", 0x087952, 31)
    )

    private var crop: Rect? = null
    private var frontRows = 0
    private var rearRows = 0
    private val samples = linkedMapOf<String, IntArray>()
    private var shut: IntArray? = null

    fun observe(shot: Shot, camera: CameraPosition, car: AvatarView) {
        val angle = wrapDegrees(camera.bearing - 104.65)
        if (shot.label.startsWith("orbit-")) {
            val expected = VehicleCamera.orbit((shot.ms - shots.first().ms) / 1000.0)
            check(abs(wrapDegrees(angle - expected)) < .3 && camera.tilt > 55) {
                "Wrong orbit angle at $shot, $camera"
            }
            return
        }
        check(abs(angle) < .3 && camera.tilt in 15.0..19.0) { "Lost high rear view at $shot, $camera" }
        if (crop != null) return

        // With the bonnet up, the clockwise print spans 2.34 m along +Z
        // and .78 m across X. Project its ends independently through the
        // body.vert lens. The tail end is closer and wider on screen.
        val dimensions = VehicleCamera.sizes.getValue("lc70")
        val scale = VehicleCamera.pixelsPerMetre(checkNotNull(camera.target).latitude,
            camera.zoom + 1, car.resources.displayMetrics.density)
        val pitch = Math.toRadians(camera.tilt)
        val rise = 1.94 - dimensions.midHeight
        val perspective = minOf(.2, scale * dimensions.length / (3 * car.rootView.height))
        fun ppm(z: Double): Double {
            val depth = rise * cos(pitch) + z * sin(pitch)
            return scale / (1 - 2 * perspective * depth / dimensions.length)
        }
        val x = car.x + car.width / 2.0
        val y = car.y + car.height / 2.0
        fun row(z: Double) = (y + (z * cos(pitch) - rise * sin(pitch)) * ppm(z)).roundToInt()
        val front = .706 - 1.17
        val rear = .706 + 1.17
        val halfWidth = .44 * ppm(rear)
        val area = Rect((x - halfWidth).roundToInt(), row(front - .06),
            (x + halfWidth).roundToInt(), row(rear + .06))
        crop = area
        frontRows = row(front + .10) - area.top
        rearRows = area.bottom - row(rear - .10)
    }

    private fun luma(c: Int) =
        (54 * (c ushr 16 and 255) + 183 * (c ushr 8 and 255) + 19 * (c and 255)) shr 8

    fun sample(shot: Shot, bitmap: Bitmap) {
        val area = crop ?: return
        val pixels = IntArray(area.width() * area.height())
        bitmap.getPixels(pixels, 0, area.width(), area.left, area.top, area.width(), area.height())
        samples[shot.label] = pixels
        if (shot.label == "green") shut = IntArray(bitmap.width * bitmap.height).also {
            bitmap.getPixels(it, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        }
        if (shot.doors != 0) {
            val before = checkNotNull(shut)
            var changed = 0
            for (y in 0 until bitmap.height step 5) for (x in 0 until bitmap.width step 5) {
                if (abs(luma(bitmap.getPixel(x, y)) - luma(before[y * bitmap.width + x])) > 25) changed++
            }
            check(changed > 150) { "Open doors did not change the vehicle silhouette" }
        }
    }

    fun verify() {
        // On identical poses only the lettering gets much brighter as the
        // body changes from sand to black. Reuse those same pixels on all
        // other paints, under both lights and after opening every door.
        val sand = samples.getValue("sand")
        val black = samples.getValue("black")
        val ink = sand.indices.filter { luma(black[it]) - luma(sand[it]) > 40 }
        val panel = sand.indices.filter { luma(sand[it]) - luma(black[it]) > 40 }
        val stroke = ink.filter { luma(black[it]) - luma(sand[it]) > 125 }
        val width = checkNotNull(crop).width()
        val front = stroke.filter { it < width * frontRows }
        val rear = stroke.filter { it >= sand.size - width * rearRows }
        Log.i("AvatarRoof", "crop=$crop ink=${ink.size} panel=${panel.size} ends=${front.size}/${rear.size}")
        check(ink.size > sand.size / 10 && panel.size > sand.size / 3 &&
            front.size > width * frontRows / 50 && rear.size > width * rearRows / 50 &&
            ink.any { it % width < width / 6 } && ink.any { it % width > width * 5 / 6 }) {
            "Missing or clipped roof lettering in $crop"
        }
        val finishes = mutableListOf<List<Int>>()
        for ((label, pixels) in samples) {
            fun rgb(region: List<Int>) = listOf(16, 8, 0).map { shift ->
                region.sumOf { pixels[it] ushr shift and 255 } / region.size
            }
            val letters = rgb(stroke)
            val paint = rgb(panel)
            val contrast = ink.sumOf { luma(pixels[it]) } / ink.size -
                panel.sumOf { luma(pixels[it]) } / panel.size
            Log.i("AvatarRoof", "$label ink=$letters panel=$paint luma difference=$contrast")
            val dark = label == "sand" || label == "white"
            for (end in listOf(front, rear)) {
                val difference = end.sumOf { luma(pixels[it]) } / end.size -
                    panel.sumOf { luma(pixels[it]) } / panel.size
                check(if (dark) difference < -25 else difference > 25) {
                    "Lost roof lettering at ${if (end === front) "front" else "rear"} on $label"
                }
            }
            // Allow for highlights, shading and antialiasing into the body colour.
            check(if (dark) contrast < -25 && letters.max() < 125
                else contrast > 25 && letters.min() > 145 && letters[0] + 12 >= letters[2]) {
                "Insufficient or inverted roof contrast on $label ($contrast)"
            }
            if (label == "open") continue
            check(finishes.none { prior -> paint.indices.all { abs(paint[it] - prior[it]) < 10 } }) {
                "$label reused a previous finish ($paint)"
            }
            finishes.add(paint)
        }
    }
}
