package de.nabil.priocar

import androidx.test.platform.app.InstrumentationRegistry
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

    @Test fun measuredDistrictWallsReceiveLightWithoutBaseMapGeometry() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        assertNull(DistrictWalls.near(RoadPoint(52.52, 13.41), assets))
        val origin = RoadPoint(53.576, 9.951)
        if (BuildConfig.PRIOCAR_LITE) {
            assertNull(DistrictWalls.near(origin, assets))
            assertTrue(FacadeGlow.cast(car, 0.0, size, listOf(wall(7.0))).isNotEmpty())
            return
        }
        val district = checkNotNull(DistrictWalls.near(origin, assets))
        val metres = 111320 * cos(Math.toRadians(origin.lat))
        var candidates = 0
        var illuminated = false
        district.visit(origin, metres, 60.0) { x, y, u, v, bottom, top ->
            val length = hypot(u - x, v - y)
            if (illuminated || length < 4.0 || bottom > .25 || top < 1.8) return@visit
            // A simulated stop six metres in front of this surveyed wall.
            val nx = (v - y) / length
            val ny = (x - u) / length
            val at = RoadPoint(origin.lat + ((y + v) * .5 + ny * 6) / 111320,
                origin.lon + ((x + u) * .5 + nx * 6) / metres)
            val bearing = Math.toDegrees(atan2(-nx, -ny))
            val patches = FacadeGlow.cast(at, bearing, size, emptyList(), districts = district)
            candidates++
            illuminated = patches.any {
                val p = (it.geometry() as Polygon).coordinates()[0][0]
                val a = (p.longitude() - at.lon) * metres
                val b = (p.latitude() - at.lat) * 111320
                abs(a * nx + b * ny + 6.0) < .15
            }
        }
        assertTrue("No measurable facade in test neighbourhood", candidates > 0)
        assertTrue("No lit patch on a measured wall", illuminated)
    }

    @Test fun headingTakesTheShortArcAndRetargetsFromTheRenderedPose() {
        val pose = VehicleHeading()
        pose.turn(352.0, 0, animate = true)
        assertEquals(352.0, pose.at(0), .00001)
        pose.turn(8.0, 100, animate = true)
        assertTrue(pose.moving(150))
        val mid = pose.at(150)
        assertTrue(abs(wrapDegrees(mid)) < 3)
        pose.turn(102.0, 150, animate = true)
        assertEquals(0.0, wrapDegrees(pose.at(150) - mid), .00001)
        assertTrue(pose.at(230) in 5.0..70.0)
        pose.turn(102.0, 300, animate = true)
        assertFalse(pose.moving(400))
        assertEquals(102.0, pose.at(400), .00001)
        pose.turn(285.0, 410, animate = false)
        assertEquals(285.0, pose.at(410), .00001)
    }

    @Test fun highBeamReachesDistantWallsAndTracksTurnsAndMotion() {
        val far = wall(26.0)
        fun cast(bearing: Double, origin: RoadPoint = car) =
            FacadeGlow.cast(origin, bearing, size, listOf(far), highBeam = true)
        fun centre(patches: List<Feature>) = patches.map {
            ((it.geometry() as Polygon).coordinates().first().first().longitude() - car.lon) * east
        }.average()
        assertTrue(FacadeGlow.cast(car, 0.0, size, listOf(far)).isEmpty())
        val straight = cast(0.0)
        assertTrue(straight.isNotEmpty())
        assertTrue(straight.any { it.getNumberProperty("top").toDouble() > 2.0 })
        assertTrue(centre(cast(8.0)) - centre(straight) > 2.0)
        assertTrue(centre(cast(-8.0)) - centre(straight) < -2.0)
        assertEquals(1.5, centre(cast(0.0, car.copy(lon = car.lon + 1.5 / east))) - centre(straight), .6)
        assertTrue(cast(90.0).isEmpty())
        val blocked = FacadeGlow.cast(car, 0.0, size, listOf(far, wall(7.0)), highBeam = true)
        assertTrue(blocked.isNotEmpty())
        assertTrue(blocked.all {
            ((it.geometry() as Polygon).coordinates().first()[0].latitude() - car.lat) * 111320 < 8
        })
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
        val low = wall(5.5, reversed = true).apply { addNumberProperty("render_height", 1.15) }
        val capped = FacadeGlow.cast(car, 0.0, size, listOf(low))
        assertTrue(capped.isNotEmpty())
        assertTrue(capped.all { it.getNumberProperty("top").toDouble() < 1.15 })
        assertTrue(capped.any { it.getNumberProperty("top").toDouble() > 1.0 })
    }

    @Test fun upperFloorsNeitherBlockLowBeamsNorLightUpBelowTheirBase() {
        val bridge = wall(4.0).apply {
            addNumberProperty("render_min_height", 5)
            addNumberProperty("render_height", 124)
        }
        val behind = wall(8.0)
        val lit = FacadeGlow.cast(car, 0.0, size, listOf(bridge, behind))
        assertTrue(lit.isNotEmpty())
        assertEquals(FacadeGlow.cast(car, 0.0, size, listOf(behind)), lit)
        val raised = wall(5.0).apply { addNumberProperty("render_min_height", .75) }
        val patches = FacadeGlow.cast(car, 0.0, size, listOf(raised))
        assertTrue(patches.isNotEmpty())
        assertTrue(patches.all { it.getNumberProperty("base").toDouble() >= .75 })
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
