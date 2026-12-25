package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlin.math.abs
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CameraPathTest {
    private val here = MapAim(RoadPoint(53.55, 10.0), 17.0, 350.0, 50.0, 120.0, 0.0)

    @Test fun globeAndLongRouteFlightsDoNotJumpAtEitherEnd() {
        for (zoom in listOf(1.0, 2.0)) {
            val wide = here.copy(point = RoadPoint(14.0, -55.0), zoom = zoom)
            val outward = CameraPath(here, wide, 400.0)
            val inward = CameraPath(wide, here, 400.0)
            assertEquals(zoom, outward.at(.99999).zoom, .001)
            assertEquals(zoom, inward.at(.00001).zoom, .001)
        }
    }

    @Test fun followDurationTracksEachDisplayWithoutAddingLagAtFourHertz() {
        val phone = FollowTiming()
        val car = FollowTiming()
        for (i in 0L..10L) {
            assertEquals(220L, phone.duration(i * 250L))
            assertEquals(if (i == 0L) 220L else 440L, car.duration(i * 500L))
        }
        assertEquals(220L, car.duration(5250L))
        assertEquals(88L, phone.duration(2600L))
    }

    @Test fun followTimingIgnoresBatchesAndResetsAfterAnInterruption() {
        val timing = FollowTiming()
        timing.duration(0)
        assertEquals(220L, timing.duration(250))
        assertEquals(220L, timing.duration(260))
        assertEquals(220L, timing.duration(500))
        assertTrue(timing.duration(1000) in 221L..439L)
        assertEquals(440L, timing.duration(2000))
        assertEquals(220L, timing.duration(5000))
        assertEquals(48L, timing.duration(5050))
        timing.reset()
        assertEquals(220L, timing.duration(5150))
    }

    @Test fun smallGPSMovesKeepStreetScaleAndLargeMovesPullBack() {
        val near = CameraPath(here, here.copy(point = RoadPoint(53.55002, 10.00005)), 400.0)
        val far = CameraPath(here, here.copy(point = RoadPoint(53.55, 10.03)), 400.0)
        assertTrue(near.smallStep)
        assertFalse(far.smallStep)
        assertTrue(near.durationMs < far.durationMs)
        assertEquals(17.0, near.at(.5).zoom, .001)
        assertTrue(far.at(.5).zoom < 15)
        assertEquals(10.015, far.at(.5).point.lon, 1e-8)
        assertEquals(here, far.at(0.0))
        assertEquals(far.end, far.at(1.0))
    }

    @Test fun zoomInPlaceAndAllFourInsetsInterpolateTogether() {
        val goal = here.copy(zoom = 11.0, tilt = 0.0, bearing = 10.0, top = 0.0,
            left = 64.0, right = 54.0, bottom = 22.0)
        val middle = CameraPath(here, goal, 400.0).at(.5)
        assertEquals(14.0, middle.zoom, 1e-9)
        assertEquals(0.0, wrapDegrees(middle.bearing), 1e-9)
        assertEquals(here.point.lat, middle.point.lat, 1e-9)
        assertEquals(25.0, middle.tilt, 1e-9)
        assertEquals(60.0, middle.top, 1e-9)
        assertEquals(32.0, middle.left, 1e-9)
        assertEquals(27.0, middle.right, 1e-9)
        assertEquals(11.0, middle.bottom, 1e-9)
    }

    @Test fun polarAndTranscontinentalFlightsAreFiniteAndReversible() {
        for (pair in listOf(
            RoadPoint(84.9, 179.99) to RoadPoint(84.84, -179.95),
            RoadPoint(-33.87, 151.1) to RoadPoint(53.55, 9.99)
        )) {
            val a = here.copy(point = pair.first, zoom = 21.0)
            val b = here.copy(point = pair.second, zoom = 13.0)
            val out = CameraPath(a, b, 355.0)
            val back = CameraPath(b, a, 355.0)
            assertTrue(out.durationMs in 360L..1650L)
            for (step in 0..100) {
                val p = out.at(step * .01)
                val reverse = back.at(1 - step * .01)
                assertTrue(p.zoom in 3.0..21.000001 && p.point.lat in -85.1..85.1)
                assertEquals(p.zoom, reverse.zoom, 1e-6)
                assertEquals(p.point.lon, reverse.point.lon, 1e-6)
                assertEquals(p.point.lat, reverse.point.lat, 1e-6)
                if (a.point.lat > 84) assertTrue(abs(p.point.lon) > 179)
            }
        }
    }
}
