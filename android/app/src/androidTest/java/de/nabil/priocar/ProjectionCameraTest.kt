package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class ProjectionCameraTest {
    private val start = RoadPoint(53.55, 9.96)
    private val here = RoadPoint(53.54, 10.02)
    private val goal = RoadPoint(53.541, 10.027)
    private val first = RoadCamera(start, 17.0, 94.0, 50.0, ahead = true, animate = false)
    private val next = RoadCamera(here, 16.3, 83.0, 48.0, ahead = true, animate = true)

    private fun ProjectionCamera.frame(fix: RoadCamera = next) = camera(fix, 560f, 304f)

    @Test fun changingZoomKeepsTheNextFixAndDoesNotFreezeTheBearingOrTilt() {
        val controls = ProjectionCamera()
        controls.zoom(first, 1.0)
        assertEquals(next.copy(zoom = 18.0), controls.frame())
        controls.zoom(controls.frame(), -.75)
        assertEquals(first.copy(zoom = 17.25), controls.frame(first))
        controls.recenter(resetZoom = false) // New route
        assertEquals(next.copy(zoom = 17.25), controls.frame())
        controls.zoom(controls.frame(), Double.NaN)
        assertEquals(17.25, controls.frame().zoom, 0.0)
        controls.zoom(controls.frame(), 100.0)
        assertEquals(21.0, controls.frame().zoom, 0.0)
        controls.zoom(controls.frame(), -100.0)
        assertEquals(5.0, controls.frame().zoom, 0.0)
        assertTrue(controls.following)
        controls.recenter(resetZoom = true)
        assertEquals(next, controls.frame())
    }

    @Test fun aPinchCancelsScrollNoiseButTheNextDragIsAcceptedImmediately() {
        val drag = ProjectionDrag()
        assertFalse(drag.add(0f, 0f, 1, 6f))
        assertFalse(drag.add(Float.NaN, 26f, 2, 6f))
        assertFalse(drag.add(3f, -2f, 3, 6f))
        assertFalse(drag.add(4f, -2f, 503, 6f))
        assertTrue(drag.add(4f, -2f, 510, 6f))
        drag.clear() // Same gesture emits a scale before the first pan.
        assertNull(drag.take())
        assertTrue(drag.add(-35f, 18f, 512, 6f))
        assertEquals(-35f to 18f, drag.take())
        assertNull(drag.take())
    }

    @Test fun onlyAValidPanFreezesTheCameraAndZoomInBrowseStaysIndependent() {
        val controls = ProjectionCamera()
        controls.routes(listOf(start, here, goal), listOf(here, goal))
        controls.zoom(first, 1.0)
        val current = controls.frame(first)
        controls.pan(current, RoadPoint(Double.NaN, 0.0))
        assertTrue(controls.following)
        controls.pan(current, goal)
        assertTrue(controls.detached)
        assertFalse(controls.following)
        assertEquals(CarMapAction.FOLLOW, controls.action)
        assertEquals(current.copy(target = goal), controls.frame())
        controls.zoom(controls.frame(), -1.0)
        assertEquals(17.0, controls.frame().zoom, 0.0)
        assertEquals(goal, controls.frame().target)
        controls.cycle()
        assertEquals(next.copy(zoom = 18.0), controls.frame())
        assertEquals(CarMapAction.FULL, controls.action)
    }

    @Test fun theCompleteRouteSurvivesATailOnlyUpdateAndReturningRestores3D() {
        val frames = RoadFrames()
        val path = doubleArrayOf(start.lat, start.lon, here.lat, here.lon, goal.lat, goal.lon)
        frames.decode(mapOf("path" to path))
        val tail = frames.decode(mapOf("tail" to listOf(2, here.lat, here.lon)))
        assertEquals(listOf(start, here, goal), frames.fullRoute)
        assertEquals(listOf(here, goal), tail.route)
        val controls = ProjectionCamera()
        controls.zoom(first, .5)
        controls.routes(frames.fullRoute, tail.route)
        controls.cycle()
        assertTrue(controls.overview)
        assertEquals(CarMapAction.REMAINING, controls.action)
        assertSame(frames.fullRoute, controls.route)
        val overview = controls.frame()
        assertEquals(0.0, overview.bearing, 0.0)
        assertEquals(0.0, overview.tilt, 0.0)
        assertFalse(overview.ahead)
        assertEquals((start.lon + goal.lon) / 2, overview.target.lon, 1e-8)
        controls.cycle()
        assertSame(tail.route, controls.route)
        assertEquals(CarMapAction.FOLLOW, controls.action)
        assertTrue(controls.frame().zoom > overview.zoom)
        val previous = controls.frame()
        controls.routes(frames.fullRoute, listOf(RoadPoint(53.5405, 10.025), goal))
        assertTrue(controls.frame().zoom > previous.zoom)
        controls.cycle()
        assertTrue(controls.following)
        assertEquals(next.copy(zoom = 17.5), controls.frame())
    }

    @Test fun wideOverviewLeavesRoomForTheCarAndItsLightAtBothEdges() {
        val controls = ProjectionCamera()
        val west = RoadPoint(53.5475, 9.987)
        val east = RoadPoint(53.5475, 9.992)
        val path = listOf(west, east)
        controls.routes(path, path)
        controls.cycle()
        for (width in listOf(600f, 653f)) {
            val camera = controls.camera(next, width, 406f)
            val extent = 256 * Math.pow(2.0, camera.zoom) * (east.lon - west.lon) / 360.0
            assertTrue("Car at the edge for width $width", (width - extent) / 2 >= 60.0)
        }
    }

    @Test fun routeFitUsesTheShortWorldCopyAndAccountsForResizing() {
        val route = listOf(RoadPoint(10.0, 179.9), RoadPoint(10.0, -179.9))
        val controls = ProjectionCamera()
        controls.routes(route, route)
        controls.cycle()
        val wide = controls.frame()
        assertTrue(kotlin.math.abs(wide.target.lon) > 179.99)
        assertTrue(wide.zoom > 10)
        assertTrue(controls.camera(next, 212f, 270f).zoom < wide.zoom)
        controls.routes(emptyList(), emptyList())
        assertTrue(controls.following)
        assertSame(next, controls.frame())
    }

    @Test fun projectionHostCyclesTheMapWithoutRequiringAPhysicalSurface() {
        val harness = InstrumentationRegistry.getInstrumentation()
        harness.runOnMainSync {
            val map = ProjectionMap(harness.targetContext)
            try {
                val road = RoadFrame(next, emptyList(), listOf(here, goal))
                map.update(road, null, false, false, listOf(start, here, goal))
                assertEquals(CarMapAction.FULL, map.mapAction)
                map.onScale(1f, 1f, 1.25f)
                map.zoom(-1.0)
                assertEquals(CarMapAction.FULL, map.mapAction)
                map.cycle()
                assertEquals(CarMapAction.REMAINING, map.mapAction)
                map.cycle()
                assertEquals(CarMapAction.FOLLOW, map.mapAction)
                map.cycle()
                assertEquals(CarMapAction.FULL, map.mapAction)
                map.update(null, null, true)
                assertEquals(CarMapAction.FOLLOW, map.mapAction)
            } finally {
                map.close()
            }
        }
    }
}
