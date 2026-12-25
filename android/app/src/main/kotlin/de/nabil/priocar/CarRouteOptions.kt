package de.nabil.priocar

import android.os.Handler
import android.os.Looper
import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.model.Action
import androidx.car.app.model.ItemList
import androidx.car.app.model.ListTemplate
import androidx.car.app.model.Row
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import java.util.Locale
import kotlin.math.ceil
import kotlin.math.roundToInt

/** The id identifies the exact geometry offered by Dart, never the displayed row index. */
internal data class CarRouteOption(val id: Long?, val title: String, val via: String? = null,
                                   val source: String? = null) {
    companion object {
        fun read(value: Any?, index: Int): CarRouteOption? {
            val row = value as? Map<*, *> ?: return null
            val id = when (val key = row["id"]) {
                is Int -> key.toLong()
                is Long -> key
                else -> return null
            }
            val metres = (row["metres"] as? Number)?.toDouble() ?: return null
            if (!metres.isFinite() || metres <= 0 || metres > 50_000_000) return null
            val distance = when {
                metres < 1000 -> "${metres.roundToInt().coerceAtLeast(1)} m"
                metres < 100_000 -> String.format(Locale.GERMANY, "%.1f km", metres / 1000)
                else -> "${(metres / 1000).roundToInt()} km"
            }
            val duration = (row["seconds"] as? Number)?.toDouble()
                ?.takeIf { it.isFinite() && it > 0 && it <= 31 * 86400 }
                ?.let {
                    val minutes = ceil(it / 60).toInt()
                    if (minutes < 60) "$minutes min"
                    else "${minutes / 60} h ${minutes % 60} min"
                }
            fun label(key: String) = (row[key] as? String)?.trim()?.takeIf { it.isNotBlank() }
                ?.replace(Regex("""\s+"""), " ")?.take(80)
            val title = label("title") ?: "Route ${index + 1}"
            return CarRouteOption(id, listOfNotNull(title, duration, distance).joinToString(" · "),
                label("via"), if (duration != null) label("trafficSource") else null)
        }
    }
}

/** The existing guidance keeps running while the driver inspects alternatives.
 * Only a tap on a specific offer may replace the active route. */
internal class CarRouteOptions(
    context: CarContext,
    private val destination: String?,
    private val compare: ((Any?) -> Unit) -> Unit,
    private val done: (CarRouteOption?) -> Unit
) : Screen(context) {
    private val main = Handler(Looper.getMainLooper())
    private var revision = 0
    private var finished = false
    private var loading = false
    private var error: String? = null
    private var routes = emptyList<CarRouteOption>()
    var onTimeout: (() -> Unit)? = null
    private val timeout = Runnable {
        if (loading && !finished) {
            onTimeout?.invoke()
            received("Zeitüberschreitung. Erneut versuchen.")
        }
    }

    init {
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) = complete(null, dismiss = false)
        })
    }

    private fun current() = !finished && lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) &&
        runCatching { screenManager.top === this }.getOrDefault(false)

    fun cancel() = complete(null)

    private fun complete(value: CarRouteOption?, dismiss: Boolean = true) {
        if (finished) return
        finished = true
        main.removeCallbacks(timeout)
        if (dismiss) runCatching { finish() }
        done(value)
    }

    private fun load() {
        val ticket = ++revision
        loading = true
        invalidate()
        main.postDelayed(timeout, 35_000)
        compare { if (!finished && ticket == revision && loading) received(it) }
    }

    private fun received(result: Any?) {
        if (finished || !loading) return
        main.removeCallbacks(timeout)
        revision++
        loading = false
        routes = (result as? List<*>).orEmpty().mapIndexedNotNull { i, item ->
            CarRouteOption.read(item, i)
        }.distinctBy { it.id }.take(3)
        error = if (routes.isNotEmpty()) null else
            (result as? String)?.takeIf { it.isNotBlank() }?.take(120) ?: "Keine Routen verfügbar"
        invalidate()
    }

    @Suppress("DEPRECATION")
    override fun onGetTemplate(): ListTemplate {
        val template = ListTemplate.Builder().setHeaderAction(Action.BACK)
            .setTitle(destination?.take(80) ?: "Routen")
        if (loading) return template.setLoading(true).build()
        val list = ItemList.Builder()
        val ticket = revision
        fun row(title: String, detail: String? = null, select: () -> Unit) {
            val item = Row.Builder().setTitle(title)
            if (detail != null) item.addText(detail)
            list.addItem(item.setOnClickListener {
                if (ticket == revision && current() && !loading) select()
            }.build())
        }
        if (routes.isEmpty()) {
            if (destination != null) row("Route starten") { complete(CarRouteOption(null, "Route starten")) }
            row("Routen vergleichen", error) { load() }
        } else {
            for (route in routes) {
                val detail = listOfNotNull(route.source, route.via?.let { "Über $it" },
                    "Route starten").joinToString(" · ")
                row(route.title, detail) { complete(route) }
            }
        }
        if (destination == null) row("Ziel suchen") { complete(CarRouteOption(null, "Ziel suchen")) }
        return template.setSingleList(list.build()).build()
    }
}
