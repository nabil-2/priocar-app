package de.nabil.priocar

import kotlin.math.*
import org.junit.Assert.*
import org.junit.Test

class RoadAccessLayerTest {
    private val a = RoadPoint(53.55,9.99)
    private val b = a.copy(lon = 9.991)
    private val raw = doubleArrayOf(a.lat,a.lon,b.lat,b.lon)

    @Test fun measuredDotsFollowTheShortArcAndExcludeBothEndpoints() {
        val marks = RoadAccessLayer.samples(a,b,17.0)
        assertTrue(marks.size in 15..19)
        assertTrue(marks.all { it.lon > a.lon && it.lon < b.lon && it.lat > a.lat })
        val step = (b.lon-a.lon)/(marks.size+1)
        for ((i,p) in marks.withIndex()) assertEquals(a.lon + (i+1)*step,p.lon,1e-10)
        assertTrue(RoadAccessLayer.samples(a,b,10.0).isEmpty())
        assertTrue(RoadAccessLayer.samples(a,a,22.0).isEmpty())
        assertTrue(RoadAccessLayer.samples(a,b.copy(lat=52.0),19.0).isEmpty())
        val at180 = RoadAccessLayer.samples(a.copy(lon = 179.999),a.copy(lon = -179.999),17.0)
        assertTrue(at180.isNotEmpty())
        assertTrue(at180.all { abs(it.lon) >= 179.999 && it.lat > a.lat })
        assertTrue(RoadAccessLayer.samples(a,b.copy(lon = 10.01),24.5).size <= 1023)
    }

    @Test fun linksAreIndependentOfRouteAndStaleOrMalformedOnesDisappear() {
        val frames = RoadFrames()
        val path = doubleArrayOf(b.lat,b.lon,b.lat+.01,b.lon+.01)
        val frame = frames.decode(mapOf("access" to listOf(raw,raw,raw), "path" to path))
        assertEquals(2,frame.access.size)
        assertEquals(listOf(a,b),frame.access.first())
        assertEquals(b,frames.fullRoute.first())
        assertEquals(frame.access,frames.decode(mapOf("traffic" to true)).access)
        assertTrue(frames.decode(mapOf("access" to listOf(raw.copyOf(3), doubleArrayOf(
            a.lat,Double.NaN,b.lat,b.lon)))).access.isEmpty())
        assertEquals(listOf(a,b),frames.decode(mapOf("access" to listOf(raw))).access.single())
        assertTrue(frames.decode(mapOf("path" to path)).access.isEmpty())
        assertTrue("via9".isStopIcon())
        assertFalse("via0".isStopIcon())
    }
}
