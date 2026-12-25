package de.nabil.priocar

import org.junit.Assert.*
import org.junit.Test

class GlobeProjectionTest {
    private val centre = RoadPoint(0.0,170.0)
    private val flat = RoadPoint(1.0, -170.0)

    @Test fun skyIsNotADestination() {
        assertNull(GlobeProjection.pick(centre, 0.0, 0.0, 1000, 1000, 10f, 20f, flat))
        assertEquals(centre, GlobeProjection.pick(centre, 0.0, 0.0, 1000, 1000, 500f, 500f, flat))
        assertEquals(flat, GlobeProjection.pick(centre, 0.0, 1.7, 1000, 1000, 10f, 20f, flat))
    }

    @Test fun rotateAndCrossTheDateLineWithoutJumping() {
        val east = GlobeProjection.pick(centre, 90.0, 0.0, 1000, 1000, 500f, 285f, flat)!!
        assertEquals(0.0, east.lat, 1e-8)
        assertEquals(-160.0, east.lon, 1e-8)
        val middle = GlobeProjection.pick(centre, 0.0, 1.15, 1000, 1000, 500f, 500f, flat)!!
        assertEquals(.5, middle.lat, 1e-8)
        assertEquals(180.0, kotlin.math.abs(middle.lon), 1e-8)
    }

    @Test fun minimumZoomDependsOnTheAvailableHeightInDensityIndependentPixels() {
        assertEquals(0.0, GlobeProjection.level(1.0, 2048, 2f), 1e-8)
        assertEquals(1.0, GlobeProjection.level(1.0, 1024, 2f), 1e-8)
        assertEquals(0.0, GlobeProjection.level(0.0, 600, 1.5f), 1e-8)
    }
}
