package de.nabil.priocar

import android.os.Handler
import android.os.Looper
import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.MessageTemplate
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner

/** A pending route stays uncommitted until this centre-screen choice returns. */
internal class CarRangeChoice(
    ctx: CarContext,
    private val confirm: Boolean,
    private val data: Map<*, *>,
    private val reply: (Any?) -> Unit,
) : Screen(ctx) {
    private val main = Handler(Looper.getMainLooper())
    private val timeout = Runnable { cancel() }
    private var done = false
    private var chooseType = false

    fun show() {
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) = complete(null, dismiss = false)
        })
        // A host can reject or never display a template. Never leave a
        // pending route blocking the phone or interpret silence as consent.
        main.postDelayed(timeout, 45_000)
        runCatching {
            onGetTemplate() // validate payload and host action constraints before pushing
            screenManager.push(this)
            if (screenManager.top !== this) cancel()
        }.onFailure { cancel() }
    }

    fun cancel() = complete(null)

    private fun complete(value: Any?, dismiss: Boolean = true) {
        if (done) return
        done = true
        main.removeCallbacks(timeout)
        if (dismiss) runCatching { finish() }
        reply(if (confirm) value == true else value)
    }

    private fun button(label: String, answer: Any): Action {
        val typePage = chooseType
        return Action.Builder().setTitle(label).setOnClickListener {
            if (done || typePage != chooseType ||
                !lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) ||
                runCatching { screenManager.top !== this }.getOrDefault(true)) return@setOnClickListener
            if (answer == "choose") {
                chooseType = true
                runCatching { invalidate() }.onFailure { cancel() }
            } else complete(answer)
        }.build()
    }

    @Suppress("DEPRECATION")
    override fun onGetTemplate(): MessageTemplate {
        fun message(title: String, body: String) = MessageTemplate.Builder(body)
            .setHeaderAction(Action.BACK).setTitle(title)
        val electric = data["electric"] as? Boolean
        if (confirm) {
            val name = (data["name"] as String).replace(Regex("\\s+"), " ").trim().take(60)
            val km = data["km"] as Int
            val extra = data["extra"] as Int
            require(name.isNotEmpty() && km >= 0 && extra >= 0 && electric != null)
            return message(if (electric) "Ladestopp" else "Tankstopp",
                "$name in $km km · $extra km Umweg. Verfügbarkeit ungeprüft.")
                .addAction(button("Mit Stopp starten", true))
                .addAction(button("Abbrechen", false)).build()
        }
        val privacy = "Suchgebiet an Photon, Start, Stopp und Ziel an OSRM."
        if (chooseType) {
            return message("Stopp suchen", privacy)
                .addAction(button("Tankstelle", "fuel"))
                .addAction(button("Ladepunkt", "charge")).build()
        }
        val range = data["rangeKm"] as Int
        val trip = data["tripKm"] as Int
        require(trip >= 0)
        val search = range > 0 && data["offline"] == false
        val details = if (search) privacy else "Keine Stoppsuche verfügbar."
        val notice = message(if (range < trip) "Reichweite knapp" else "Wenig Reserve",
            "Reichweite ${range.coerceAtLeast(0)} km · Route $trip km. $details")
            .addAction(button("Direkt starten", "direct"))
        if (search) notice.addAction(when (electric) {
            true -> button("Ladestopp", "charge")
            false -> button("Tankstopp", "fuel")
            null -> button("Stopp suchen", "choose")
        })
        return notice.build()
    }
}
