package de.nabil.priocar

import kotlin.math.*
import org.junit.Assert.*
import org.junit.Test

class StreetMatchTest {
    private val anchor = RoadPoint(53.55,9.99)
    private fun p(x: Double,y: Double) = RoadPoint(anchor.lat+y/111319.49,
        anchor.lon+x/(111319.49*cos(Math.toRadians(anchor.lat))))
    private fun road(y: Double, direction: Int = 0, level: Int = 0) =
        StreetMatch.Street(listOf(p(-40.0,y),p(0.0,y),p(50.0,y)),direction,level)
    private fun fix(x: Double,y: Double,t: Long, heading: Double = 90.0,
                    speed: Double = 10.0,accuracy: Double = 4.0) =
        StreetMatch.Fix(p(x,y),heading,speed,accuracy,t)

    @Test fun latePlacementAndExpiryMoveOnlyAnAttachedCamera() {
        val follow = StreetFollow()
        val raw = p(5.0,3.0)
        val pin = RoadPin("car",raw,"car",2,90.0)
        val original = RoadCamera(raw,24.5,35.0,52.0,true,true)
        val full = RoadFrame(original,listOf(pin),emptyList(),"golf6r")
        val point = p(5.0,0.0)
        val delta = full.copy(camera = null)
        val placed = delta.copy(pins = listOf(pin.copy(point = point)))
        assertSame(full,follow.apply(full,full,null))
        val late = checkNotNull(follow.apply(delta,placed,original).camera)
        assertEquals(original.copy(target = point, animate = false),late)
        assertNull(follow.apply(delta,placed,late).camera)
        val arrow = delta.copy(avatar = "arrow")
        assertEquals(original.copy(animate = false),follow.apply(arrow,arrow,late).camera)
        val matched = follow.apply(full,placed,original)
        assertEquals(original.copy(target = point),matched.camera)
        follow.detach()
        assertNull(follow.apply(delta,delta,matched.camera).camera)
        follow.apply(full,placed,original)
        val overview = full.copy(camera = original.copy(target = p(56.0,30.0)))
        assertSame(overview,follow.apply(overview,overview,original))
        assertNull(follow.apply(delta,placed,original).camera)
    }

    @Test fun overzoomUsesBoundedGeometryAndReevaluatesTheSamePosition() {
        val track = StreetTrack()
        val pos = fix(6.0,3.0,1000)
        val local = StreetTrack.Area(listOf(road(0.0)),36.0)
        assertNull(track.resolve(pos) { null })
        assertTrue(track.deferred)
        assertNotNull(track.resolve(pos) { local })
        assertFalse(track.deferred)
        val moved = fix(9.0,3.1,1400)
        assertEquals(anchor.lat,checkNotNull(track.resolve(moved) { null }).lat,1e-8)
        assertEquals(anchor.lat,checkNotNull(track.resolve(moved) { error("Repeated query") }).lat,1e-8)
        assertNull(track.resolve(moved.copy(mps = 0.0)) { error("Repeated query") })
        assertNull(track.resolve(moved.copy(accuracy = 1.0)) { error("Repeated query") })
        assertNotNull(track.resolve(moved) { null })
        // A narrow crop showing only the wrong level cannot replace a neighbourhood.
        val cropped = StreetTrack.Area(listOf(road(3.0,level = 1)),.63)
        val next = fix(11.0,3.0,1700)
        assertEquals(anchor.lat,checkNotNull(track.resolve(next) { cropped }).lat,1e-8)
        assertNull(track.resolve(fix(57.0,.2,6000)) { null })
        assertTrue(track.deferred)
    }

    @Test fun aMissingCourseIsNotNorthAndDeltasAreNotAdditionalFixes() {
        val match = StreetMatch()
        val bridge = road(0.0,1,1)
        val under = StreetMatch.Street(listOf(p(0.0,-40.0),p(0.0,40.0)))
        val roads = listOf(bridge,under)
        val pos = fix(1.0,1.0,1000)
        val first = checkNotNull(match.update(pos,roads))
        assertEquals(1,first.level)
        repeat(5) {
            assertNull(match.update(pos.copy(heading = null),roads))
            assertEquals(0,match.update(pos.copy(heading = 0.0),roads)?.level)
            assertEquals(first,match.update(pos,roads))
        }
        val frames = RoadFrames()
        val good = frames.decode(mapOf("streetAccuracy" to 4.0, "streetCourse" to 92.0))
        assertEquals(92.0,good.streetCourse)
        assertEquals(4.0,frames.decode(mapOf("speedMps" to 0.0)).streetAccuracy,0.0)
        val reset = frames.decode(mapOf("streetAccuracy" to 0.0, "streetCourse" to -1.0))
        assertEquals(0.0,reset.streetAccuracy,0.0)
        assertNull(reset.streetCourse)
    }

    @Test fun followsAConnectedRoadWithoutJumpingToACloserParallelLane() {
        val match = StreetMatch()
        val streets = listOf(road(0.0),road(5.5))
        val first = checkNotNull(match.update(fix(-15.0,.2,1000),streets))
        assertEquals(anchor.lat,first.point.lat,1e-8)
        val noisy = checkNotNull(match.update(fix(-5.0,3.0,2000),streets))
        assertEquals(anchor.lat,noisy.point.lat,1e-8)
        val beyond = checkNotNull(match.update(fix(5.0,1.0,3000),streets))
        assertEquals(anchor.lat,beyond.point.lat,1e-8)
        assertTrue(beyond.confidence > .75)
        assertNull(match.update(fix(15.0,14.0,4000),streets))
    }

    @Test fun extraCollinearPointsDoNotChangeTheRoadConfidence() {
        val sparse = StreetMatch()
        val dense = StreetMatch()
        val roads = listOf(road(0.0),road(5.5))
        val subdivided = roads.mapIndexed { i, street ->
            street.copy(points = (-40..50).map { x -> p(x.toDouble(),5.5*i) })
        }
        for ((i,y) in listOf(.2,3.0,1.0).withIndex()) {
            val value = fix(-15.3+10*i,y,(i+1)*1000L)
            val a = checkNotNull(sparse.update(value,roads))
            val b = checkNotNull(dense.update(value,subdivided))
            assertEquals(a.point.lat,b.point.lat,1e-8)
            assertEquals(a.confidence,b.confidence,1e-6)
        }
    }

    @Test fun courseAndNetworkStateDoNotAuthorizeAnImpossibleDeckChange() {
        val match = StreetMatch()
        val bridge = road(0.0,1,1)
        val under = StreetMatch.Street(listOf(p(0.0,-50.0),p(0.0,0.0),p(0.0,40.0)))
        val roads = listOf(bridge,under)
        assertEquals(1,match.update(fix(-10.0,1.0,1000),roads)?.level)
        assertEquals(1,match.update(fix(0.0,.6,2000),roads)?.level)
        match.clear()
        assertEquals(0,match.update(fix(.3,0.0,3000,0.0),roads)?.level)
        match.clear()
        assertNull(match.update(fix(-10.0,.2,4000,270.0),listOf(bridge)))
        assertNull(match.update(fix(0.0,0.0,14000,speed=0.0),roads))
    }

    @Test fun ambiguousOrInaccuratePositionsAndStationaryCourtyardsRemainFree() {
        val match = StreetMatch()
        val alternatives = listOf(road(0.0),road(6.0))
        assertNull(match.update(fix(-10.0,3.0,1000),alternatives))
        assertNull(match.update(fix(-10.0,0.0,2000,accuracy=45.0),alternatives))
        assertNull(match.update(fix(-10.0,3.1,3000,speed=0.0),listOf(road(0.0))))
        assertNull(match.update(fix(0.0,.1,4000),emptyList()))
        assertNull(match.update(fix(0.0,.1,5000,accuracy=Double.NaN),alternatives))
        assertNotNull(match.update(fix(10.0,1.0,6000,speed=0.0),listOf(road(0.0))))
    }
}
