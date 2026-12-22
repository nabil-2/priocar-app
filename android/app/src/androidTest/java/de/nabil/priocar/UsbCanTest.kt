package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** A fake USB control endpoint and receive queue. No vehicle or USB device. */
@RunWith(AndroidJUnit4::class)
class UsbCanTest {
    private data class Control(val type: Int, val request: Int, val value: Int, val bytes: List<Byte>)

    private class Fake : UsbCan.Transport {
        var clock = 48000000
        var features = 1
        var count = 0
        var termination = 0
        var step = 1
        var short = -1
        val controls = mutableListOf<Control>()
        val frames = mutableListOf<ByteArray>()
        val deliveries = mutableListOf<Pair<Int, List<Byte>>>()
        var polls = 0
        var live = true
        var unplug = false
        var cancelInRead = false

        override fun control(type: Int, request: Int, value: Int, data: ByteArray): Int {
            controls.add(Control(type, request, value, data.toList()))
            if (type == 0xc1) {
                val buf = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
                when (request) {
                    5 -> {
                        assertEquals(12, data.size)
                        buf.putInt(count shl 24).putInt(2).putInt(1)
                    }
                    4 -> {
                        assertEquals(40, data.size)
                        for (v in intArrayOf(features, clock, 1, 16, 1, 8, 4, 1, 1024, step)) {
                            buf.putInt(v)
                        }
                    }
                    13 -> buf.putInt(termination)
                    else -> fail("Unexpected adapter query")
                }
            } else {
                assertEquals(0x41, type)
                assertTrue(request in 0..2)
                if (request == 2) {
                    val mode = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
                    val run = mode.int
                    assertTrue(run in 0..1)
                    // RESET must be all zero. START must ONLY set LISTEN_ONLY.
                    assertEquals(run, mode.int)
                }
            }
            return data.size - if (controls.size == short) 1 else 0
        }

        override fun receive(packet: ByteArray): Int {
            polls++
            if (unplug) return -1
            if (cancelInRead || frames.isEmpty()) live = false
            if (frames.isEmpty()) return 0
            val frame = frames.removeAt(0)
            frame.copyInto(packet)
            return frame.size
        }

        fun read(ids: IntArray = intArrayOf(0x123)) = UsbCan.listen(this, ids,
            { id, bytes -> deliveries.add(id to bytes.toList()) }, { live })
    }

    private fun frame(id: Int = 0x123, dlc: Int = 3, echo: Int = -1, channel: Int = 0,
                      flags: Int = 0) = ByteBuffer.allocate(20).order(ByteOrder.LITTLE_ENDIAN)
        .putInt(echo).putInt(id).put(dlc.toByte()).put(channel.toByte()).put(flags.toByte())
        .put(0).put(byteArrayOf(4, -2, 0, 3, 10, 11, 12, 13)).array()

    private fun control(type: Int, request: Int, value: Int, vararg fields: Int): Control {
        val data = ByteBuffer.allocate(fields.size * 4).order(ByteOrder.LITTLE_ENDIAN)
        for (word in fields) data.putInt(word)
        return Control(type, request, value, data.array().toList())
    }

    @Test fun exactControlsAndOnlySilentStart() {
        for ((clock, brp) in listOf(48000000 to 6, 80000000 to 10)) {
            val io = Fake()
            io.clock = clock
            assertTrue(io.read())
            assertEquals(listOf(
                control(0x41, 0, 1, 0xbeef),
                Control(0xc1, 5, 1, ByteArray(12).toList()),
                Control(0xc1, 4, 0, ByteArray(40).toList()),
                control(0x41, 2, 0, 0, 0),
                control(0x41, 1, 0, 6, 7, 2, 1, brp),
                control(0x41, 2, 0, 1, 1),
                control(0x41, 2, 0, 0, 0)
            ), io.controls)
            assertEquals(500000, clock / (brp * (1 + 6 + 7 + 2)))
        }
    }

    @Test fun noSilentFeatureOrWrongBusConfigurationNeverStarts() {
        val rejected = listOf(
            Fake().apply { features = 0x1fe },
            Fake().apply { count = 1 },
            Fake().apply { clock = 47999999 },
            Fake().apply { step = 0 },
            Fake().apply { features = 0x801; termination = 1 }
        )
        for (io in rejected) {
            assertFalse(io.read())
            assertFalse(io.controls.any { it.request == 2 })
            assertEquals(0, io.polls)
        }
        val compatible = Fake().apply { features = 0x801 }
        assertTrue(compatible.read())
        assertEquals(1, compatible.controls.count { it.request == 13 && it.type == 0xc1 })
    }

    @Test fun shortTransferAndUnplugFailClosed() {
        val reset = control(0x41, 2, 0, 0, 0)
        for (i in 1..7) {
            val io = Fake().apply { short = i }
            assertFalse(io.read())
            if (i <= 6) assertEquals(0, io.polls)
            if (i >= 6) assertEquals(reset, io.controls.last())
        }
        val io = Fake().apply { unplug = true }
        assertFalse(io.read())
        assertEquals(reset, io.controls.last())
    }

    @Test fun onlyWhitelistedClassicFramesWithTheirActualLengthAreDelivered() {
        val io = Fake()
        io.frames.addAll(listOf(
            byteArrayOf(), frame().copyOf(19), frame().copyOf(24), frame().copyOf(64),
            frame(id = 0x124), frame(id = 0x923), frame(echo = 0), frame(channel = 1),
            frame(id = Int.MIN_VALUE or 0x123), frame(id = 0x40000123), frame(id = 0x20000123),
            frame(flags = 2), frame(flags = 1), frame(dlc = 9), frame(dlc = 255),
            frame(), frame(id = 0x7ff, dlc = 8), frame(dlc = 0)
        ))
        assertTrue(io.read(intArrayOf(0x123, 0x7ff)))
        assertEquals(listOf(
            0x123 to byteArrayOf(4, -2, 0).toList(),
            0x7ff to byteArrayOf(4, -2, 0, 3, 10, 11, 12, 13).toList(),
            0x123 to emptyList<Byte>()
        ), io.deliveries)
    }

    @Test fun noTrafficWithoutFiltersAndNoDeliveryAfterCancellation() {
        for (ids in listOf(intArrayOf(), intArrayOf(-1), intArrayOf(0x800), IntArray(513))) {
            val io = Fake()
            assertFalse(io.read(ids))
            assertTrue(io.controls.isEmpty())
        }
        val io = Fake().apply { cancelInRead = true; frames.add(frame()) }
        assertTrue(io.read())
        assertTrue(io.deliveries.isEmpty())
        assertEquals(control(0x41, 2, 0, 0, 0), io.controls.last())
    }
}
