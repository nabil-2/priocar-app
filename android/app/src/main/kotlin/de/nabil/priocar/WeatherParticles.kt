package de.nabil.priocar

import kotlin.math.*

/** A small, stable set of particles. Distances use the shorter viewport
 * dimension. The same field survives GPS, pitch and weather changes. */
internal class WeatherParticles {
    class Drop(val index: Int) {
        private fun seed(step: Double) = ((index + 1) * step) % 1.0
        val depth = .52 + .66 * seed(.7548776662)
        val rank = seed(.5698402910)
        var x = seed(.6180339887)
        var y = seed(.4142135624)
        var dx = 0.0
        var dy = 0.0
        private var phase = 2 * PI * seed(.313708499)
        val flutter get() = sin(phase)

        fun shape(kind: Int) = when {
            kind != RoadWeather.SLEET -> kind
            index % 3 == 0 -> RoadWeather.SNOW
            else -> RoadWeather.RAIN
        }

        fun move(field: DoubleArray, total: Double, dt: Double, wind: Double, travel: Double,
                 pitch: Double, width: Double, height: Double) {
            // Cross-fade velocity too, so remaining rain streaks do not
            // abruptly slow down halfway through a change to snow.
            val flake = if (index % 3 == 0) field[2] else 0.0
            val snow = (field[3]+flake)/total
            val speed = (1.24*(field[1]+field[2]-flake) + .61*field[4] +
                1.46*field[5] + 1.84*field[6])/total + .18*snow
            val drift = .086 * flutter * snow
            val side = wind.coerceIn(-16.0,16.0) * (.036-.011*snow)
            val rush = travel.coerceIn(0.0,45.0) * .014
            dx = (drift + side + (x-.5)*rush*pitch)*depth
            dy = (speed*(.64+.36*pitch) + rush*(.2+.65*y))*depth
            if (dt <= 0.0) return
            phase += dt * (1.2 + depth)
            // Wrap outside the canvas, including the tail of a rain streak.
            fun wrap(v: Double) = v - 1.12*floor((v+.06)/1.12)
            x = wrap(x + dx*dt/width)
            y = wrap(y + dy*dt/height)
        }
    }

    private val drops = Array(148) { Drop(it) }

    fun visit(blend: WeatherBlend, seconds: Double, speed: Double, tilt: Double,
              aspect: Double, draw: (Drop, Int, Double) -> Unit) {
        val width = max(1.0,aspect)
        val height = max(1.0,1.0/aspect)
        val pitch = sin(Math.toRadians(tilt))
        val total = (1..6).sumOf { blend.current[it] }
        if (total <= .001) return
        val count = min(drops.size,(width*height*77).roundToInt())
        for (i in 0 until count) {
            val p = drops[i]
            p.move(blend.current,total,seconds.coerceIn(0.0,.12),blend.windRight,speed,pitch,width,height)
            for (kind in 1..6) {
                val amount = blend.current[kind]
                if (amount <= .001) continue
                val alpha = SkyModel.smooth((amount - p.rank + .09)/.18) *
                    SkyModel.smooth(amount/.22)
                if (alpha > .001) draw(p, p.shape(kind), alpha)
            }
        }
    }
}
