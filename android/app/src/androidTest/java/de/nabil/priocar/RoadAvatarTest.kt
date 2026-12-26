package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PointF
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.widget.FrameLayout
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class RoadAvatarTest {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    @Test fun doorSwitchDeltasNeverMigrateToAnotherBody() {
        val frames = RoadFrames()
        assertEquals(19, frames.decode(mapOf("avatar" to "golf6r", "vehicleDoors" to 31)).vehicleDoors)
        assertEquals(19, frames.decode(mapOf("vehicleLights" to 3)).vehicleDoors)
        assertEquals(0, frames.decode(mapOf("avatar" to "g63")).vehicleDoors)
        assertEquals(12, frames.decode(mapOf("vehicleDoors" to 12)).vehicleDoors)
        assertEquals(0, frames.decode(mapOf("vehicleDoors" to -1)).vehicleDoors)
        assertEquals(0, frames.decode(mapOf("vehicleDoors" to 1.5)).vehicleDoors)
    }

    @Test fun independentlyHingedPanelsOnlyFollowSupportedSwitches() {
        assertEquals(DoorPose.SHUT, DoorPose.from("arrow",31))
        assertEquals(DoorPose.SHUT, DoorPose.from("golf6r",12))
        assertEquals(DoorPose.SHUT, DoorPose.from("rs3",32))
        assertEquals(DoorPose(1f, 1f), DoorPose.from("gt3rs",31))
        val open = DoorPose.from("rs7", 21)
        assertEquals(DoorPose(1f, 0f, 1f, 0f, 1f), open)
        val half = DoorPose.SHUT.toward(open,240)
        assertTrue(half.frontLeft in .48f.. .51f)
        assertTrue(half.hatch > 0 && half.hatch < half.frontLeft)
        assertEquals(half, half.toward(DoorPose.SHUT,0))
        assertEquals(DoorPose.SHUT, half.toward(DoorPose.SHUT,760))
        assertEquals(4, (0..760).map { DoorPose.SHUT.toward(DoorPose.from("rs7", 2), it.toLong()).shadowKey }.distinct().size)
    }

    @Test fun orbitIsContinuousAndMonotoneAtDisplayRefresh() {
        var before = 0.0
        for (frame in 1..840) {
            val angle = VehicleCamera.orbit(frame/60.0)
            assertTrue("frame $frame", angle >= before && angle - before < 1.03)
            before = angle
        }
    }

    private val packet = mapOf(
        "camera" to listOf(53.55, 10.0, 17.0, 99.0, 50.0, true, false),
        "pins" to listOf(listOf("car", 53.55, 10.0, "car", 5, 99.0)),
        "avatar" to "rs6", "focus" to true, "focusTop" to 88, "focusBottom" to 14.5
    )

    @Test fun handheldSignalInsetsChangeSidesWithoutMovingTheCarViewport() {
        val phone = RoadFrames()
        val car = RoadFrames()
        val initial = phone.decode(packet + mapOf("focusLeft" to 48.0))
        assertEquals(48f, initial.focusLeft, .01f)
        val turned = phone.decode(mapOf("focusLeft" to 0, "focusRight" to 52.0))
        assertEquals(0f,turned.focusLeft,.01f)
        assertEquals(52f,turned.focusRight,.01f)
        assertEquals(88f,turned.focusTop,.01f)
        val approach = phone.decode(mapOf("focus" to false, "approachingStop" to true,
            "focusRight" to Double.NaN, "focusTop" to 94.0))
        assertTrue(approach.approachingStop)
        assertEquals(52f,approach.focusRight,.01f)
        assertEquals(94f,approach.focusTop,.01f)
        assertEquals(0f,car.decode(packet).focusRight,.01f)
    }

    @Test fun cameraAndWheelsUseEachVsyncOnceAndCatchUpAfterADroppedFrame() {
        val timer = AvatarTiming()
        val start = 1_234_567_890_123L
        for (hz in listOf(30, 60, 90, 120, 144)) {
            timer.begin(start, 1.0)
            for (i in 0 until hz) {
                val frame = start + i * 1_000_000_000L / hz
                assertTrue(timer.due(frame))
                assertFalse(timer.due(frame))
                assertEquals(i.toDouble() / hz, timer.elapsed(frame), 1e-8)
            }
        }
        timer.begin(start, 1.0)
        assertTrue(timer.due(start))
        assertTrue(timer.due(start + 16_666_667L))
        assertFalse(timer.due(start))
        assertTrue(timer.due(start + 500_000_000L))
        assertEquals(.5, timer.progress(start + 500_000_000L), 1e-8)
    }

    @Test fun lowerProfilePacesOrbitAndWheelsWithoutStretchingTime() {
        val timer = AvatarTiming()
        val start = 1_234_567_890_123L
        for (hz in listOf(24, 30, 60, 90, 120, 144)) {
            timer.begin(start, 1.0)
            val stride = (hz + 29) / 30
            for (i in 0 until hz) {
                val frame = start + i * 1_000_000_000L / hz
                assertEquals("vsync $i at $hz Hz", i % stride == 0,
                    timer.due(frame, performanceMode = false))
                assertFalse(timer.due(frame, performanceMode = false))
                assertEquals(i.toDouble() / hz, timer.progress(frame), 1e-8)
            }
        }
        timer.begin(start, 1.0)
        assertTrue(timer.due(start, false))
        assertTrue(timer.due(start + 500_000_000L, false))
        assertEquals(.5, timer.progress(start + 500_000_000L), 1e-8)
        assertFalse(timer.due(start + 508_333_333L, false))
        assertTrue(timer.due(start + 508_333_333L, true))
    }

    @Test fun renderingProfileSurvivesPhoneAndProjectionDeltasAndCanBeRestored() {
        for (projected in listOf(false, true)) {
            val frames = RoadFrames()
            val initial = frames.decode(packet, retainCamera = projected)
            assertTrue(initial.performanceMode)
            val reduced = frames.decode(mapOf("performanceMode" to false), retainCamera = projected)
            assertEquals(initial.copy(camera = initial.camera.takeIf { projected }, performanceMode = false), reduced)
            val changed = frames.decode(mapOf("vehicleLights" to 3), retainCamera = projected)
            assertEquals(reduced.copy(vehicleLights = 3), changed)
            assertEquals(changed.copy(performanceMode = true),
                frames.decode(mapOf("performanceMode" to true), retainCamera = projected))
        }
    }

    @Test fun largeCloseUpsUseAvailableDetailWithoutExceedingGpuLimits() {
        for (night in listOf(false, true)) {
            assertEquals(256, AvatarRaster.pixels(112f, night))
            assertEquals(1024, AvatarRaster.pixels(800f, night))
            assertEquals(1536, AvatarRaster.pixels(1350f, night))
            assertEquals(256, AvatarRaster.pixels(112f, night, false))
            assertEquals(512, AvatarRaster.pixels(300f, night, false))
            assertEquals(768, AvatarRaster.pixels(800f, night, false))
            assertEquals(1024, AvatarRaster.pixels(1350f, night, false))
        }
        assertEquals(1536, AvatarRaster.limit(4096, 2048, 4096, 4096))
        assertEquals(1024, AvatarRaster.limit(4096, 1024, 4096, 4096))
        assertEquals(1024, AvatarRaster.limit(4096, 4096, 1536, 1400))
        assertEquals(768, AvatarRaster.limit(768, 2048, 4096, 4096))
    }

    @Test fun accelerationAndLossOfSpeedNeverJumpOrRewindAnExit() {
        val timer = AvatarTiming()
        timer.begin(0L, 1.22, .18)
        assertEquals(0.0, timer.progress(180_000_000L), 0.0)
        val change = 600_000_000L
        val before = timer.progress(change)
        assertEquals(.42 / 1.22, before, 1e-8)
        timer.expedite(change, .45)
        assertEquals(before, timer.progress(change), 1e-8)
        timer.expedite(change + 20_000_000L, .82)
        assertEquals(before + .05 / .45, timer.progress(change + 50_000_000L), 1e-8)
        assertEquals(1.0, timer.progress(900_000_000L), 0.0)
        timer.begin(0L, 1.22, .18)
        timer.expedite(50_000_000L, .82)
        assertEquals(0.0, timer.progress(50_000_000L), 0.0)
        assertEquals(1.0, timer.progress(870_000_000L), 0.0)
    }

    @Test fun deltaFramesRetainFocusAndDefaultToTheSignalOrbit() {
        val phone = RoadFrames()
        val projection = RoadFrames()
        val initial = phone.decode(packet)
        val car = projection.decode(packet, retainCamera = true)
        assertTrue(initial.focus)
        assertTrue(car.focus)
        assertFalse(car.slowOrbit)
        assertEquals("rs6", car.avatar)
        assertEquals(initial.pins, car.pins)
        val delta = phone.decode(mapOf("focusTop" to 0.0))
        assertTrue(delta.focus)
        assertNull(delta.camera)
        assertSame(initial.pins, delta.pins)
        assertEquals("rs6", delta.avatar)
        assertEquals(0f, delta.focusTop, 0f)
        assertEquals(14.5f, delta.focusBottom, 0f)
        assertFalse(phone.decode(mapOf("focus" to false)).focus)
        val stillDriving = projection.decode(emptyMap<String, Any>(), retainCamera = true)
        assertTrue(stillDriving.focus)
        assertFalse(stillDriving.slowOrbit)
        assertSame(car.camera, stillDriving.camera)
        assertEquals("rs6", stillDriving.avatar)
        assertEquals("arrow", RoadFrames().decode(emptyMap<String, Any>()).avatar)
    }

    @Test fun paintDeltasBelongToOneModelAndOneDisplay() {
        val phone = RoadFrames()
        val car = RoadFrames()
        val rgb = 0xff6701
        val painted = phone.decode(packet + ("vehiclePaint" to rgb))
        assertEquals(rgb, painted.vehiclePaint)
        assertEquals(rgb, phone.decode(mapOf("vehicleLights" to 24)).vehiclePaint)
        assertEquals(rgb, phone.decode(mapOf("avatar" to "rs6")).vehiclePaint)
        assertEquals(0, car.decode(packet, retainCamera = true).vehiclePaint)
        val delta = car.decode(mapOf("vehiclePaint" to 0x0060ff), retainCamera = true)
        assertNotNull(delta.camera)
        assertEquals(0x0060ff, delta.copy(focus = false, camera = null).vehiclePaint)
        assertEquals(0, phone.decode(mapOf("avatar" to "g63")).vehiclePaint)
        assertEquals(rgb, phone.decode(mapOf("avatar" to "rs7", "vehiclePaint" to rgb)).vehiclePaint)
        assertEquals(0, phone.decode(mapOf("vehiclePaint" to 0)).vehiclePaint)
        for (invalid in listOf(null, "123", -1, 0x1000000, 0x100000001L, 3.14)) {
            assertEquals(0xffffff, phone.decode(mapOf("vehiclePaint" to 0xffffffL)).vehiclePaint)
            assertEquals(0, phone.decode(mapOf("vehiclePaint" to invalid)).vehiclePaint)
        }
        assertEquals(0x0060ff, car.decode(emptyMap<String, Any>()).vehiclePaint)
    }

    @Test fun wheelTravelTracksFreshSpeedAndStopsOnLossOfData() {
        val w = WheelTravel()
        w.sample(100, 2.0)
        assertEquals(1f, w.distance(600), .00001f)
        w.sample(600, 0.0)
        assertEquals(1f, w.distance(2800), .00001f)
        w.sample(2800, 1.25)
        assertTrue(w.rolling(3100))
        assertEquals(1.625f, w.distance(3300), .00001f)
        assertFalse(w.rolling(5100))
        assertEquals(3.75f, w.distance(7000), .00001f)
        w.sample(7100, Double.NaN)
        assertEquals(0.0, w.speed, 0.0)
        val frames = RoadFrames()
        val approach = frames.decode(mapOf("speedMps" to 1.25, "approachingStop" to true,
            "slowOrbit" to true))
        assertEquals(1.25, approach.speedMps, .00001)
        assertTrue(approach.approachingStop)
        assertFalse(approach.slowOrbit)
        assertEquals(0.0, frames.decode(mapOf("speedMps" to -1.0)).speedMps, 0.0)
    }

    @Test fun closeUpUsesModelMetresAcrossDensitiesAndLatitudes() {
        val assets = instrumentation.targetContext.assets
        assertEquals(AvatarMesh.models, VehicleCamera.sizes.keys)
        for ((name, size) in VehicleCamera.sizes) {
            val mesh = AvatarMesh.load(assets, name)
            assertEquals(size.length, mesh.lengthRadius * 2.0, .001)
            assertEquals(size.midHeight, mesh.midHeight.toDouble(), .001)
            for (lat in listOf(0.0, -38.0, 53.55, 66.0)) {
                for (density in listOf(1f, 1.75f, 2.625f)) {
                    val width = 392.0 * density
                    val z = VehicleCamera.zoom(lat, width / density, size.length)
                    val scale = VehicleCamera.pixelsPerMetre(lat, z, density)
                    val car = VehicleCamera.diameter(56.0 * density, width * .94,
                        size.length * scale / VehicleCamera.NORMALIZED_RADIUS, 1.0)
                    assertEquals(.705, car * VehicleCamera.NORMALIZED_RADIUS / width, .001)
                    assertEquals(size.length, car * VehicleCamera.NORMALIZED_RADIUS / scale, .001)
                }
            }
        }
        assertEquals(0.0, VehicleCamera.orbit(0.0), .001)
        assertEquals(360.0, VehicleCamera.orbit(8.75), .001)
    }

    @Test fun manuallyZoomedVehiclesGrowPastTheViewportAndReachPhysicalScale() {
        for ((id, size) in VehicleCamera.sizes) for (density in listOf(1f, 3f)) {
            for (lat in listOf(0.0, 47.0, 53.55, 64.0)) {
                var old = 0.0
                for (i in 0..140) {
                    val zoom = 21 + i / 40.0
                    val ppm = VehicleCamera.pixelsPerMetre(lat, zoom, density)
                    val diameter = VehicleCamera.navigationDiameter(size, density, zoom,
                        ppm, 240.0 * density, 0.0)
                    assertTrue("$id at $lat/$zoom", diameter > old)
                    if (old > 0) assertTrue(diameter < old * 1.025)
                    old = diameter
                    if (i == 140) {
                        val projected = diameter * VehicleCamera.NORMALIZED_RADIUS
                        assertTrue(projected > 390 * density)
                        assertEquals(size.length, projected / ppm, .001)
                    }
                }
            }
        }
    }

    @Test fun zoomedBodyCoversTheDisplayedLaneEvenOnAShortSplitScreen() {
        for (dp in listOf(1f, 1.75f, 3f)) {
            assertEquals(17.7 * dp, VehicleCamera.lanePixels(19.0, dp), .01)
            assertEquals(39.365 * dp, VehicleCamera.lanePixels(20.0, dp), .01)
            assertEquals(78.73 * dp, VehicleCamera.lanePixels(21.0, dp), .01)
            for ((id, size) in VehicleCamera.sizes) {
                var last = 0.0
                for (i in 0..80) {
                    val zoom = 17 + i / 20.0
                    val ppm = VehicleCamera.pixelsPerMetre(53.55, zoom, dp)
                    val diameter = VehicleCamera.navigationDiameter(size, dp, zoom, ppm,
                        175.0 * dp, 0.0)
                    val body = diameter * VehicleCamera.NORMALIZED_RADIUS * size.bodyWidth / size.length
                    assertTrue("$id at $zoom", body >= VehicleCamera.lanePixels(zoom, dp))
                    assertTrue("$id at $zoom", diameter >= last)
                    last = diameter
                    val closeUp = VehicleCamera.navigationDiameter(size, dp, zoom, ppm,
                        175.0 * dp, 1.0)
                    assertEquals(VehicleCamera.diameter(56.0 * dp, 175.0 * dp,
                        size.length * ppm / VehicleCamera.NORMALIZED_RADIUS, 1.0), closeUp, .001)
                }
            }
        }
    }

    @Test fun indefiniteOrbitKeepsConstantSpeedOnBothScreens() {
        assertEquals(0.0, VehicleCamera.slowOrbit(0.0), .00001)
        assertEquals(5.0, VehicleCamera.slowOrbit(2.0), .00001)
        for (t in listOf(2.0, 10.0, 100.0, 7200.0)) {
            assertEquals(360.0, VehicleCamera.slowOrbit(t + 72) - VehicleCamera.slowOrbit(t), .001)
        }
        val input = packet + ("slowOrbit" to true)
        val phone = RoadFrames()
        assertTrue(phone.decode(input).slowOrbit)
        assertTrue(phone.decode(emptyMap<String, Any>()).slowOrbit)
        assertFalse(phone.decode(mapOf("focus" to false)).slowOrbit)
        assertFalse(phone.decode(mapOf("focus" to true)).slowOrbit)
        assertTrue(RoadFrames().decode(input, retainCamera = true).slowOrbit)
    }

    @Test fun rotateFromActualPoseClampPitchAndCrossNorthWithoutAJump() {
        val angle = OrbitAngle(350.0, 55.0).drag(40f, 90f, 360f, 240f)
        assertEquals(10.0, angle.bearing, .001)
        assertEquals(25.0, angle.pitch, .001)
        assertEquals(60.0, angle.drag(0f, -300f, 360f, 240f).pitch, .001)
        assertEquals(0.0, angle.drag(0f, 300f, 360f, 240f).pitch, .001)
        assertEquals(angle, angle.drag(Float.NaN, 0f, 360f, 240f))
    }

    @Test fun returnDoesNotReverseWhenHeadingMovesAcrossTheOppositeAngle() {
        for (start in 0 until 360) {
            val turn = ReturnTurn(start.toDouble())
            assertEquals(179.0, turn.towards((start + 179.0) % 360), .001)
            assertEquals(181.0, turn.towards((start + 181.0) % 360), .001)
            assertEquals(180.0, turn.towards((start + 180.0) % 360), .001)
            val other = ReturnTurn(start.toDouble())
            assertEquals(-179.0, other.towards((start + 181.0) % 360), .001)
            assertEquals(-181.0, other.towards((start + 179.0) % 360), .001)
        }
    }

    @Test fun zoomAcrossNorthAndAntimeridianTakesTheShortArc() {
        val before = MapAim(RoadPoint(53.5, 179.99), 17.0, 358.0, 50.0, 300.0, 0.0)
        val after = MapAim(RoadPoint(53.6, -179.99), 21.0, 2.0, 60.0, 100.0, 50.0)
        val mid = before.towards(after, .5)
        assertEquals(53.55, mid.point.lat, .00001)
        assertEquals(180.0, kotlin.math.abs(mid.point.lon), .00001)
        assertEquals(0.0, mid.bearing % 360, .00001)
        assertEquals(19.0, mid.zoom, .001)
        assertEquals(55.0, mid.tilt, .001)
        assertEquals(200.0, mid.top, .001)
        assertEquals(25.0, mid.bottom, .001)
        assertEquals(after, before.towards(after, 1.0))
    }

    @Test fun focusSignalUpdatesAllLensesAndDropsOldGreenImmediately() {
        instrumentation.runOnMainSync {
            val lamp = FocusSignal(instrumentation.targetContext)
            lamp.layoutParams = FrameLayout.LayoutParams(108, 192)
            lamp.layout(0, 0, 108, 192)
            val bitmap = Bitmap.createBitmap(108, 192, Bitmap.Config.ARGB_8888)
            val phases = mapOf("red" to 1, "prepare" to 3, "amber" to 2, "green" to 4, "unknown" to 0)
            for ((phase, mask) in phases) {
                lamp.display(phase, 230f, 170f, 96f)
                bitmap.eraseColor(Color.TRANSPARENT)
                lamp.draw(Canvas(bitmap))
                assertEquals(230f, lamp.x + lamp.width / 2f, .01f)
                assertEquals(170f, lamp.y + lamp.height / 2f, .01f)
                assertEquals(.5f, lamp.scaleY, 0f)
                for (i in 0..2) {
                    val pixel = bitmap.getPixel(49, 40 + i * 54)
                    val bright = Color.red(pixel) > 180 || Color.green(pixel) > 180
                    assertEquals(phase, mask and (1 shl i) != 0, bright)
                }
            }
        }
    }

    @Test fun consumedDismissalCannotBecomeALongPressAndNextGestureStillWorks() {
        instrumentation.runOnMainSync {
            var choices = 0
            var dismiss = true
            val host = RoadTouch(instrumentation.targetContext) { _, _ -> choices++ }
            host.closeFocus = { dismiss }
            fun send(action: Int, elapsed: Long) {
                val e = MotionEvent.obtain(100L, 100L + elapsed, action, 32f, 44f, 0)
                try { host.dispatchTouchEvent(e) } finally { e.recycle() }
            }
            val hold = ViewConfiguration.getLongPressTimeout() + 100L
            send(MotionEvent.ACTION_DOWN, 0)
            dismiss = false
            send(MotionEvent.ACTION_UP, hold)
            assertEquals(0, choices)
            send(MotionEvent.ACTION_DOWN, 0)
            send(MotionEvent.ACTION_UP, hold)
            assertEquals(1, choices)
        }
    }

    @Test fun arrowAndMissingDriverNeverAllocateATextureOrMoveTheCamera() {
        instrumentation.runOnMainSync {
            val host = RoadTouch(instrumentation.targetContext) { _, _ -> fail() }
            host.layout(0, 0, 480, 800)
            val events = object : RoadEvents {
                override fun gesture() = fail()
                override fun choose(lat: Double, lon: Double) = fail()
                override fun failure() = fail()
                override fun loaded() = fail()
            }
            val controller = RoadAvatar(host, events, { null }, { fail() }, { fail() }, { fail() })
            val scene = RoadFrames().decode(packet)
            controller.resume()
            for (frame in listOf(scene.copy(avatar = "arrow"), scene.copy(avatar = "bad-id"),
                scene.copy(pins = emptyList()))) {
                controller.accept(frame)
                assertFalse(controller.selected)
                controller.place(PointF(240f, 400f), 0.0, 50.0, false)
                assertEquals(0, host.childCount)
            }
            controller.pause()
            controller.dispose()
            assertNull(host.closeFocus)
            assertNull(host.dragFocus)
            assertNull(host.dismissFocus)
        }
    }
}
