package de.nabil.priocar

import android.content.Intent
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper
import androidx.car.app.*
import androidx.car.app.model.*
import androidx.car.app.navigation.NavigationManager
import androidx.car.app.navigation.NavigationManagerCallback
import androidx.car.app.navigation.model.MessageInfo
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.car.app.validation.HostValidator
import androidx.core.graphics.drawable.IconCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/** Android Auto owns its system bars, template chrome and navigation focus. */
class PrioCarService : CarAppService() {
    override fun createHostValidator(): HostValidator = HostValidator.Builder(this)
        .addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample).build()

    override fun onCreateSession(): Session = DriveSession()
    override fun onCreateSession(sessionInfo: SessionInfo): Session =
        if (sessionInfo.displayType == SessionInfo.DISPLAY_TYPE_CLUSTER) ClusterSession() else DriveSession()
}

private class DriveSession : Session() {
    private var screen: CarDrive? = null

    override fun onCreateScreen(intent: Intent): Screen {
        val root = CarDrive(carContext)
        screen = root
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) {
                root.close()
                screen = null
            }
        })
        root.open(CarDestination.from(intent))
        return root
    }

    override fun onNewIntent(intent: Intent) {
        CarDestination.from(intent)?.let { screen?.destination(it) }
    }

    override fun onCarConfigurationChanged(newConfiguration: Configuration) {
        screen?.configuration()
    }
}

internal class CarDrive(ctx: CarContext) : Screen(ctx), NavigationManagerCallback {
    private val map = ProjectionMap(ctx)
    private val voice = CarVoice(ctx) { message ->
        if (!closed) {
            toast(message)
            invalidate()
        }
    }
    private val frames = RoadFrames()
    private val main = Handler(Looper.getMainLooper())
    private val app = ctx.getCarService(AppManager::class.java)
    private val navigation = ctx.getCarService(NavigationManager::class.java)
    private val runtime = DriveRuntime.get(ctx)
    private var turn: CarTurn? = null
    private var running = false
    private var stopping = false
    private var closed = false
    private var status: String? = "PrioCar startet …"
    private var working = false
    private var ready = false
    private var queued: CarDestination? = null
    private var reviewMode = false
    private var simulation: ReviewDrive? = null
    private var routing = false
    private val expiry = Runnable {
        map.update(null, null, carContext.isDarkMode)
        present(null, "Keine aktuellen Fahrdaten", false, false)
    }

    fun open(initial: CarDestination?) {
        queued = initial
        navigation.setNavigationManagerCallback(this)
        app.setSurfaceCallback(map)
        runtime.attach(this)
        main.postDelayed(expiry, 12000)
    }

    fun close() {
        if (closed) return
        closed = true
        main.removeCallbacksAndMessages(null)
        endFocus()
        runCatching { navigation.clearNavigationManagerCallback() }
        runCatching { app.setSurfaceCallback(null) }
        voice.close()
        map.close()
        runtime.detach(this)
    }

    fun configuration() {
        // A fresh frame applies host DPI/night changes and full route geometry.
        if (!closed) runtime.request(this, "attach")
    }

    override fun onAutoDriveEnabled() {
        reviewMode = true
        toast("Testfahrt bei der nächsten Zielwahl")
    }

    override fun onStopNavigation() {
        // The host transferred navigation to another app. Do not steal it back
        // while a stale route update is still in the channel.
        if (!closed) stop()
    }

    private fun endFocus() {
        if (running) {
            running = false
            runCatching { navigation.navigationEnded() }
        }
        voice.update(null)
        ProjectionLocation.directions(null)
    }

    private fun stop() {
        stopping = true
        simulation = null
        routing = false
        turn = null
        endFocus()
        runtime.request(this, "stop") { stopping = false }
        invalidate()
    }

    fun sample(data: Map<*, *>) {
        if (closed) return
        main.removeCallbacks(expiry)
        main.postDelayed(expiry, 2400)
        val google = data["google"] == true
        val demo = data["demo"] == true
        val available = !google && !demo && data["located"] == true
        val busy = data["working"] == true
        val delta = data["road"] as? Map<*, *> ?: emptyMap<String, Any>()
        var road = if (available) frames.decode(delta, retainCamera = true) else null
        var panel = (data["panel"] as? Map<*, *>)?.let(PanelFrame::read)
        var info = if (available && !stopping && !busy) data["nav"] as? Map<*, *> else null
        if (reviewMode && road != null && info != null && !busy) {
            if (simulation == null) simulation = ReviewDrive(delta["steps"] as? List<*>, delta["distance"] as? Number)
            val simulated = simulation?.simulate(road, info)
            if (simulated == null) {
                stop()
                toast("Ziel erreicht · Testfahrt beendet")
                return
            }
            road = simulated.first
            info = simulated.second
            panel = null
        }
        if (info == null && !busy && data["status"] == "Freie Fahrt") simulation = null
        map.update(road, panel, carContext.isDarkMode)
        val next = info?.let(CarTurn::read)
        if (next != null && !next.offRoute && next.left <= 12 && next.cue.startsWith("Ziel")) {
            stop()
            toast("Ziel erreicht")
            return
        }
        val message = when {
            google -> "Im Stand die Google-Navigation am Handy beenden"
            demo -> "Im Stand das Hamburg-Beispiel am Handy beenden"
            !available && ProjectionLocation.denied -> "PrioCar im Stand am Handy öffnen und genauen Standort erlauben"
            !available -> (data["status"] as? String)?.let {
                if (it.contains("Handy")) "Im Stand · $it" else it
            } ?: "GPS-Signal fehlt"
            busy -> "Route wird berechnet …"
            data["status"] == "GPS-Signal fehlt" -> "GPS-Signal fehlt"
            else -> null
        }
        present(next, message, busy, available && !busy)
        if (ready) queued?.let {
            queued = null
            main.post { if (!closed) destination(it) }
        }
    }

    private fun present(next: CarTurn?, message: String?, busy: Boolean, usable: Boolean) {
        val changed = next != turn || status != message || working != busy || ready != usable
        turn = next
        status = message
        working = busy
        ready = usable
        if (next != null && !stopping) {
            if (!running) {
                running = runCatching { navigation.navigationStarted() }.isSuccess
            }
            voice.update(if (running && usable && !busy) next else null)
            if (changed && running) {
                runCatching { navigation.updateTrip(next.trip()) }
                ProjectionLocation.directions(next.notification())
            }
        } else endFocus()
        if (changed) invalidate()
    }

    fun destination(place: CarDestination) {
        if (!ready) {
            queued = place
            return
        }
        screenManager.popToRoot()
        showSearch(place)
    }

    private fun showSearch(place: CarDestination? = null) {
        if (closed || !ready || routing) return
        val search = CarSearch(carContext, this, place)
        screenManager.push(search)
        search.begin()
    }

    fun search(query: String, result: (Any?) -> Unit) = runtime.request(this, "search", query, result)

    fun route(place: CarDestination?) {
        if (closed || !ready || routing || stopping) return
        routing = true
        simulation = null
        runtime.request(this, if (place == null) "reroute" else "route", place?.args()) { error ->
            routing = false
            if (error is String) toast(error)
        }
    }

    private fun toast(value: String) {
        if (!closed) CarToast.makeText(carContext, value, CarToast.LENGTH_LONG).show()
    }

    private fun icon(id: Int, onClick: () -> Unit): Action = Action.Builder()
        .setIcon(CarIcon.Builder(IconCompat.createWithResource(carContext, id)).build())
        .setOnClickListener { onClick() }.build()

    private fun button(label: String, onClick: () -> Unit): Action =
        Action.Builder().setTitle(label).setOnClickListener { onClick() }.build()

    override fun onGetTemplate(): Template {
        val template = NavigationTemplate.Builder()
        val actions = ActionStrip.Builder()
        val current = turn
        if (current != null) {
            current.describe(template)
            if (current.offRoute) actions.addAction(button("Neu berechnen") { route(null) })
            actions.addAction(button("Route beenden") { stop() })
            actions.addAction(button(if (voice.enabled) "Stumm" else "Ansagen an") {
                voice.toggle()
                invalidate()
            })
        } else {
            status?.let { template.setNavigationInfo(MessageInfo.Builder(it).build()) }
            if (working) actions.addAction(button("Abbrechen") { stop() })
        }
        if (ready) {
            actions.addAction(button("Ziel suchen") { showSearch() })
            template.setMapActionStrip(ActionStrip.Builder().addAction(Action.PAN)
                .addAction(icon(R.drawable.car_plus) { map.zoom(1.0) })
                .addAction(icon(R.drawable.car_minus) { map.zoom(-1.0) })
                .addAction(icon(R.drawable.car_center) { map.recenter() }).build())
        } else if (!working) {
            actions.addAction(button("Erneut prüfen") {
                ProjectionLocation.enable(carContext)
                runtime.request(this, "attach")
            })
        }
        if (current == null && !working) actions.addAction(button("Schließen") { carContext.finishCarApp() })
        return template.setActionStrip(actions.build()).build()
    }
}
