package de.nabil.priocar

import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.navigation.model.LaneDirection
import androidx.car.app.navigation.model.Maneuver
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.car.app.navigation.model.RoutingInfo
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TurnLanesTest {
    private val markings = listOf(
        listOf(-1, "left"),
        listOf(-1, "none"),
        listOf(1, "straight", "right")
    )
    private val nav = mapOf(
        "cue" to "Rechts abbiegen · Neuer Wall", "type" to "turn", "modifier" to "right",
        "turn" to 160, "remaining" to 320, "remainingSeconds" to 64, "turnSeconds" to 32,
        "lanes" to markings, "laneMeters" to 160, "laneSeconds" to 32
    )

    private fun routing(turn: CarTurn): RoutingInfo {
        val template = NavigationTemplate.Builder()
        turn.describe(template)
        val actions = ActionStrip.Builder().addAction(Action.BACK).build()
        return template.setActionStrip(actions).build().navigationInfo as RoutingInfo
    }

    @Test fun matchingTurnIncludesASingleLaneImageAndClusterDirections() {
        val turn = CarTurn.read(nav)
        val step = routing(turn).currentStep!!
        assertEquals(Maneuver.TYPE_TURN_NORMAL_RIGHT, step.maneuver!!.type)
        assertEquals(3, step.lanes.size)
        assertEquals(LaneDirection.SHAPE_UNKNOWN, step.lanes[1].directions.single().shape)
        val branches = step.lanes.last().directions
        assertEquals(2, branches.size)
        assertFalse(branches.first().isRecommended)
        assertTrue(branches.last().isRecommended)
        assertEquals(LaneDirection.SHAPE_NORMAL_RIGHT, branches.last().shape)
        val bitmap = step.lanesImage!!.icon!!.bitmap!!
        assertTrue(bitmap.width in 1..500 && bitmap.height in 1..74)
        assertNotEquals(bitmap.getPixel(12, 12), bitmap.getPixel(bitmap.width - 12, 12))
        val trip = turn.trip()
        assertEquals(step.lanes, trip.steps.single().lanes)
        assertSame(step.lanesImage, trip.steps.single().lanesImage)
    }

    @Test fun trafficTextRespectsHostApiAndLeavesVoiceAndLaneGuidanceIntact() {
        val offer = mapOf("id" to 1234567890123456L, "saving" to 315, "untilFork" to 250)
        val frame = nav + mapOf("trafficSource" to "Google Maps", "queueLabel" to "Stau in 200 m",
            "remainingSeconds" to 500, "detour" to offer)
        val turn = CarTurn.read(frame)
        assertEquals(5, turn.detour!!.minutes)
        val old = turn.trip(4)
        assertNull(old.destinationTravelEstimates.single().tripText)
        assertTrue(old.steps.single().cue.toString().contains("Stau in 200 m"))
        val modern = turn.trip(5)
        val text = modern.destinationTravelEstimates.single().tripText.toString()
        assertTrue("Google Maps" in text && "Abzweig in 250 m" in text && "Stau in 200 m" in text)
        assertEquals(500L, modern.destinationTravelEstimates.single().remainingTimeSeconds)
        assertEquals("Rechts · Neuer Wall", modern.steps.single().cue.toString())
        assertEquals(3, modern.steps.single().lanes.size)
        assertEquals(nav["cue"], turn.cue)
        assertFalse(turn.newPromptAfter(CarTurn.read(nav)))
        for (bad in listOf("id" to 0, "untilFork" to 350, "untilFork" to 80,
            "untilFork" to Double.NaN, "saving" to -1, "id" to 4.5)) {
            assertNull(CarTurn.read(frame + ("detour" to (offer + bad))).detour)
        }
        val offRoute = CarTurn.read(frame + ("offRoute" to true))
        assertNull(offRoute.queue)
        assertNull(offRoute.detour)
        val road = RoadFrame(null, emptyList(), listOf(RoadPoint(53.5, 10.0), RoadPoint(53.503, 10.0)))
        val simulated = ReviewDrive().simulate(road, frame)!!.second
        assertNull(simulated["trafficSource"])
        assertNull(simulated["queueLabel"])
        assertNull(simulated["detour"])
    }

    @Test fun worksHaveTheirOwnSourceAndNeverLeakIntoReviewOrVoice() {
        val label = "Baustelle in 200 m möglich · Hamburg"
        val frame = nav + ("roadworkLabel" to label)
        val turn = CarTurn.read(frame)
        assertNull(turn.trafficSource)
        assertNull(turn.queue)
        assertEquals(label, turn.trip(5).destinationTravelEstimates.single().tripText.toString())
        assertTrue(label in turn.trip(4).steps.single().cue.toString())
        assertEquals(nav["cue"], turn.cue)
        assertFalse(turn.newPromptAfter(CarTurn.read(nav)))
        val both = CarTurn.read(frame + mapOf("trafficSource" to "Test", "queueLabel" to "Stau"))
        assertEquals("Test · Stau · $label", both.trip(5).destinationTravelEstimates.single().tripText.toString())
        assertNull(CarTurn.read(frame + ("offRoute" to true)).roadwork)
        assertNull(CarTurn.read(frame - "remainingSeconds").roadwork)
        assertNull(CarTurn.read(frame + ("roadworkLabel" to "a\nb")).roadwork)
        assertNull(CarTurn.read(frame + ("roadworkLabel" to "a".repeat(81))).roadwork)
        val road = RoadFrame(null, emptyList(), listOf(RoadPoint(53.5, 10.0), RoadPoint(53.503, 10.0)))
        assertNull(ReviewDrive().simulate(road, frame)!!.second["roadworkLabel"])
    }

    @Test fun intermediateJunctionKeepsTheOriginalTurnAndAnnouncement() {
        val turn = CarTurn.read(nav + mapOf("laneMeters" to 80, "laneSeconds" to 16))
        val info = routing(turn)
        assertEquals("Spurwahl", info.currentStep!!.cue.toString())
        assertEquals(80.0, info.currentDistance!!.displayDistance, 0.1)
        assertNotNull(info.currentStep!!.lanesImage)
        assertEquals(Maneuver.TYPE_TURN_NORMAL_RIGHT, info.nextStep!!.maneuver!!.type)
        assertTrue(info.nextStep!!.lanes.isEmpty())
        assertEquals(nav["cue"], turn.cue)
        assertEquals(listOf(16L, 32L), turn.trip().stepTravelEstimates.map { it.remainingTimeSeconds })
    }

    @Test fun invalidGroupsDoNotShiftOtherLanesOrReplaceHostGuidance() {
        val rightUTurn = nav + mapOf(
            "cue" to "Wenden", "modifier" to "uturn", "lanes" to listOf(listOf(0, "uRight"))
        )
        assertEquals(Maneuver.TYPE_U_TURN_RIGHT, CarTurn.read(rightUTurn).kind)
        for (invalid in listOf(
            emptyList(), listOf(listOf(2, "left")), listOf(listOf(0, "bus")),
            listOf(listOf(-1, "left")), listOf(listOf(0, "none")),
            listOf(listOf(0, "left"), listOf(0, "none", "right")),
            listOf(listOf(0, "left"), listOf(0, "right", "right"))
        )) {
            assertNull(CarTurn.read(nav + ("lanes" to invalid)).lanes)
        }
        assertNull(CarTurn.read(nav + ("laneMeters" to 300)).lanes)
        assertNull(CarTurn.read(nav + ("offRoute" to true)).lanes)
    }

    @Test fun closeDestinationDoesNotHideLanesBeforeTheLastTurn() {
        val steps = listOf(listOf(10, nav["cue"], "Neuer Wall", "turn", "right"))
        val review = ReviewDrive(steps, 20, listOf(listOf(10, markings)))
        val road = RoadFrame(null, emptyList(), listOf(RoadPoint(53.5, 10.0), RoadPoint(53.50018, 10.0)))
        val short = nav + mapOf("remaining" to 20, "remainingSeconds" to 4, "turn" to 10)
        assertEquals(markings, review.simulate(road, short)!!.second["lanes"])
        repeat(2) { review.simulate(road, short) }
        assertNull(review.simulate(road, short)!!.second["lanes"])
    }

    @Test fun hostReviewAdvancesLaneGroupsIndependentlyAndClearsOldOnes() {
        val steps = listOf(listOf(160, nav["cue"], "Neuer Wall", "turn", "right"))
        val review = ReviewDrive(steps, 320, listOf(listOf(9, markings)))
        val road = RoadFrame(null, emptyList(), listOf(RoadPoint(53.5, 10.0), RoadPoint(53.503, 10.0)))
        val first = review.simulate(road, nav)!!.second
        assertEquals(6.5, first["laneMeters"] as Double, .01)
        assertEquals(markings, first["lanes"])
        repeat(3) { review.simulate(road, nav) }
        val later = review.simulate(road, nav)!!.second
        assertNull(later["laneMeters"])
        assertNull(later["lanes"])
        assertEquals(nav["cue"], later["cue"])
    }
}
