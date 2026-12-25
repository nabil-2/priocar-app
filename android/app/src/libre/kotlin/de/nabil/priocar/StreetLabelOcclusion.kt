package de.nabil.priocar

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.util.DisplayMetrics
import kotlin.math.cos
import kotlin.math.sin
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression.*
import org.maplibre.android.style.layers.PropertyFactory.*
import org.maplibre.android.style.layers.SymbolLayer
import org.maplibre.android.style.sources.GeoJsonSource

/**
 * Drawing roads before buildings hides road paint, but the same depth test can
 * leave half a street name. Reserve space at building edges in MapLibre's own
 * symbol collision index, so it can reject the whole word before drawing it.
 * The boxes follow the vector tile as the camera moves. No feature queries,
 * pixel readback, or shadow copy of the map is needed.
 */
internal class StreetLabelOcclusion(private val style: Style, private val assets: AssetManager) {
    private val layers = mutableListOf<SymbolLayer>()
    private var enabled = false
    private var scale = 0.0

    fun update(active: Boolean, tilt: Double, latitude: Double) {
        if (!active && !enabled) return
        val factor = projectedScale(tilt, latitude)
        if (layers.isEmpty()) {
            // A fully transparent sprite supplies the shape for placement only.
            // At high zoom it grows with the building, not the label font.
            val sprite = Bitmap.createBitmap(8, HEIGHT, Bitmap.Config.ARGB_8888)
            sprite.density = DisplayMetrics.DENSITY_DEFAULT
            style.addImage(ID, sprite)
            fun install(layer: SymbolLayer) {
                layer.minZoom = 14f
                layer.maxZoom = 19.1f
                layer.setProperties(iconImage(ID), iconAnchor("bottom"),
                    iconPitchAlignment("viewport"), iconRotationAlignment("viewport"),
                    iconAllowOverlap(true), iconIgnorePlacement(false), iconPadding(3f),
                    iconSize(size(factor)), iconOpacity(0f))
                style.addLayerAbove(layer, "road-names")
                layers += layer
            }
            install(SymbolLayer(ID, "streets").withSourceLayer("building").withProperties(
                symbolPlacement("line"), symbolSpacing(26f)))
            // A church spire can rise much higher than the vector building.
            // Include the actual high points of the shipped 3D meshes.
            if (style.getLayer(CityLandmarks.ID) != null) {
                val data = clearance ?: run {
                    // The extended pack includes the same tour anchors and
                    // sparsely sampled rooflines of buildings above 40 m.
                    val enhanced = if (CityLandmarks.coverage(assets) != null) {
                        runCatching { assets.open("landmarks/region/clearance.json") }.getOrNull()
                    } else null
                    (enhanced ?: assets.open("landmarks/clearance.json"))
                        .bufferedReader().use { it.readText() }.also { clearance = it }
                }
                style.addSource(GeoJsonSource(LANDMARKS, data))
                install(SymbolLayer(LANDMARKS, LANDMARKS))
            }
            scale = factor
        } else {
            // Updating a layout property reparses symbol buckets. Keep it
            // stable during an orbit, zoom and small pitch corrections.
            if (active && factor !in scale * .62..scale * 1.6) {
                layers.forEach { it.setProperties(iconSize(size(factor))) }
                scale = factor
            }
            if (active != enabled) {
                val state = visibility(if (active) "visible" else "none")
                layers.forEach { it.setProperties(state) }
            }
        }
        enabled = active
    }

    companion object {
        const val ID = "building-clearance"
        private const val LANDMARKS = "landmark-clearance"
        private var clearance: String? = null
        private const val HEIGHT = 24

        // Logical pixels per vertical metre at z17, using a 512 px tile.
        // Even when looking straight down, perspective pushes roofs away
        // from the screen centre. Reserve a small margin at ground level.
        internal fun projectedScale(tilt: Double, latitude: Double) =
            sin(Math.toRadians(tilt.coerceAtLeast(9.0))) * 512 * 131072 /
                (40075016.68557849 * cos(Math.toRadians(latitude)).coerceAtLeast(.1))

        private fun size(scale: Double): org.maplibre.android.style.expressions.Expression {
            val metres = min(literal(280), max(literal(9), number(get("render_height"), literal(9))))
            // Native symbol boxes use the next integral tile zoom for sizing.
            return interpolate(exponential(2), zoom(),
                stop(14, product(metres, literal(scale / (16 * HEIGHT)))),
                stop(20, product(metres, literal(4 * scale / HEIGHT))))
        }
    }
}
