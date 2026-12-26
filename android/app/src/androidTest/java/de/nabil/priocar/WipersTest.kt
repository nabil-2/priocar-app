package de.nabil.priocar

import androidx.test.platform.app.InstrumentationRegistry
import java.nio.ByteOrder
import java.util.zip.CRC32
import org.junit.Assert.*
import org.junit.Test

class WipersTest {
    private val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets

    @Test fun allModelsSweepAndReturnInOneOpaqueBuffer() {
        for (model in "gt3rs spider lc70 g63 s63 bodo rs3 rs6 rs7 golf6r".split(" ")) {
            val wipers = requireNotNull(Wipers.load(assets, model)) { model }
            val buffer = wipers.pose(0f)
            assertTrue(buffer.isDirect)
            assertEquals(ByteOrder.LITTLE_ENDIAN, buffer.order())
            val size = buffer.remaining()
            assertTrue(size in 96..240000 && size % 96 == 0)
            val snapshot = ByteArray(size)
            fun sample(phase: Float): Long {
                assertSame(buffer, wipers.pose(phase))
                assertEquals(0, buffer.position())
                assertEquals(size, buffer.limit())
                for (i in 0 until size step 32) {
                    check(buffer.getFloat(i) in -1f..1f)
                    check(buffer.getFloat(i + 4) in .6f..2f)
                    check(buffer.getFloat(i + 8) in -1.6f..0f)
                    val x = buffer.getFloat(i + 12)
                    val y = buffer.getFloat(i + 16)
                    val z = buffer.getFloat(i + 20)
                    check(x * x + y * y + z * z in .995f..1.005f)
                    check(buffer.get(i + 29).toInt() == 0 && buffer.get(i + 31).toInt() == 0)
                }
                // All triangles need nonzero area, including end caps and
                // intersections of the small bevels along the arm.
                for (i in 0 until size step 96) {
                    val ux = buffer.getFloat(i + 32) - buffer.getFloat(i)
                    val uy = buffer.getFloat(i + 36) - buffer.getFloat(i + 4)
                    val uz = buffer.getFloat(i + 40) - buffer.getFloat(i + 8)
                    val vx = buffer.getFloat(i + 64) - buffer.getFloat(i)
                    val vy = buffer.getFloat(i + 68) - buffer.getFloat(i + 4)
                    val vz = buffer.getFloat(i + 72) - buffer.getFloat(i + 8)
                    val x = uy * vz - uz * vy
                    val y = uz * vx - ux * vz
                    val z = ux * vy - uy * vx
                    check(x * x + y * y + z * z > 1e-18f)
                }
                buffer.get(snapshot)
                return CRC32().apply { update(snapshot) }.value
            }
            val parked = sample(0f)
            buffer.limit(32)
            assertEquals(parked, sample(Float.NaN))
            val moving = sample(.427f)
            val upper = sample(1f)
            assertNotEquals(parked, moving)
            assertNotEquals(parked, upper)
            assertNotEquals(moving, upper)
            assertEquals(upper, sample(2f))
            assertEquals(moving, sample(.427f))
            assertEquals(parked, sample(-1f))
        }
    }

    @Test fun missingOrCorruptAssetsAreOptional() {
        assertNull(Wipers.load(assets, "unknown"))
        assertNull(Wipers.load(assets, "../rs3"))
        val shape = assets.open("garage/wipers.wit").use { it.readBytes() }
        val motion = assets.open("garage/g63.wip").use { it.readBytes() }
        motion[motion.size - 8] = (motion[motion.size - 8].toInt() xor 1).toByte()
        assertTrue(runCatching {
            Wipers.decode(shape.inputStream(), motion.inputStream())
        }.isFailure)
        assertTrue(runCatching {
            Wipers.decode(shape.copyOf(18).inputStream(), motion.inputStream())
        }.isFailure)
    }
}
