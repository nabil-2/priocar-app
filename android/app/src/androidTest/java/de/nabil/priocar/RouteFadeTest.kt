package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.json.JSONArray
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RouteFadeTest {
    private val m = Math.toDegrees(1.0 / RouteFade.RADIUS)
    private fun p(x: Double, y: Double = 0.0) = RoadPoint(m * y, m * x)
    private fun distance(a: RoadPoint, b: RoadPoint) = RouteTraffic.arc(a, b) * RouteFade.RADIUS

    @Test fun beginsAheadOfTheBumperFollowsBendsAndKeepsTheOriginalSuffix() {
        val path = listOf(p(-1.0), p(0.0), p(1.0), p(1.0), p(1.0, 3.0),
            p(15.0, 3.0), p(45.0, 3.0), p(78.0, 5.0))
        val fade = RouteFade.create(path, p(0.0), 2.0, null)!!
        assertEquals(2.12, fade.cut, .0001)
        assertEquals(path[1], fade.ramp.first())
        assertEquals(path[4], fade.ramp[2])
        assertEquals(fade.ramp, RouteFade.create(path, p(0.0), 9.0, null)!!.ramp)
        assertEquals(fade.ramp.last(), fade.solid.first())
        assertEquals(path.takeLast(2), fade.solid.routeRest())
        assertEquals(.0, fade.opacity(.0), .0)
        assertEquals(.0, fade.opacity(fade.cut), .0)
        assertEquals(.5, fade.opacity(fade.cut + fade.length / 2), 1e-10)
        assertEquals(1.0, fade.opacity(fade.span), .0)
        assertTrue(fade.opacity(fade.cut + fade.length * .01) < .001)
        assertEquals(p(-1.0), path.first())
    }

    @Test fun aShortLineCannotTurnOpaqueOrGetAHeadBehindTheCar() {
        val pin = p(0.0)
        val short = listOf(pin, p(2.0), p(3.0))
        val hidden = RouteFade.create(short, pin, 8.0, null)!!
        assertEquals(.0, hidden.opacity(hidden.span), .0)
        val fade = RouteFade.create(short, pin, 2.0, null)!!
        assertTrue(fade.opacity(fade.span) in .12.. .15)
        assertTrue(fade.solid.isEmpty())
        assertNull(RouteFade.create(short, p(-9.0), 2.0, null))
        assertNull(RouteFade.create(short, pin, null, null))
        assertNull(RouteFade.create(short, null, 2.0, null))
        assertNull(RouteFade.create(short, pin, Double.NaN, null))
    }

    @Test fun trafficFollowsTheWholeTripEvenWhenAFixSkipsTwoTinySegments() {
        val path = listOf(p(0.0), p(20.0), p(21.0), p(22.0), p(80.0), p(100.0))
        val traffic = RouteTraffic.read(path, listOf(
            listOf(.2, .22, 0), listOf(.22, .24, 1), listOf(.25, .7, 2)))!!
        val tail = RouteTail(p(19.0), path.drop(1))
        val fade = RouteFade.create(tail, tail.first(), 2.0, traffic)!!
        assertEquals(listOf(null, 0, 1, null, 2), fade.colours.map { it.second })
        assertEquals(3.0, fade.colours[2].first, .00001)
        assertEquals(3, fade.solid.size)
        val lines = traffic.features(fade.solid.take(2), fade.solid.size).features()!!
        assertEquals(2, lines.first().getNumberProperty("flow").toInt())
        assertFalse(lines.last().hasProperty("flow"))
        for (night in listOf(false, true)) for (border in listOf(true, false)) {
            val raw = RouteRamp(night).gradient(fade, border)
            val stops = JSONArray(raw)
            var previous = -1.0
            var alpha = -1.0
            for (i in 3 until stops.length() step 2) {
                val value = stops.getDouble(i)
                assertTrue(value > previous)
                previous = value
                val opacity = stops.getJSONArray(i + 1).getDouble(4)
                assertTrue(opacity in alpha..1.0)
                alpha = opacity
            }
            assertEquals(1.0, previous, 0.0)
            assertEquals(1.0, alpha, 0.0)
        }
    }

    @Test fun aMovingCarKeepsTheSameBumperGapAcrossFixesAndVertices() {
        val full = listOf(p(-60.0), p(6.0), p(8.0), p(30.0), p(60.0), p(70.0), p(90.0))
        val tail = RouteTail(p(15.0), full.subList(3, full.size), full)
        val start = p(-2.0)
        val trail = RouteLead.from(tail, start)!!
        val traffic = RouteTraffic.read(full, listOf(listOf(.4, .5, 1)))!!
        var vertices: List<RoadPoint>? = null
        for (x in listOf(-2.0, .0, 4.0, 7.0, 14.0, 15.0)) {
            val at = trail.progress(p(x))
            val fade = RouteFade.create(trail.path, trail.path.first(), 2.0, traffic, at, trail.before)!!
            if (vertices == null) vertices = fade.ramp
            assertEquals(vertices, fade.ramp)
            assertEquals(x + 2.12, fade.cut - 2.0, .00001)
            assertEquals(.0, fade.opacity(at + 2.0), .0)
            assertEquals(2.0, fade.colours[1].first, .0001)
            assertEquals(1, fade.colours[1].second)
        }
        assertEquals(trail.before, trail.progress(null), .0)
        assertNull(RouteLead.from(tail, p(-90.0)))
    }

    @Test fun cornerProgressRemainsContinuousAcrossTheCameraMidpoint() {
        val full = listOf(p(-40.0), p(.0), p(.0, 40.0), p(.0, 100.0))
        val tail = RouteTail(p(.0, 10.0), full.drop(2), full)
        val trail = RouteLead.from(tail, p(-10.0))!!
        assertEquals(20.0, trail.before, .00001)
        for (t in listOf(.0, .49, .50, .51, .9, 1.0)) {
            val position = p(10 * (t - 1), 10 * t)
            assertEquals(20.0 * t, trail.progress(position), .00001)
        }
    }

    @Test fun restIsAConstantTimeViewUntilTheRealSuffixChanges() {
        var reads = 0
        fun route() = object : AbstractList<RoadPoint>() {
            override val size = 200000
            override fun get(index: Int): RoadPoint { reads++; return p(index * 16.0) }
        }
        val cache = RouteSuffix()
        val full = route()
        fun fix(original: List<RoadPoint>, x: Double): List<RoadPoint> {
            val tail = RouteTail(p(x), original.subList(1, original.size), original)
            val solid = RouteFade.create(tail, p(x), 2.0, null)!!.solid
            return cache.afterFirst(tail, solid)
        }
        val first = fix(full, .0)
        assertSame(first, fix(full, 1.0))
        assertNotSame(first, fix(full, 10.0))
        assertNotSame(first, fix(route(), .0))
        assertTrue(reads < 80)
    }

    @Test fun overviewDoesNotInheritGuidanceFromAnEarlierFrame() {
        val f = RoadFrames()
        val path = doubleArrayOf(0.0, .0, .0, .1)
        assertFalse(f.decode(mapOf("path" to path)).guidance)
        assertTrue(f.decode(mapOf("tail" to listOf(2, 0.0, .01))).guidance)
        assertTrue(f.decode(emptyMap<String,Any>()).guidance)
        assertFalse(f.decode(mapOf("routeOverview" to true)).guidance)
        assertFalse(f.decode(emptyMap<String,Any>()).guidance)
        assertTrue(f.decode(mapOf("routeOverview" to false)).guidance)
        assertFalse(f.decode(mapOf("tail" to listOf(-1))).guidance)
    }

    @Test fun datelineFollowsTheShortArcAndLargeTripsAreNotScanned() {
        val path = listOf(RoadPoint(.0, 179.99999), RoadPoint(.0, -179.999))
        val fade = RouteFade.create(path, path.first(), 2.7, null)!!
        assertEquals(2.82, fade.cut, .00001)
        assertEquals(40.0, distance(path.first(), fade.ramp.last()), .00001)
        var reads = 0
        val large = object : AbstractList<RoadPoint>() {
            override val size = 200000
            override fun get(index: Int): RoadPoint { reads++; return p(index * 30.0) }
        }
        val scaled = RouteFade.create(large, large.first(), 12.0, null)!!
        assertEquals(12.12, scaled.cut, .00001)
        assertTrue(reads < 16)
    }
}
