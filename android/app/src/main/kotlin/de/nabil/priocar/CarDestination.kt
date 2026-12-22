package de.nabil.priocar

import android.content.Intent
import android.net.Uri
import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.model.*

internal data class CarDestination(val name: String, val lat: Double? = null, val lon: Double? = null) {
    fun args() = mapOf("name" to name, "lat" to lat, "lon" to lon)

    companion object {
        private val coordinates = Regex("""^([-+]?\d+(?:\.\d+)?)\s*,\s*([-+]?\d+(?:\.\d+)?)(?:\s*\(([^()]*)\))?$""")

        fun from(intent: Intent): CarDestination? {
            if (intent.action != CarContext.ACTION_NAVIGATE && intent.action != "android.intent.action.NAVIGATE")
                return null
            val uri = intent.data ?: return null
            if (uri.scheme != "geo" || uri.toString().length > 4096) return null
            // Android's geo URIs are opaque. A query takes precedence over the map centre.
            val raw = uri.encodedSchemeSpecificPart ?: return null
            val query = Uri.parse("https://local.invalid/?" + raw.substringAfter('?', "")).getQueryParameter("q")
                ?.trim()?.takeIf { it.isNotBlank() }
            val value = query ?: Uri.decode(raw.substringBefore('?'))
            val result = parse(value)
            if (query == null && (result?.lat == null || result.lat == 0.0 && result.lon == 0.0)) return null
            return result
        }

        fun parse(text: String): CarDestination? {
            val value = text.trim().replace(Regex("""\s+"""), " ").take(192)
            if (value.isEmpty()) return null
            val m = coordinates.matchEntire(value) ?: return CarDestination(value)
            val lat = m.groupValues[1].toDoubleOrNull() ?: return null
            val lon = m.groupValues[2].toDoubleOrNull() ?: return null
            if (lat !in -90.0..90.0 || lon !in -180.0..180.0) return null
            return CarDestination(m.groupValues[3].ifBlank { "$lat, $lon" }, lat, lon)
        }
    }
}

/** Submit once, never send a partial query as the user types. */
internal class CarSearch(ctx: CarContext, private val drive: CarDrive, private val initial: CarDestination?) :
    Screen(ctx), SearchTemplate.SearchCallback {
    private var query = initial?.name.orEmpty()
    private var matches = listOf<CarDestination>()
    private var generation = 0
    private var submitted = false
    private var loading = false

    fun begin() {
        initial?.let { submit(it) }
    }

    override fun onSearchTextChanged(searchText: String) {
        if (searchText == query) return
        generation++
        query = searchText
        submitted = false
        matches = emptyList()
        loading = false
        invalidate()
    }

    override fun onSearchSubmitted(searchText: String) {
        if (lifecycle.currentState == androidx.lifecycle.Lifecycle.State.DESTROYED) return
        // Confirming a labelled coordinate must not send its label to Photon.
        val supplied = initial?.takeIf { it.lat != null && it.name == searchText }
        (supplied ?: CarDestination.parse(searchText))?.let { submit(it) }
    }

    private fun submit(destination: CarDestination) {
        query = destination.name
        matches = emptyList()
        submitted = true
        val ticket = ++generation
        if (destination.lat != null) {
            matches = listOf(destination)
            loading = false
            invalidate()
            return
        }
        loading = true
        invalidate()
        drive.search(query) { result ->
            if (ticket != generation || lifecycle.currentState == androidx.lifecycle.Lifecycle.State.DESTROYED)
                return@search
            loading = false
            matches = (result as? List<*>)?.mapNotNull { item ->
                val row = item as? Map<*, *> ?: return@mapNotNull null
                val name = (row["name"] as? String)?.trim()?.takeIf { it.isNotEmpty() }
                    ?: return@mapNotNull null
                val lat = (row["lat"] as? Number)?.toDouble() ?: return@mapNotNull null
                val lon = (row["lon"] as? Number)?.toDouble() ?: return@mapNotNull null
                if (lat !in -90.0..90.0 || lon !in -180.0..180.0) return@mapNotNull null
                CarDestination(name, lat, lon)
            }?.take(5).orEmpty()
            invalidate()
        }
    }

    override fun onGetTemplate(): Template {
        val template = SearchTemplate.Builder(this).setHeaderAction(Action.BACK)
            .setSearchHint("Ziel suchen · Photon").setShowKeyboardByDefault(initial == null)
        if (initial != null) template.setInitialSearchText(query)
        if (loading) return template.setLoading(true).build()
        val rows = ItemList.Builder().setNoItemsMessage(if (submitted) "Kein Treffer · Suche erneut versuchen"
            else "Ort oder Adresse eingeben")
        val ticket = generation
        for (place in matches) {
            rows.addItem(Row.Builder().setTitle(place.name.take(140)).addText("Route starten · OSRM")
                .setOnClickListener {
                    if (ticket == generation && lifecycle.currentState.isAtLeast(
                            androidx.lifecycle.Lifecycle.State.STARTED) && screenManager.top === this &&
                        drive.route(place)) {
                        generation++
                        screenManager.popToRoot()
                    }
                }.build())
        }
        return template.setItemList(rows.build()).build()
    }
}
