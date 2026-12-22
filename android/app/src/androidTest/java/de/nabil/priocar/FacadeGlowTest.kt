package de.nabil.priocar

import org.junit.Assert.*
import org.junit.Test
import org.maplibre.geojson.Feature
import org.maplibre.geojson.Point
import org.maplibre.geojson.Polygon
import kotlin.math.*

class FacadeGlowTest {
    private val car = RoadPoint(53.55, 10.0)
    private val size = VehicleCamera.sizes.getValue("golf6r")
    private val east = 111320 * cos(Math.toRadians(car.lat))

    private fun wall(y: Double, offset: Double = 0.0, reversed: Boolean = false): Feature {
        fun point(x: Double, dy: Double) = Point.fromLngLat(
            car.lon + (offset + x) / east, car.lat + (y + dy) / 111320)
        val ring = listOf(point(-8.0, 0.0), point(8.0, 0.0), point(8.0, 2.0),
            point(-8.0, 2.0), point(-8.0, 0.0))
        return Feature.fromGeometry(Polygon.fromLngLats(listOf(if (reversed) ring.reversed() else ring)))
    }

    @Test fun measuredOffWinsOverNightFallback() {
        assertTrue(FacadeGlow.dipped(0))
        assertTrue(FacadeGlow.dipped(24))
        assertFalse(FacadeGlow.dipped(16))
        assertFalse(FacadeGlow.dipped(23))
        assertFalse(FacadeGlow.dipped(-1))
    }

    @Test fun patchesOnlyTouchTheNearestFacingWall() {
        val near = wall(5.5)
        val lit = FacadeGlow.cast(car, 0.0, size, listOf(wall(9.0), near, near))
        assertTrue(lit.isNotEmpty())
        assertEquals(FacadeGlow.cast(car, 0.0, size, listOf(near)).size, lit.size)
        assertTrue(lit.map { it.getStringProperty("tint") }.distinct().size > 5)
        assertTrue(lit.all { it.getNumberProperty("top").toDouble() <= 1.8 })
        for (f in lit) for (p in (f.geometry() as Polygon).coordinates().first()) {
            assertEquals(5.5, (p.latitude() - car.lat) * 111320, .05)
            assertTrue(abs((p.longitude() - car.lon) * east) < 2.6)
        }
        val low = wall(5.5, reversed = true).apply { addNumberProperty("render_height", 2) }
        val capped = FacadeGlow.cast(car, 0.0, size, listOf(low))
        assertTrue(capped.isNotEmpty())
        assertTrue(capped.all { it.getNumberProperty("top").toDouble() < .84 })
    }

    @Test fun directionDistanceAndInvalidFeaturesDoNotCausePhantomLights() {
        val hidden = wall(6.0).apply { addBooleanProperty("hide_3d", true) }
        val outside = listOf(wall(6.0, 13.0), wall(-7.0), wall(16.0), hidden)
        assertTrue(FacadeGlow.cast(car, 0.0, size, outside).isEmpty())
        assertTrue(FacadeGlow.cast(car, 180.0, size, outside).isNotEmpty())
        assertTrue(FacadeGlow.cast(car, Double.NaN, size, outside).isEmpty())
        assertTrue(FacadeGlow.cast(car.copy(lat = 90.0), 180.0, size, outside).isEmpty())
    }
}
