package de.nabil.priocar

import android.animation.ValueAnimator

/** One clock per visible map. Lift is in screen dp, never in geographic units. */
internal class CameraBob(private val onLift: (Float) -> Unit) {
    companion object {
        const val MAX_LIFT = 4f
    }

    var lift = 0f
        private set
    private var detailed = true
    private var lastTime = -1L
    private val animator = ValueAnimator.ofFloat(0f, MAX_LIFT).apply {
        // The default accelerate/decelerate curve has zero speed at both ends.
        duration = 1000L
        repeatCount = ValueAnimator.INFINITE
        repeatMode = ValueAnimator.REVERSE
        addUpdateListener {
            val now = it.currentPlayTime
            if (detailed || lastTime < 0 || now - lastTime >= 30) {
                lastTime = now
                publishLift(it.animatedValue as Float)
            }
        }
    }

    private fun publishLift(value: Float) {
        if (value == lift) return
        lift = value
        onLift(value)
    }

    fun update(enabled: Boolean, performanceMode: Boolean = true) {
        detailed = performanceMode
        if (!enabled || !ValueAnimator.areAnimatorsEnabled()) {
            if (animator.isStarted) animator.cancel()
            publishLift(0f)
        } else if (!animator.isStarted) {
            lastTime = -1L
            animator.start()
        }
    }

    fun destroy() {
        animator.cancel()
        animator.removeAllUpdateListeners()
    }
}
