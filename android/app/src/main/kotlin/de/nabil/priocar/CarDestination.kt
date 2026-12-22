package de.nabil.priocar

import android.content.Intent
import android.net.Uri
import androidx.car.app.CarContext
import androidx.car.app.Screen
import androidx.car.app.model.*
import androidx.lifecycle.Lifecycle

internal data class CarDestination @JvmOverloads constructor(
    val name: String, val lat: Double? = null, val lon: Double? = null, val saved: Boolean = false, val journey: String? = null
) {
    fun args() = buildMap<String, Any?> {
        put("name", name)
        put("lat", lat)
        put("lon", lon)
        if (saved) put("saved", true)
        if (journey != null) put("journey", journey)
    }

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

internal interface CarSearchHost {
    fun findPlaces(query: String, online: Boolean, result: (Any?) -> Unit)
    fun route(place: CarDestination?): Boolean
}

/** Use the local library while editing. Submitted addresses use the selected geocoder. */
internal class CarSearch(ctx: CarContext, private val drive: CarSearchHost, private val initial: CarDestination?) :
    Screen(ctx), SearchTemplate.SearchCallback {
    private data class Match(
        val goal: CarDestination,
        val title: String = goal.name,
        val source: String? = null
    )

    private var query = initial?.name.orEmpty()
    private var matches = listOf<Match>()
    private var generation = 0
    private var submitted = false
    private var loading = false
    private val current get() = lifecycle.currentState != Lifecycle.State.DESTROYED &&
        screenManager.top === this

    fun begin() {
        if (initial == null) lookup("", online = false) else submit(initial)
    }

    override fun onSearchTextChanged(searchText: String) {
        if (!current || searchText == query) return
        lookup(searchText, online = false)
    }

    override fun onSearchSubmitted(searchText: String) {
        if (!current) return
        if (searchText.isBlank()) return lookup("", online = false)
        // Confirming a labelled coordinate must not send its label to Photon.
        val supplied = initial?.takeIf { it.lat != null && it.name == searchText.trim() }
        val destination = supplied ?: CarDestination.parse(searchText)
        if (destination != null) submit(destination)
        else {
            // Reject out-of-range coordinates and any outstanding replies.
            generation++
            query = searchText
            submitted = true
            loading = false
            matches = emptyList()
            invalidate()
        }
    }

    private fun submit(destination: CarDestination) {
        if (destination.lat == null) return lookup(destination.name, online = true)
        generation++
        query = destination.name
        submitted = true
        loading = false
        matches = listOf(Match(destination))
        invalidate()
    }

    private fun lookup(text: String, online: Boolean) {
        query = text
        submitted = online
        matches = emptyList()
        loading = online
        val ticket = ++generation
        invalidate()
        drive.findPlaces(text.take(192), online) { result ->
            if (ticket != generation || !current) return@findPlaces
            loading = false
            matches = (result as? List<*>)?.mapNotNull { item ->
                val row = item as? Map<*, *> ?: return@mapNotNull null
                val name = (row["name"] as? String)?.trim()?.takeIf { it.isNotEmpty() }
                    ?: return@mapNotNull null
                val lat = (row["lat"] as? Number)?.toDouble() ?: return@mapNotNull null
                val lon = (row["lon"] as? Number)?.toDouble() ?: return@mapNotNull null
                if (lat !in -90.0..90.0 || lon !in -180.0..180.0) return@mapNotNull null
                val title = (row["title"] as? String)?.trim()?.ifBlank { null } ?: name
                val source = (row["source"] as? String)?.trim()?.ifBlank { null }
                Match(CarDestination(name, lat, lon, row["saved"] == true, row["journey"] as? String), title, source)
            }?.take(5).orEmpty()
            invalidate()
        }
    }

    override fun onGetTemplate(): Template {
        val template = SearchTemplate.Builder(this).setHeaderAction(Action.BACK)
            .setSearchHint("Ziel suchen").setShowKeyboardByDefault(false)
        if (initial != null) template.setInitialSearchText(query)
        if (loading) return template.setLoading(true).build()
        val rows = ItemList.Builder().setNoItemsMessage(when {
            submitted -> "Kein Treffer · Suche erneut versuchen"
            query.isNotBlank() -> "Für die Suche bestätigen"
            else -> "Ort oder Adresse eingeben"
        })
        val ticket = generation
        for (match in matches) {
            val row = Row.Builder().setTitle(match.title.take(140))
            if (match.title != match.goal.name) row.addText(match.goal.name.take(140))
            row.addText(listOfNotNull(match.source, "Route starten").joinToString(" · "))
            rows.addItem(row.setOnClickListener {
                if (ticket == generation && current && lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED) &&
                    drive.route(match.goal)) {
                    generation++
                    screenManager.popToRoot()
                }
            }.build())
        }
        return template.setItemList(rows.build()).build()
    }
}
