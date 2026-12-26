package de.nabil.priocar

import android.graphics.Bitmap
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class TripNoticeTest {
    private val camera = mapOf("metres" to 240, "street" to "Eine sehr lange Straße ".repeat(9),
        "direction" to 225.0)
    private fun sample(vararg args: Pair<String, Any>) = PanelFrame.read(mapOf(*args))

    @Test fun bothHintsFitWithoutStreetNamesOrDuplicateValues() {
        val frame = PanelFrame.read(camera + mapOf(
            "signal" to "red", "bound" to "max", "kmh" to 32, "seconds" to 18))
        assertEquals("Grün in 18 s · max. 32 km/h" to "Blitzer · 240 m", frame.compact)
        assertTrue(frame.detail.contains("lange Straße"))
        assertTrue(frame.hasHint)
        assertEquals("Blitzer · 240 m" to "", PanelFrame.read(camera).compact)
        assertEquals("Ampel Gelb" to "", sample("signal" to "amber").compact)
        assertEquals("Ampel Rot-Gelb" to "", sample("signal" to "prepare").compact)
        assertFalse(PanelFrame().hasHint)
    }

    @Test fun predictionsNeverCarryStaleSpeedOrNoisyCameraLabels() {
        val f = sample("signal" to "green", "seconds" to 21, "bound" to "max",
            "kmh" to 43, "uncertain" to true)
        assertEquals("Rot in ca. 21 s" to "", f.compact)
        val longest = PanelFrame.read(camera + mapOf(
            "signal" to "red", "bound" to "max", "kmh" to 100,
            "seconds" to 160, "uncertain" to true))
        assertEquals("Grün in ≈160s · max. ≈100km/h" to "Blitzer · 240 m", longest.compact)
        assertTrue(longest.compact.first.length <= 30)
        assertTrue(longest.title.contains("ca. 160 s"))
        assertEquals("Ampel Rot" to "", sample("signal" to "red","seconds" to 0).compact)
        val q = PanelFrame.read(camera + mapOf("signal" to "red", "queueMetres" to 70,
            "seconds" to 25, "kmh" to 34, "bound" to "max"))
        assertEquals("Rot · Rückstau 70 m" to "Blitzer · 240 m", q.compact)
        assertFalse(PanelFrame.read(mapOf("metres" to 1801)).hasHint)
    }

    @Test fun pictureContainsBothRegionsAndFitsTheNotificationBudget() {
        val frame = PanelFrame.read(camera + mapOf("signal" to "red",
            "seconds" to 18, "bound" to "max", "kmh" to 32))
        fun artwork(f: PanelFrame): Bitmap = PanelArt.draw(f, 576, 256)
        val original = artwork(frame)
        val green = artwork(frame.copy(signal="green"))
        val changed = artwork(frame.copy(metres=82))
        fun delta(other: Bitmap, from: Int, to: Int): Int {
            var n = 0
            for (y in from until to) for (x in 0 until 576)
                if (original.getPixel(x,y) != other.getPixel(x,y)) n++
            return n
        }
        try {
            assertTrue(original.byteCount < 600*1024)
            assertTrue(delta(green,0,143)>100)
            assertTrue(delta(changed,146,256)>100)
            assertEquals(0,delta(changed,0,140))
        } finally {
            original.recycle()
            green.recycle()
            changed.recycle()
        }
    }
}
