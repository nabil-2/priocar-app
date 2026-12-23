package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RoadAlternativesTest {
    private val selected = doubleArrayOf(53.5, 9.91, 53.6, 9.99)
    private val west = doubleArrayOf(53.5, 9.91, 53.55, 9.90, 53.6, 9.99)
    private val east = doubleArrayOf(53.5, 9.91, 53.55, 10.1, 53.6, 9.99)

    @Test fun optionsSurviveMapDeltasAndAreReplacedOnSelection() {
        val frames = RoadFrames()
        val preview = frames.decode(mapOf("path" to selected, "alternatives" to listOf(west, east)))
        assertEquals(2, preview.route.size)
        assertEquals(2, preview.alternatives.size)
        assertEquals(RoadPoint(53.55, 9.90), preview.alternatives[0][1])
        assertEquals(RoadPoint(53.55, 10.1), preview.alternatives[1][1])
        val delta = frames.decode(mapOf("camera" to listOf(53.5, 10.0, 14.0, 0.0, 0.0, false, true)))
        assertSame(preview.alternatives, delta.alternatives)
        assertSame(preview.route, delta.route)
        val switched = frames.decode(mapOf("path" to east, "alternatives" to listOf(selected, west)))
        assertEquals(preview.alternatives[1], switched.route)
        assertEquals(preview.route, switched.alternatives[0])
        assertEquals(preview.alternatives[0], switched.alternatives[1])
        val cleared = frames.decode(mapOf("alternatives" to emptyList<DoubleArray>()))
        assertTrue(cleared.alternatives.isEmpty())
        assertSame(switched.route, cleared.route)
        assertSame(switched.route, frames.fullRoute)
    }

    @Test fun movingHeadReusesOnlyTheSuffixOfTheSameRoute() {
        val frames = RoadFrames()
        fun tail(n: Int, x: Double) = frames.decode(mapOf("tail" to listOf(n, 53.5, x))).route
        assertTrue(tail(3, 9.91).isEmpty())
        frames.decode(mapOf("path" to west))
        val first = tail(3, 9.91)
        val second = tail(3, 9.92)
        assertSame(first.routeRest(), second.routeRest())
        assertNotEquals(first.first(), second.first())
        assertEquals(2, tail(2, 9.93).size)
        assertTrue(tail(4, 9.92).isEmpty())
        assertTrue(tail(3, Double.NaN).isEmpty())
        frames.decode(mapOf("path" to east))
        assertEquals(RoadPoint(53.55, 10.1), tail(3, 9.92)[1])
        assertTrue(frames.decode(mapOf("path" to east.copyOf(5))).route.isEmpty())
    }

    @Test fun malformedOptionDoesNotShiftTheTapIndexOrLeakBetweenViews() {
        val frames = RoadFrames()
        val bad = listOf(null, "old", doubleArrayOf(1.0, 2.0), east.copyOf(5),
            doubleArrayOf(0.0, 0.0, Double.NaN, 5.0), doubleArrayOf(1.0, 2.0, 3.0, -181.0))
        val frame = frames.decode(mapOf("alternatives" to bad + listOf(west)))
        assertTrue(frame.alternatives.take(bad.size).all { it.isEmpty() })
        assertEquals(RoadPoint(53.55, 9.90), frame.alternatives[bad.size][1])
        assertTrue(RoadFrames().decode(emptyMap<String, Any>()).alternatives.isEmpty())
        assertTrue(frames.decode(mapOf("alternatives" to null)).alternatives.isEmpty())
    }
}
