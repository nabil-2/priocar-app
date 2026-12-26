package de.nabil.priocar

import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Rect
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

    @Test fun changingOnlyTheAccessLinksUpdatesBothOverviewBoundsButNotTheRoute() {
        val controls = ProjectionCamera()
        val a = RoadPoint(53.5, 10.0)
        val b = RoadPoint(53.5005, 10.0)
        val c = RoadPoint(53.501, 10.0)
        val destination = c.copy(lon = 10.009)
        val start = a.copy(lon = 9.994)
        val full = listOf(a, b, c)
        val tail = listOf(b, c)
        controls.routes(full, tail)
        controls.cycle()
        val initial = controls.frame()
        val end = listOf(destination, c)
        controls.routes(full, tail, listOf(listOf(start, a), end))
        val expanded = controls.frame()
        assertSame(full, controls.route)
        assertEquals(10.0015, expanded.target.lon, 1e-8)
        assertTrue(expanded.zoom < initial.zoom)
        controls.cycle()
        controls.routes(full, tail, listOf(end))
        val remaining = controls.frame()
        assertSame(tail, controls.route)
        assertEquals(10.0045, remaining.target.lon, 1e-8)
        controls.routes(full, tail, listOf(listOf(c.copy(lon = 10.006), c)))
        assertEquals(10.003, controls.frame().target.lon, 1e-8)
        controls.routes(full, tail)
        assertEquals(10.0, controls.frame().target.lon, 1e-8)
    }

    @Test fun postedLimitUsesKmhAndRejectsBadOrMismatchedValues() {
        fun limit(kmh: Any?, mph: Any? = null) =
            ProjectionLimit.read(mapOf("roadLimitKmh" to kmh, "roadLimitMph" to mph))
        assertEquals(ProjectionLimit(1), limit(1))
        assertEquals(ProjectionLimit(300), limit(300L))
        assertEquals(ProjectionLimit(48), limit(48, 30L))
        assertEquals(ProjectionLimit(298), limit(298, 185))
        for (invalid in listOf(null, 0, -1, 301, Long.MAX_VALUE, "50", 30.5)) {
            assertNull(limit(invalid))
        }
        for (invalid in listOf(0, -1, 186, "30", 30.5, 50)) assertNull(limit(48, invalid))
        assertNull(limit(null, 30))
        assertNull(ProjectionLimit.read(mapOf("kmh" to 35, "speedMps" to 14.0)))
    }

    @Test fun signClearsIndependentlyAndLeavesCompactWarningsAndViewportUntouched() {
        val harness = InstrumentationRegistry.getInstrumentation()
        harness.runOnMainSync {
            val context = harness.targetContext.createConfigurationContext(Configuration().apply { densityDpi = 160 })
            val overlay = MapOverlay(context)
            overlay.layout(0, 0, 320, 220)
            val safe = Rect(65, 17, 275, 193)
            overlay.insets(safe)
            val live = PanelFrame("red", 116, "max", 25, 1200, "Testweg", 45.0)
            val bitmap = Bitmap.createBitmap(320, 220, Bitmap.Config.ARGB_8888)
            try {
                for (panel in listOf(null, live)) {
                    fun draw(limit: ProjectionLimit?): IntArray {
                        overlay.status(true, panel, panel != null, limit)
                        bitmap.eraseColor(0)
                        overlay.draw(Canvas(bitmap))
                        return IntArray(320 * 220).also { bitmap.getPixels(it, 0, 320, 0, 0, 320, 220) }
                    }
                    val plain = draw(null)
                    val viewport = overlay.viewport()
                    val highway = draw(ProjectionLimit(120))
                    val urban = draw(ProjectionLimit(30))
                    assertEquals(viewport, overlay.viewport())
                    val changed = highway.indices.filter { highway[it] != plain[it] || urban[it] != plain[it] }
                    assertTrue(changed.size > 1100)
                    assertTrue(changed.all {
                        val x = it % 320
                        val y = it / 320
                        safe.contains(x, y) && x < safe.left + 55 &&
                            y > safe.top + 85 && y < viewport.bottom
                    })
                    assertFalse(highway.contentEquals(urban))
                    assertArrayEquals(plain, draw(null))
                    draw(ProjectionLimit(30))
                    overlay.failed(true)
                    val failed = draw(ProjectionLimit(30))
                    assertArrayEquals(failed, draw(null))
                    overlay.failed(false)
                }
            } finally {
                bitmap.recycle()
            }
        }
    }

    @Test fun reviewKeepsPlacesAndNumberedStopsWithoutLiveWarnings() {
        fun pin(icon: String) = RoadPin(icon, here, icon, 1, 0.0)
        val road = RoadFrame(first, listOf("home", "work", "via1", "via8", "light", "camera").map(::pin),
            listOf(start, here, goal), vehicleDoors = 31, vehicleLights = 5, approachingStop = true)
        val review = ReviewDrive()
        val firstFrame = review.simulate(road, mapOf("remaining" to 1800))!!
        val nextFrame = review.simulate(firstFrame.first, firstFrame.second)!!
        for (frame in listOf(firstFrame.first, nextFrame.first)) {
            assertEquals(listOf("home", "work", "via1", "via8", "goal", "car"), frame.pins.map { it.id })
            assertEquals(12.5, frame.speedMps, 0.0)
            assertEquals(0, frame.vehicleDoors)
            assertEquals(0, frame.vehicleLights)
            assertFalse(frame.approachingStop)
        }
    }

    @Test fun clusterKeepsTheCarWithoutWarningsOrCloseUpsAndDropsEndedRoutes() {
        fun pin(icon: String) = RoadPin(icon, here, icon, 1, 0.0)
        val frame = RoadFrame(first, listOf("home", "goal", "camera", "light", "car").map(::pin),
            listOf(start, goal), avatar = "golf6r", focus = true, approachingStop = true)
        val active = frame.forCluster(true)
        assertEquals(listOf("home", "goal", "car"), active.pins.map { it.id })
        assertEquals("arrow", active.avatar)
        assertFalse(active.focus)
        assertFalse(active.approachingStop)
        assertEquals(frame.route, active.route)
        val inactive = frame.forCluster(false)
        assertEquals(listOf("home", "car"), inactive.pins.map { it.id })
        assertTrue(inactive.route.isEmpty())
    }

    @Test fun smallGpsChangesDoNotRetriggerAnAnnouncedTurn() {
        val cue = CarTurn("Büro", "Links abbiegen", 1, 100, 550, null, null, false)
        assertFalse(cue.copy(next = 110).newPromptAfter(cue))
        assertFalse(cue.copy(next = 95).newPromptAfter(cue))
        assertTrue(cue.copy(next = 80).newPromptAfter(cue.copy(next = 6)))
        assertTrue(cue.copy(cue = "Rechts abbiegen").newPromptAfter(cue))
    }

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
        assertEquals(24.5, controls.frame().zoom, 0.0)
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
