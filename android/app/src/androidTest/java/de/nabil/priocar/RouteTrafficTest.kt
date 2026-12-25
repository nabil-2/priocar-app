package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.maplibre.geojson.Feature
import org.maplibre.geojson.LineString

@RunWith(AndroidJUnit4::class)
class RouteTrafficTest {
    // The first edge accounts for half of the distance, not one third.
    private val path = doubleArrayOf(0.0, 0.0, 0.0, 2.0, 0.0, 3.0, 0.0, 4.0)
    private val rows = listOf(
        listOf(0.0, .125, 0.0), listOf(.125, .375, 1.0), listOf(.5, .75, 2.0)
    )
    private val preview = mapOf("path" to path, "routeTraffic" to rows)
    private fun Feature.points() = (geometry() as LineString).coordinates()
    private fun List<Feature>.levels() = map {
        if (it.hasProperty("flow")) it.getNumberProperty("flow").toInt() else null
    }

    @Test fun splitInsideEdgesWithoutFillingUnknownSectionsOrChangingTheRoute() {
        val frame = RoadFrames().decode(preview)
        val traffic = checkNotNull(frame.routeTraffic)
        val first = traffic.features(frame.route.take(2), frame.route.size).features().orEmpty()
        val rest = traffic.features(frame.route.routeRest()).features().orEmpty()
        assertEquals(listOf(0, 1, null), first.levels())
        assertEquals(listOf(2, null), rest.levels())
        val lines = first + rest
        val ends = listOf(.5, 1.5, 2.0, 3.0, 4.0)
        for ((i, line) in lines.withIndex()) {
            assertEquals(2, line.points().size)
            assertEquals(ends[i], line.points().last().longitude(), 1e-8)
            if (i > 0) assertEquals(lines[i-1].points().last(), line.points().first())
        }
        assertEquals(4, frame.route.size)
    }

    @Test fun trimmedHeadAndCarOverviewUseTheSameOriginalOffsets() {
        val frames = RoadFrames()
        val initial = frames.decode(preview, retainCamera = true)
        val trimmed = frames.decode(mapOf("tail" to listOf(4, 0.0, .8)), retainCamera = true)
        assertSame(initial.routeTraffic, trimmed.routeTraffic)
        val traffic = checkNotNull(trimmed.routeTraffic)
        val head = traffic.features(trimmed.route.take(2), trimmed.route.size).features().orEmpty()
        assertEquals(listOf(1, null), head.levels())
        assertEquals(.8, head.first().points().first().longitude(), 1e-8)
        assertEquals(1.5, head.first().points().last().longitude(), 1e-8)
        val later = frames.decode(mapOf("tail" to listOf(3, 0.0, 2.5)))
        assertEquals(listOf(2, null), traffic.features(later.route).features().orEmpty().levels())
        assertEquals(listOf(0, 1, null, 2, null),
            traffic.features(frames.fullRoute).features().orEmpty().levels())
        assertNull(later.forCluster(false).routeTraffic)
        assertSame(traffic, later.forCluster(true).routeTraffic)
    }

    @Test fun malformedIntervalsExpiryAndRouteChangesCannotLeaveOldTrafficOnScreen() {
        val frames = RoadFrames()
        val invalid = listOf(null, "old", emptyList<Any>(), listOf(listOf(0, 1)),
            listOf(listOf(0, 1, .5)), listOf(listOf(0, 1, 3)), listOf(listOf(0, Double.NaN, 1)),
            listOf(listOf(-.1, 1, 0)), listOf(listOf(.1, 1.1, 2)), listOf(listOf(.5, .5, 2)),
            listOf(listOf(0, .6, 2), listOf(.5, .8, 1)))
        for (item in invalid) {
            val initial = frames.decode(preview)
            assertNotNull(initial.routeTraffic)
            val clear = frames.decode(mapOf("routeTraffic" to item))
            assertNull(clear.routeTraffic)
            assertSame(initial.route, clear.route)
        }
        val initial = frames.decode(preview)
        val delta = frames.decode(mapOf("traffic" to false))
        assertSame(initial.routeTraffic, delta.routeTraffic)
        val fresh = frames.decode(mapOf("routeTraffic" to listOf(listOf(0, 1, 1))))
        assertEquals(listOf(1), fresh.routeTraffic!!.features(fresh.route).features().orEmpty().levels())
        assertNull(frames.decode(mapOf("path" to path.reversedArray())).routeTraffic)
        assertNull(RoadFrames().decode(mapOf("routeTraffic" to rows)).routeTraffic)
    }

    @Test fun boundaryAcrossTheDateLineTakesTheShortArc() {
        val frame = RoadFrames().decode(mapOf(
            "path" to doubleArrayOf(0.0, 179.0, 0.0, -179.0),
            "routeTraffic" to listOf(listOf(0.0, .25, 2))
        ))
        val features = frame.routeTraffic!!.features(frame.route).features().orEmpty()
        assertEquals(listOf(2, null), features.levels())
        assertEquals(179.5, features.first().points().last().longitude(), 1e-8)
    }

    @Test fun sourceStaysWithItsTrafficUntilAPatchClearsItOrTheRouteChanges() {
        val frames = RoadFrames()
        val initial = frames.decode(preview + ("routeSource" to " Hamburg "))
        assertEquals("Hamburg", initial.routeSource)
        assertEquals("Hamburg", frames.decode(mapOf("tail" to listOf(-1))).routeSource)
        assertNull(frames.decode(mapOf("routeTraffic" to emptyList<Any>())).routeSource)
        assertNull(frames.decode(mapOf("routeSource" to "A\nB")).routeSource)
        assertEquals("Köln", frames.decode(mapOf("routeSource" to "Köln")).routeSource)
        assertNull(frames.decode(mapOf("path" to path.reversedArray())).routeSource)
    }
}
