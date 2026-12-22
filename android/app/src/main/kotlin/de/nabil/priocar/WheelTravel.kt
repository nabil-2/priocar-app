package de.nabil.priocar

/** Integrate successive measured speeds on the monotonic display clock.
 * A lost speed update must never leave the wheels coasting indefinitely. */
internal class WheelTravel {
    private var at = -1L
    private var metres = 0.0
    var speed = 0.0
        private set

    fun sample(now: Long, metresPerSecond: Double) {
        metres = total(now)
        at = now
        speed = metresPerSecond.takeIf { it.isFinite() && it in 0.0..100.0 } ?: 0.0
    }

    private fun total(now: Long): Double =
        metres + speed * (now - at).coerceIn(0L, 2200L) * .001

    fun rolling(now: Long) = speed > 0.0 && now - at in 0L until 2200L
    fun distance(now: Long) = total(now).toFloat()
}
