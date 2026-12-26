package de.nabil.priocar

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DriveWindowsTest {
    private val raw = mapOf("signal" to "red", "seconds" to 18, "metres" to 240,
        "fix" to true, "kmh" to 32, "bound" to "max", "street" to "Schulterblatt")
    private val nav = mapOf("turn" to 132.1, "type" to "turn", "modifier" to "right",
        "cue" to "Rechts abbiegen · Neuer Wall", "laneMeters" to 132.1,
        "lanes" to listOf(listOf(-1,"left"),listOf(1,"straight","right"),listOf(0,"right")))
    private fun read(data: Map<*,*>) = DriveGlance.read(data, PanelFrame.read(data))

    @Test fun noDirectionOrWarningCanOutlastAFix() {
        val frame = raw + ("turnInfo" to nav)
        val active = read(frame)
        assertEquals("🔴18s", active.signal)
        assertEquals("max. 32 km/h", active.speedHint)
        assertEquals("max. ≈32 km/h", read(frame + ("uncertain" to true)).speedHint)
        assertEquals("📷240m", active.camera)
        assertEquals("→", active.glyph)
        assertEquals(130, active.turn?.next)
        assertTrue(active.description.contains("von links 2, 3"))
        val lost = read(frame + ("fix" to false))
        assertEquals(DriveGlance(), lost)
        assertNull(lost.turn)
        assertFalse(lost.description.contains("Schulterblatt"))
        assertTrue(lost.description.contains("Warte auf GPS"))
        assertNull(read(raw + ("turnInfo" to (nav + ("turn" to Double.NaN)))).turn)
    }

    @Test fun criticalTextUsesCurrentPhaseAndStaysShort() {
        assertEquals("📷1,8km", read(raw + ("metres" to 1800)).camera)
        assertEquals("📷–", read(raw + ("metres" to 1801)).camera)
        assertEquals("🔴", read(raw + ("queueMetres" to 73)).signal)
        assertEquals("🟢≈160s",read(raw + mapOf("uncertain" to true,"seconds" to 160,"signal" to "green")).signal)
        assertEquals("🟡",read(raw + ("signal" to "amber")).signal)
        assertEquals("🔴🟡",read(raw + ("signal" to "prepare")).signal)
        for (m in 0..1800) {
            val label = DriveGlance(PanelFrame(metres = m),true).camera
            assertTrue(label.length <= 7 && ' ' !in label)
        }
        for (t in 1..160) {
            val label = DriveGlance(PanelFrame(signal="red", seconds=t, uncertain=true),true).signal
            assertTrue(label.length <= 7 && ' ' !in label)
        }
    }

    @Test fun laneDirectionsRespectEarlierIntersectionsAndOffRoute() {
        val early = read(raw + ("turnInfo" to (nav + ("laneMeters" to 51.0))))
        assertTrue(early.turn!!.lanes!!.intermediate)
        assertEquals("50 m", early.primary)
        assertEquals(130, checkNotNull(early.turn).next)
        val missed = read(raw + ("turnInfo" to (nav + ("offRoute" to true))))
        assertNull(missed.turn?.lanes)
        assertEquals("!", missed.glyph)
        val invalid = read(raw + ("turnInfo" to (nav + ("lanes" to listOf(listOf(1,"right"))))))
        assertNull(invalid.turn?.lanes)
        assertEquals("◎",read(raw + ("turnInfo" to (nav + ("type" to "approach")))).glyph)
    }

    @Test fun capsuleReservesTheSensorAndAvoidsAShiftedSystemClock() {
        val centre = checkNotNull(CapsuleLayout.fit(1080,3f,96,
            android.graphics.Rect(501,8,579,94)))
        assertEquals(0,centre.top)
        assertEquals(0,centre.offset)
        assertTrue(centre.gap >= 78+24)
        assertTrue(centre.width <= 1080-2*345)
        assertTrue(centre.width - centre.gap >= 2*144)
        val noCutout = checkNotNull(CapsuleLayout.fit(720,2f,48,null))
        assertEquals(0,noCutout.top)
        assertTrue((720 + noCutout.width) / 2 < 498)
        assertTrue((noCutout.width - noCutout.gap) / 2 >= 120)
        val narrow = checkNotNull(CapsuleLayout.fit(640,2f,48,null))
        assertTrue(narrow.top > 48)
        for (sensor in listOf(
            android.graphics.Rect(0,0,136,136),
            android.graphics.Rect(584,0,720,136),
            android.graphics.Rect(200,0,520,80)
        )) {
            val below = checkNotNull(CapsuleLayout.fit(720,2f,58,sensor))
            assertTrue(below.top > sensor.bottom)
            assertEquals(0,below.offset)
            assertTrue(below.width < 720)
        }
        assertNull(CapsuleLayout.fit(100,2f,58,null))
    }

    @Test fun narrowCapsuleNeverClipsEmojiOrUnit() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.runOnMainSync {
            val v = CapsuleValue(instrumentation.targetContext)
            val density = v.resources.displayMetrics.density
            for (slot in listOf(48,61,78)) {
                val w = (slot*density).toInt()
                val h = (28*density).toInt()
                v.layout(0,0,w,h)
                val image = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
                val canvas = Canvas(image)
                for (value in listOf("📷130m","📷1,8km","🟢≈160s","🔴🟡","🚦–")) {
                    image.eraseColor(Color.TRANSPARENT)
                    v.text = value
                    v.draw(canvas)
                    var pixels = 0
                    for (y in 0 until h) for (x in 0 until w) {
                        if (Color.alpha(image.getPixel(x,y)) < 32) continue
                        assertTrue("clipped $value on $slot dp",x in 1 until w-1 && y in 1 until h-1)
                        pixels++
                    }
                    assertTrue("empty $value",pixels > 15*density*density)
                }
                image.recycle()
            }
        }
    }

    @Test fun overlayAndPictureChoicesRemainIndependent() {
        val data = mapOf("picture" to false, "indicator" to "status", "value" to "signal")
        assertEquals(DisplayOptions(false,Indicator.STATUS,true),DisplayOptions.read(data))
        assertEquals(DisplayOptions(true,Indicator.CAPSULE,true),
            DisplayOptions.read(data + mapOf("indicator" to "capsule","picture" to true)))
        assertEquals(DisplayOptions(),DisplayOptions.read(emptyMap<String,Any>()))
    }

    @Test fun smallWindowDrawsAnOpaqueNavigationRowAboveBothHints() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        instrumentation.runOnMainSync {
            val view = DriveMini(instrumentation.targetContext)
            for ((width,height) in listOf(160 to 96, 330 to 198, 480 to 300)) {
                view.layout(0,0,width,height)
                fun render(frame: DriveGlance): Bitmap {
                    view.glance = frame
                    val image=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888)
                    view.draw(Canvas(image))
                    return image
                }
                val navigating = render(read(raw + ("turnInfo" to nav)))
                assertTrue(view.contentDescription.contains("Neuer Wall"))
                val free = render(read(raw))
                assertFalse(view.contentDescription.contains("Neuer Wall"))
                val waiting = render(DriveGlance())
                assertFalse(free.sameAs(waiting))
                var light = 0
                var right = 0
                var navigation = 0
                for(y in 0 until height) for(x in 0 until width) {
                    val pixel = navigating.getPixel(x,y)
                    assertEquals(255,Color.alpha(pixel))
                    if (y < height/2) {
                        if (pixel != free.getPixel(x,y)) navigation++
                    } else if (Color.red(pixel)>155 && Color.green(pixel)>140) {
                        if (x<width/2) light++ else right++
                    }
                }
                assertTrue(navigation > width*height/4)
                assertTrue(light>20 && right>20)
                listOf(navigating,free,waiting).forEach { it.recycle() }
            }
        }
    }
}
