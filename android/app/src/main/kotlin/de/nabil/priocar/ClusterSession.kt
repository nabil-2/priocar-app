package de.nabil.priocar

import android.content.Intent
import androidx.car.app.*
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.Template
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner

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
        app.setSurfaceCallback(surface)
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) {
                map = null
                runCatching { app.setSurfaceCallback(null) }
                surface.close()
                runtime.detach(this@ClusterSession)
            }
        })
        runtime.attach(this)
        return object : Screen(ctx) {
            override fun onGetTemplate(): Template = NavigationTemplate.Builder()
                .setActionStrip(ActionStrip.Builder().addAction(Action.Builder()
                    .setTitle("Schließen").setOnClickListener { ctx.finishCarApp() }.build()).build())
                .build()
        }
    }

    fun sample(data: Map<*, *>) {
        val change = data["road"] as? Map<*, *>
        val active = data["activeRoute"] == true
        val road = if (change != null && data["located"] == true && data["google"] != true &&
            data["demo"] != true) {
            val frame = frames.decode(change, retainCamera = true)
            frame.copy(pins = frame.pins.filter { it.savedPlace || (active && it.routePlace) })
        } else null
        map?.update(road, null, carContext.isDarkMode)
    }
}
