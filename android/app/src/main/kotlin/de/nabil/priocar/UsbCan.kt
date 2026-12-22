package de.nabil.priocar

import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.SystemClock
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Single-channel candleLight / gs_usb, classic 500 kbit/s only.
 * Protocol: linux/drivers/net/can/usb/gs_usb.c and candle-usb/candleLight_fw
 * include/gs_usb.h, src/usbd_gs_can.c, src/can/bxcan.c.
 *
 * Only endpoint zero adapter controls and a bulk IN endpoint are used.
 * The adapter must implement its advertised silent mode correctly. This
 * protocol has no way to attest the hardware or verify electrical isolation.
 */
internal object UsbCan {
    private const val HOST_FORMAT = 0
    private const val BITTIMING = 1
    private const val MODE = 2
    private const val BT_CONST = 4
    private const val DEVICE_CONFIG = 5
    private const val GET_TERMINATION = 13
    private const val LISTEN_ONLY = 1
    private const val SWITCHABLE_TERMINATION = 1 shl 11
    private const val VENDOR_INTERFACE = 0x41
    private const val POLL_MS = 150
    private const val PACKET = 64

    private class Input(val usb: UsbInterface, val endpoint: UsbEndpoint)

    private fun input(device: UsbDevice): Input? {
        if (device.vendorId != 0x1d50 || device.productId != 0x606f ||
            device.configurationCount != 1 || device.interfaceCount == 0) return null
        // Newer firmware also has a separate DFU interface. Never claim it.
        val usb = device.getInterface(0)
        if (usb.id != 0 || usb.alternateSetting != 0 || usb.endpointCount != 2 ||
            usb.interfaceClass != UsbConstants.USB_CLASS_VENDOR_SPEC ||
            usb.interfaceSubclass != 0xff || usb.interfaceProtocol != 0xff) return null
        // Classic candleLight descriptors can use 32-byte full-speed
        // endpoints. Other releases use 64. Each classic frame is 20 bytes.
        val packetSize = usb.getEndpoint(0).maxPacketSize
        if (packetSize != 32 && packetSize != PACKET) return null
        var incoming: UsbEndpoint? = null
        var paired = false
        for (i in 0 until usb.endpointCount) {
            val ep = usb.getEndpoint(i)
            if (ep.type != UsbConstants.USB_ENDPOINT_XFER_BULK || ep.maxPacketSize != packetSize) return null
            when (ep.address) {
                0x81 -> if (ep.direction == UsbConstants.USB_DIR_IN) incoming = ep
                0x02 -> paired = true
            }
        }
        return if (paired && incoming != null) Input(usb, incoming) else null
    }

    fun accepts(device: UsbDevice): Boolean = input(device) != null

    /** All methods run on the caller's worker. Return false on setup or USB
     * failure. A stopped worker resets channel zero before releasing it. */
    fun read(manager: UsbManager, device: UsbDevice, allowedIds: IntArray,
             receiver: (id: Int, bytes: ByteArray) -> Unit, active: () -> Boolean): Boolean {
        val port = input(device) ?: return false
        if (!active()) return true
        try {
            val connection = manager.openDevice(device) ?: return false
            try {
                // Do not unbind a system driver or another consumer.
                if (!connection.claimInterface(port.usb, false)) return false
                try {
                    return listen(Reader(connection, port), allowedIds, receiver, active)
                } finally {
                    connection.releaseInterface(port.usb)
                }
            } finally {
                connection.close()
            }
        } catch (_: RuntimeException) {
            // Permission can be revoked or the adapter unplugged at any time.
            return false
        }
    }

    internal interface Transport {
        fun control(type: Int, request: Int, value: Int, data: ByteArray): Int
        /** Positive length, zero for idle timeout, negative on disconnect. */
        fun receive(packet: ByteArray): Int
    }

    private class Reader(private val connection: UsbDeviceConnection, private val port: Input) : Transport {
        override fun control(type: Int, request: Int, value: Int, data: ByteArray) =
            connection.controlTransfer(type, request, value, 0, data, data.size, POLL_MS)

        override fun receive(packet: ByteArray): Int {
            val before = SystemClock.elapsedRealtime()
            val n = connection.bulkTransfer(port.endpoint, packet, packet.size, POLL_MS)
            // Android may return -1 for either a timeout or an unplugged
            // device. An immediate failure must never start a tight loop.
            if (n > 0) return n
            return if (SystemClock.elapsedRealtime() - before >= POLL_MS - 10) 0 else -1
        }
    }

    private fun words(vararg values: Int): ByteArray =
        ByteBuffer.allocate(4 * values.size).order(ByteOrder.LITTLE_ENDIAN).apply {
            for (value in values) putInt(value)
        }.array()

    private fun word(data: ByteArray, offset: Int) =
        (data[offset].toInt() and 255) or ((data[offset + 1].toInt() and 255) shl 8) or
            ((data[offset + 2].toInt() and 255) shl 16) or (data[offset + 3].toInt() shl 24)

    /** Compute a single exact 500 kbit/s timing from the advertised clock,
     * with 87.5% sample point. No negotiation or probing on the CAN bus. */
    private fun timing(caps: ByteArray): ByteArray? {
        val clock = word(caps, 4)
        val t1 = word(caps, 8)..word(caps, 12)
        val t2 = word(caps, 16)..word(caps, 20)
        val prescalers = word(caps, 28)..word(caps, 32)
        val step = word(caps, 36)
        if (clock <= 0 || t1.first < 1 || t2.first < 1 || word(caps, 24) < 1 ||
            prescalers.first < 1 || step < 1) return null
        for (quanta in intArrayOf(16, 8)) {
            val divisor = 500000 * quanta
            if (clock % divisor != 0) continue
            val brp = clock / divisor
            val seg2 = quanta / 8
            val seg1 = quanta - 1 - seg2
            if (seg1 in t1 && seg2 in t2 && brp in prescalers && (brp - prescalers.first) % step == 0) {
                return words(seg1 / 2, seg1 - seg1 / 2, seg2, 1, brp)
            }
        }
        return null
    }

    internal fun listen(io: Transport, allowedIds: IntArray, receiver: (Int, ByteArray) -> Unit,
                        active: () -> Boolean): Boolean {
        if (allowedIds.size !in 1..512) return false
        val allowed = BooleanArray(2048)
        for (id in allowedIds) {
            if (id !in allowed.indices) return false
            allowed[id] = true
        }
        fun get(request: Int, value: Int, buffer: ByteArray) =
            io.control(VENDOR_INTERFACE or UsbConstants.USB_DIR_IN, request, value, buffer) == buffer.size
        fun set(request: Int, value: Int, buffer: ByteArray) =
            io.control(VENDOR_INTERFACE, request, value, buffer) == buffer.size
        fun reset() = set(MODE, 0, words(0, 0))

        if (!active()) return true
        if (!set(HOST_FORMAT, 1, words(0xbeef))) return false
        val config = ByteArray(12)
        if (!active()) return true
        // icount is the highest channel number (zero for a single bus).
        if (!get(DEVICE_CONFIG, 1, config) || config[3].toInt() != 0) return false
        val caps = ByteArray(40)
        if (!active()) return true
        if (!get(BT_CONST, 0, caps)) return false
        val features = word(caps, 0)
        if (features and LISTEN_ONLY == 0) return false
        val timing = timing(caps) ?: return false
        if (features and SWITCHABLE_TERMINATION != 0) {
            val termination = ByteArray(4)
            if (!active()) return true
            if (!get(GET_TERMINATION, 0, termination) || word(termination, 0) != 0) return false
        }

        if (!active()) return true
        if (!reset()) return false
        if (!active()) return true
        if (!set(BITTIMING, 0, timing)) return false
        if (!active()) return true
        val packet = ByteArray(PACKET)
        val stopped: Boolean
        try {
            // This is the only START request. Neither acknowledgement nor
            // errors are transmitted by a controller in silent mode.
            if (!set(MODE, 0, words(1, LISTEN_ONLY))) return false
            while (active()) {
                val n = io.receive(packet)
                if (!active()) break
                if (n < 0) return false
                // Classic gs_host_frame without timestamp, padding or FD.
                // Reject echoes, extended, remote, error, overflow, and other
                // channels before allocating any payload for the caller.
                if (n != 20 || word(packet, 0) != -1 ||
                    packet[9].toInt() != 0 || packet[10].toInt() != 0) continue
                val id = word(packet, 4)
                val count = packet[8].toInt()
                if (id in allowed.indices && allowed[id] && count in 0..8) {
                    receiver(id, packet.copyOfRange(12, 12 + count))
                }
            }
        } finally {
            stopped = reset()
        }
        return stopped
    }
}
