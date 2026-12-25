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
import androidx.car.app.navigation.model.Trip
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

internal class CarDrive(ctx: CarContext) : Screen(ctx), NavigationManagerCallback, CarSearchHost {
    private val map = ProjectionMap(ctx)
    private val speed = AndroidAutoSpeed(ctx)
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
    private val hostApi by lazy { runCatching { carContext.carAppApiLevel }.getOrDefault(2) }
    private var turn: CarTurn? = null
    private var running = false
    private var stopping = false
    private var closed = false
    private var status: String? = "PrioCar startet …"
    private var working = false
    private var phoneBusy = false
    private var ready = false
    private var queued: CarDestination? = null
    private var reviewMode = false
    private var simulation: ReviewDrive? = null
    private var routing = false
    private var routeActive = false
    private var routeId: Long? = null
    private var answeredDetour: Long? = null
    private var stoppedId: Long? = null
    private var requestId = 0L
    private var choice: CarRangeChoice? = null
    private var options: CarRouteOptions? = null
    private var reviewPending = false
    private var reviewFrame: Pair<RoadFrame, Map<*, *>>? = null
    private val expiry = Runnable {
        choice?.cancel()
        map.update(null, null, carContext.isDarkMode)
        present(null, "Keine aktuellen Fahrdaten", working, false, routeActive)
    }

    fun open(initial: CarDestination?) {
        queued = initial
        map.onActionsChanged = { if (!closed) invalidate() }
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onResume(owner: LifecycleOwner) { speed.sync(mayAsk = true) }
            override fun onPause(owner: LifecycleOwner) { map.dismissFocus() }
        })
        // Retire the earlier surface and navigation callbacks before binding
        // their replacements on a reconnect using the same host services.
        runtime.attach(this)
        navigation.setNavigationManagerCallback(this)
        app.setSurfaceCallback(map)
        speed.sync(mayAsk = false)
        main.postDelayed(expiry, 12000)
    }

    fun close() {
        if (closed) return
        closed = true
        choice?.cancel()
        options?.cancel()
        speed.close()
        requestId++
        queued = null
        clearReview()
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
        if (closed) return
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

    private fun clearReview() {
        simulation = null
        reviewFrame = null
        reviewPending = false
    }

    private fun cancelRequest() {
        if (closed || stopping || !working || phoneBusy) return
        val ticket = ++requestId
        routing = false
        choice?.cancel()
        clearReview()
        // A replacement calculation does not own the route already in use.
        // Keep its focus and geometry until the next fresh maneuver arrives.
        present(null, "Route wird aktualisiert …", false, false, routeActive)
        runtime.request(this, "cancelRequest") { error ->
            if (!closed && ticket == requestId && error is String) toast(error)
        }
    }

    private fun stop() {
        if (closed || stopping) return
        val ticket = ++requestId
        stoppedId = routeId
        stopping = true
        choice?.cancel()
        queued = null
        clearReview()
        routing = false
        map.update(null, null, carContext.isDarkMode)
        present(null, null, false, ready, false)
        runtime.request(this, "stop") { error ->
            if (ticket == requestId && !closed) {
                stopping = false
                if (error is String) toast(error)
            }
        }
    }

    fun sample(data: Map<*, *>) {
        if (closed) return
        speed.sync(mayAsk = lifecycle.currentState == androidx.lifecycle.Lifecycle.State.RESUMED)
        main.removeCallbacks(expiry)
        main.postDelayed(expiry, 2400)
        val demo = data["demo"] == true
        val available = !demo && data["located"] == true
        val fresh = available && data["fresh"] != false
        if (!fresh || data["routingFromCar"] == false) choice?.cancel()
        val incoming = (data["routeId"] as? Number)?.toLong()
        val blocked = stopping || (incoming != null && incoming == stoppedId)
        val active = !demo && !blocked &&
            (data["activeRoute"] as? Boolean ?: (data["nav"] is Map<*, *>))
        val busy = !stopping && !demo && (routing || data["working"] == true)
        val previousPhoneBusy = phoneBusy
        phoneBusy = busy && !routing && data["routingFromCar"] == false
        val delta = data["road"] as? Map<*, *> ?: emptyMap<String, Any>()
        var road = if (available) frames.decode(delta, retainCamera = true) else null
        // Keep location and route state independent. A parked position can
        // outlive the warning data. A route can outlive both.
        if (road != null && (!active || !fresh)) {
            road = road.copy(
                pins = road.pins.filter {
                    when {
                        it.routePlace -> active
                        else -> it.id == "car" || it.savedPlace || fresh
                    }
                },
                route = if (active) road.route else emptyList(),
                routeTraffic = if (active) road.routeTraffic else null,
                routeSource = if (active) road.routeSource else null
            )
        }
        var panel = if (fresh) (data["panel"] as? Map<*, *>)?.let(PanelFrame::read) else null
        var info = if (active && fresh && !busy) data["nav"] as? Map<*, *> else null
        val changedRoute = active && incoming != routeId
        if (changedRoute) {
            routeId = incoming
            answeredDetour = null
            turn = null
            simulation = null
            reviewFrame = null
            map.recenter(resetZoom = false)
        }
        if (!active && !busy) clearReview()
        if (reviewPending && active && road != null && (!busy || changedRoute)) {
            simulation = ReviewDrive(delta["steps"] as? List<*>, delta["distance"] as? Number,
                delta["laneSteps"] as? List<*>)
            reviewPending = false
        }
        val replay = simulation
        if (active && !busy && replay != null) {
            val source = reviewFrame ?: if (road != null && info != null) road to info else null
            if (source != null) {
                // Review owns its geometry. Apply vehicle and rendering
                // changes without restarting the simulated drive.
                val previous = source.first
                val look = if (road != null && road !== previous) {
                    previous.copy(avatar = road.avatar, vehiclePaint = road.vehiclePaint,
                        performanceMode = road.performanceMode,
                        pins = road.pins.filter { it.savedPlace } + previous.pins.filter { it.routePlace })
                } else previous
                val simulated = replay.simulate(look, source.second)
                if (simulated == null) {
                    stop()
                    toast("Ziel erreicht · Testfahrt beendet")
                    return
                }
                reviewFrame = simulated
                road = simulated.first
                info = simulated.second
                panel = null
            }
        }
        val next = info?.let(CarTurn::read)?.let {
            if (it.detour != null && (replay != null || reviewPending || routeId == null ||
                    it.detour.id == answeredDetour)) it.copy(detour = null) else it
        }
        // Keep previews tied to a real live position on both displays.
        val canPreview = data["canFocus"] == true && fresh && !busy && !blocked &&
            replay == null && !reviewPending && (!active || next != null && !next.offRoute)
        // The channel sends the complete polyline only when a route changes.
        // On the following ticks the normal road frame contains its live tail.
        val whole = if (next != null && !next.offRoute) frames.fullRoute else emptyList()
        // A simulated car on a review route is not at the live fix.
        val limit = if (fresh && replay == null && !reviewPending) ProjectionLimit.read(data) else null
        map.update(road, panel, carContext.isDarkMode, canPreview, whole, limit)
        val metresLeft = (info?.get("remaining") as? Number)?.toDouble()
        if (next != null && !next.offRoute && metresLeft != null && metresLeft in 0.0..12.0 &&
            next.kind == androidx.car.app.navigation.model.Maneuver.TYPE_DESTINATION) {
            stop()
            toast("Ziel erreicht")
            return
        }
        val message = when {
            demo -> "Im Stand das Hamburg-Beispiel am Handy beenden"
            next != null -> null
            phoneBusy -> "Route wird am Handy berechnet …"
            busy -> "Route wird berechnet …"
            !available && ProjectionLocation.denied -> "PrioCar im Stand am Handy öffnen und genauen Standort erlauben"
            !available -> (data["status"] as? String)?.let {
                if (it.contains("Handy")) "Im Stand · $it" else it
            } ?: "GPS-Signal fehlt"
            !fresh -> data["status"] as? String ?: "GPS-Signal fehlt"
            active -> "Route wird aktualisiert …"
            else -> null
        }
        present(next, message, busy, (fresh || reviewFrame != null) && !busy, active,
            force = changedRoute || previousPhoneBusy != phoneBusy)
        if (ready && !stopping) queued?.let { target ->
            main.post { if (!closed && queued === target) destination(target) }
        }
    }

    private fun present(next: CarTurn?, message: String?, busy: Boolean, usable: Boolean,
                        active: Boolean, force: Boolean = false) {
        if (force || !usable || busy || active != routeActive) options?.cancel()
        val changed = force || next != turn || status != message || working != busy || ready != usable ||
            active != routeActive
        routeActive = active
        turn = next
        status = message
        working = busy
        ready = usable
        if (next != null && !stopping) {
            val starting = !running
            if (starting) running = runCatching { navigation.navigationStarted() }.isSuccess
            voice.update(if (running && usable && !busy) next else null)
            if ((changed || starting) && running) {
                runCatching { navigation.updateTrip(next.trip(hostApi)) }
                ProjectionLocation.directions(next.notification())
            }
        } else if (active && running) {
            // Clear previous turn instructions on HUD and phone without
            // claiming navigation focus again on the next GPS fix.
            voice.update(null)
            ProjectionLocation.directions(null)
            if (changed) runCatching { navigation.updateTrip(Trip.Builder().setLoading(true).build()) }
        } else endFocus()
        if (changed) invalidate()
    }

    fun destination(place: CarDestination) {
        if (closed) return
        if (!ready || stopping || routing) {
            queued = place
            return
        }
        queued = null
        screenManager.popToRoot()
        showSearch(place)
    }

    private fun showSearch(place: CarDestination? = null) {
        if (closed || !ready || routing) return
        map.dismissFocus()
        val search = CarSearch(carContext, this, place)
        screenManager.push(search)
        search.begin()
    }

    override fun findPlaces(query: String, mode: CarLookup, result: (Any?) -> Unit) {
        if (closed) return
        runtime.request(this, mode.method, query, result)
    }

    override fun cancelSearch() {
        if (!closed) runtime.request(this, "cancelSearch")
    }

    override fun selectDestination(place: CarDestination) {
        if (reviewMode) {
            if (route(place)) screenManager.popToRoot()
        } else showOptions(place)
    }

    private fun showOptions(place: CarDestination? = null) {
        if (closed || options != null) return
        if (!ready || routing || stopping) {
            toast(if (working || routing) "Route wird bereits berechnet" else "Standort noch nicht verfügbar")
            return
        }
        val id = routeId
        val ticket = requestId
        val active = routeActive
        val args = when {
            place != null -> mapOf("goal" to place.args())
            active && id != null -> mapOf("routeId" to id)
            else -> return
        }
        fun valid() = !closed && ready && !routing && !stopping && ticket == requestId &&
            active == routeActive && id == routeId
        map.dismissFocus()
        val menu = CarRouteOptions(carContext, place?.name, { reply ->
            if (valid()) runtime.request(this, "routeOptions", args, reply)
            else options?.cancel()
        }) { selected ->
            options = null
            val accepted = selected != null && valid()
            val offer = selected?.id
            if (!closed && (!accepted || offer == null)) runtime.request(this, "cancelRouteOptions")
            if (accepted) {
                screenManager.popToRoot()
                when {
                    offer != null -> {
                        runtime.request(this, "selectRoute", args + ("id" to offer)) { error ->
                            if (!closed && ticket == requestId && error is String) toast(error)
                        }
                    }
                    place != null -> route(place)
                    else -> showSearch()
                }
            }
        }
        menu.onTimeout = {
            if (options === menu && !closed) runtime.request(this, "cancelRouteOptions")
        }
        options = menu
        runCatching {
            screenManager.push(menu)
            check(screenManager.top === menu)
        }.onFailure {
            menu.cancel()
            toast("Routenauswahl nicht verfügbar")
        }
    }

    fun route(place: CarDestination?): Boolean {
        if (closed || !ready || routing || stopping) {
            if (!closed) toast(if (working || routing) "Route wird bereits berechnet" else "Standort noch nicht verfügbar")
            return false
        }
        val ticket = ++requestId
        routing = true
        map.dismissFocus()
        clearReview()
        reviewPending = reviewMode
        present(null, "Route wird berechnet …", true, false, routeActive)
        runtime.request(this, if (place == null) "reroute" else "route", place?.args()) { error ->
            if (ticket == requestId && !closed) {
                routing = false
                choice?.cancel()
                if (error is String) {
                    clearReview()
                    present(null, error, false, false, routeActive)
                    toast(error)
                }
            }
        }
        return true
    }

    fun rangeChoice(confirm: Boolean, data: Map<*, *>, reply: (Any?) -> Unit) {
        val ticket = requestId
        fun current() = routing && !closed && !stopping && ticket == requestId
        val cancelled = if (confirm) false else null
        if (!current() || choice != null || runCatching { screenManager.top !== this }.getOrDefault(true)) {
            reply(cancelled)
            return
        }
        val screen = CarRangeChoice(carContext, confirm, data) { answer ->
            choice = null
            reply(if (current()) answer else cancelled)
        }
        choice = screen
        screen.show()
    }

    private fun toast(value: String) {
        if (!closed) CarToast.makeText(carContext, value, CarToast.LENGTH_LONG).show()
    }

    private fun icon(id: Int, onClick: () -> Unit): Action = Action.Builder()
        .setIcon(CarIcon.Builder(IconCompat.createWithResource(carContext, id)).build())
        .setOnClickListener { onClick() }.build()

    private fun cameraAction(): Action {
        val action = map.mapAction
        val id = routeId
        val ticket = requestId
        val resource = when (action) {
            CarMapAction.FULL -> R.drawable.car_route
            CarMapAction.REMAINING -> R.drawable.car_remaining
            CarMapAction.FOLLOW -> R.drawable.car_center
        }
        return icon(resource) {
            if (!closed && ready && !working && id == routeId && ticket == requestId &&
                action == map.mapAction) map.cycle()
        }
    }

    private fun button(label: String, onClick: () -> Unit): Action {
        // A host can retain click delegates after the template has changed.
        val id = routeId
        val ticket = requestId
        val active = routeActive
        val busy = working
        val phone = phoneBusy
        return Action.Builder().setTitle(label).setOnClickListener {
            if (!closed && ticket == requestId && id == routeId && active == routeActive &&
                busy == working && phone == phoneBusy) onClick()
        }.build()
    }

    private fun vehicleAction(): Action {
        val version = map.focusVersion
        if (map.focused) return button("Zur Karte") {
            if (version == map.focusVersion) map.dismissFocus()
        }
        return button("360°") {
            if (ready && !routing && !stopping && version == map.focusVersion &&
                lifecycle.currentState == androidx.lifecycle.Lifecycle.State.RESUMED) {
                map.startOrbit()
            }
        }
    }

    private fun detourAction(offer: CarDetour, accept: Boolean): Action {
        val label = if (accept) "${offer.minutes} Min sparen" else "Route behalten"
        return button(label) {
            val id = routeId ?: return@button
            val current = turn ?: return@button
            // The host may deliver an old delegate after the proposal changed,
            // the junction passed or another screen covered the map.
            if (!ready || stopping || routing || working || simulation != null || map.focused ||
                current.detour?.id != offer.id || answeredDetour == offer.id ||
                runCatching { screenManager.top !== this }.getOrDefault(true)) return@button
            answeredDetour = offer.id
            val ticket = ++requestId
            present(current.copy(detour = null), status, working, ready, routeActive)
            runtime.request(this, if (accept) "acceptDetour" else "declineDetour",
                mapOf("id" to offer.id, "routeId" to id)) { error ->
                if (!closed && ticket == requestId && id == routeId && error is String) toast(error)
            }
        }
    }

    override fun onGetTemplate(): Template {
        val template = NavigationTemplate.Builder()
        val actions = ActionStrip.Builder()
        val current = turn
        if (current != null) {
            current.describe(template, hostApi)
            if (current.offRoute) actions.addAction(button("Neu berechnen") { route(null) })
            actions.addAction(button("Route beenden") { stop() })
            actions.addAction(button(if (voice.enabled) "Stumm" else "Ansagen an") {
                voice.toggle()
                invalidate()
            })
        } else {
            status?.let { template.setNavigationInfo(MessageInfo.Builder(it).build()) }
            if (working && phoneBusy) actions.addAction(button("Schließen") { carContext.finishCarApp() })
            else if (working) actions.addAction(button("Abbrechen") { cancelRequest() })
            else if (routeActive) actions.addAction(button("Route beenden") { stop() })
        }
        if (ready) {
            val offer = current?.detour
            if (offer != null && !map.focused) {
                // Stop and voice controls stay available within the four-action limit.
                actions.addAction(detourAction(offer, true))
                actions.addAction(detourAction(offer, false))
            } else {
                if (current != null && !current.offRoute && routeId != null && simulation == null) {
                    actions.addAction(button("Routen") { showOptions() })
                } else actions.addAction(button("Ziel suchen") { showSearch() })
                if (map.canOrbit && current?.offRoute != true) actions.addAction(vehicleAction())
            }
            template.setMapActionStrip(ActionStrip.Builder().addAction(Action.PAN)
                .addAction(icon(R.drawable.car_plus) { map.zoom(1.0) })
                .addAction(icon(R.drawable.car_minus) { map.zoom(-1.0) })
                .addAction(cameraAction()).build())
        } else if (!working) {
            actions.addAction(button("Erneut prüfen") {
                ProjectionLocation.enable(carContext)
                runtime.request(this, "attach")
            })
        }
        if (current == null && !working && !routeActive) actions.addAction(button("Schließen") { carContext.finishCarApp() })
        return template.setActionStrip(actions.build()).build()
    }
}
