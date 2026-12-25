package de.nabil.priocar

import android.content.Intent
import androidx.car.app.*
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.Template
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

/** Never drop the vehicle along with the camera and traffic light pins. Keep
 * the cluster at road scale even when a phone close-up is in progress. */
internal fun RoadFrame.forCluster(active: Boolean) = copy(
    pins = pins.filter { it.id == "car" || it.savedPlace || (active && it.routePlace) },
    route = if (active) route else emptyList(),
    routeTraffic = if (active) routeTraffic else null,
    routeSource = if (active) routeSource else null,
    alternatives = emptyList(),
    avatar = "arrow",
    focus = false,
    slowOrbit = false,
    approachingStop = false
)

/** A host can keep the instrument cluster alive after the center display is gone.
 * No warning card, camera markers, actions or turn text are painted on this map. */
internal class ClusterSession : Session() {
    private val frames = RoadFrames()
    private var map: ProjectionMap? = null

    override fun onCreateScreen(intent: Intent): Screen {
        val ctx = carContext
        val runtime = DriveRuntime.get(ctx)
        val app = ctx.getCarService(AppManager::class.java)
        val surface = ProjectionMap(ctx)
        map = surface
        runtime.attach(this)
        app.setSurfaceCallback(surface)
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) {
                if (map === surface) {
                    close()
                    runtime.detach(this@ClusterSession)
                }
            }
        })
        return object : Screen(ctx) {
            override fun onGetTemplate(): Template = NavigationTemplate.Builder()
                .setActionStrip(ActionStrip.Builder().addAction(Action.Builder()
                    .setTitle("Schließen").setOnClickListener { ctx.finishCarApp() }.build()).build())
                .build()
        }
    }

    fun close() {
        val surface = map ?: return
        map = null
        runCatching { carContext.getCarService(AppManager::class.java).setSurfaceCallback(null) }
        surface.close()
    }

    fun sample(data: Map<*, *>) {
        val change = data["road"] as? Map<*, *>
        val active = data["activeRoute"] == true
        val road = if (change != null && data["located"] == true && data["demo"] != true) {
            frames.decode(change, retainCamera = true).forCluster(active)
        } else null
        map?.update(road, null, carContext.isDarkMode)
    }
}
