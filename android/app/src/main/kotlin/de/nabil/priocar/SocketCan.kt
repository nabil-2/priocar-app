package de.nabil.priocar

import androidx.annotation.Keep

/** Optional read-only source for a preconfigured, accessible SocketCAN controller. */
@Keep
internal object SocketCan {
    private val available by lazy {
        try {
            System.loadLibrary("priocar_can")
            true
        } catch (_: UnsatisfiedLinkError) {
            false
        } catch (_: SecurityException) {
            false
        }
    }

    private external fun openSocket(name: String, allowed: IntArray): Int
    private external fun nextFrame(fd: Int, payload: ByteArray): Int
    private external fun closeSocket(fd: Int)

    /**
     * Run on a worker. False means the interface is unavailable or disconnected.
     * True means the caller stopped listening. The receiver owns its payload copy.
     * No JNI callback or shared descriptor crosses threads.
     */
    fun read(
        interfaceName: String,
        allowedIds: IntArray,
        receiver: (id: Int, bytes: ByteArray) -> Unit,
        active: () -> Boolean
    ): Boolean {
        if (interfaceName != "can0" && interfaceName != "can1") return false
        if (allowedIds.size !in 1..512) return false
        val ids = allowedIds.copyOf()
        if (ids.any { it !in 0..0x7ff }) return false
        if (!active()) return true
        if (!available) return false
        val fd = openSocket(interfaceName, ids)
        if (fd < 0) return false
        try {
            val payload = ByteArray(8)
            while (active()) {
                // One 200 ms poll per call. Check cancellation again before delivery.
                val frame = nextFrame(fd, payload)
                if (frame == -2) continue
                if (frame < 0) return false
                val id = frame ushr 4
                val length = frame and 15
                if (id in ids && length <= payload.size && active()) {
                    receiver(id, payload.copyOf(length))
                }
            }
            return true
        } finally {
            closeSocket(fd)
        }
    }
}
