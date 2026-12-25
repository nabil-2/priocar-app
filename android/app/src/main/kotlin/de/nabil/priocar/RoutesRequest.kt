package de.nabil.priocar

import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.Response
import okio.BufferedSink
import org.json.JSONObject
import java.io.IOException
import java.time.Instant
import java.util.concurrent.TimeUnit

private const val DIRECTIONS = "https://routes.googleapis.com/directions/v2:computeRoutes"

internal enum class RoutesEndpoint(val url: String, val maxBytes: Long) {
    COMPARE(DIRECTIONS, 8192),
    ROUTE(DIRECTIONS, 2 * 1024 * 1024),
    MATRIX("https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix", 65536)
}

/** The channel accepts only coordinates and a small set of typed route options.
 * No URLs, field masks, headers, place names, instructions or API keys from Dart. */
internal object RoutesRequest {
    val client = OkHttpClient.Builder()
        .retryOnConnectionFailure(false)
        .followRedirects(false)
        .followSslRedirects(false)
        .connectTimeout(4, TimeUnit.SECONDS)
        .readTimeout(7, TimeUnit.SECONDS)
        .callTimeout(12, TimeUnit.SECONDS)
        .build()

    private val extras = setOf("TRAFFIC_ON_POLYLINE", "TUNNEL_INFO_ON_POLYLINE", "TOLLS", "FUEL_CONSUMPTION")
    private val references = setOf("FUEL_EFFICIENT", "SHORTER_DISTANCE")
    private val engines = setOf("GASOLINE", "ELECTRIC", "DIESEL", "HYBRID")
    private val models = setOf("BEST_GUESS", "OPTIMISTIC", "PESSIMISTIC")
    private val avoids = setOf("avoidTolls", "avoidHighways", "avoidFerries")
    private val passes = setOf(
        "AR_TELEPASE", "AU_ETOLL_TAG", "AU_EWAY_TAG", "AU_LINKT", "BR_CONECTCAR", "BR_SEM_PARAR",
        "BR_VELOE", "IN_FASTAG", "ID_E_TOLL", "JP_ETC", "JP_ETC2", "CA_US_NEXUS_CARD", "MX_IAVE",
        "MX_PASE", "MX_TELEVIA", "US_CA_FASTRAK", "US_FL_SUNPASS", "US_FL_SUNPASS_PRO", "US_IL_IPASS",
        "US_NJ_EZPASSNJ", "US_NY_EZPASSNY", "US_TX_TXTAG", "US_WA_GOOD_TO_GO"
    )
    private val routeKeys = setOf(
        "travelMode", "routingPreference", "languageCode", "polylineQuality",
        "origin", "destination", "intermediates", "computeAlternativeRoutes",
        "optimizeWaypointOrder", "departureTime", "trafficModel", "routeModifiers",
        "extraComputations", "requestedReferenceRoutes"
    )

    private fun point(value: Any?): Boolean {
        val coords = value as? Map<*, *> ?: return false
        val lat = (coords["latitude"] as? Number)?.toDouble() ?: return false
        val lon = (coords["longitude"] as? Number)?.toDouble() ?: return false
        return coords.size == 2 && lat in -90.0..90.0 && lon in -180.0..180.0
    }

    private fun waypoint(value: Any?): Boolean {
        val wp = value as? Map<*, *> ?: return false
        val loc = wp["location"] as? Map<*, *> ?: return false
        if (!point(loc["latLng"])) return false
        if (loc.any { (key, v) -> key != "latLng" && !(key == "heading" && v is Int && v in 0..360) }) {
            return false
        }
        return wp.all { (key, v) ->
            key == "location" || (key in setOf("vehicleStopover", "sideOfRoad", "via") && v == true)
        }
    }

    private fun modifiers(value: Any?, matrix: Boolean): Boolean {
        if (value == null) return true
        val data = value as? Map<*, *> ?: return false
        return data.all { (key, v) ->
            when {
                key in avoids -> v == true
                matrix -> false
                key == "avoidTunnels" -> v == true
                key == "tollPasses" -> options(v, passes)
                key == "vehicleInfo" -> v is Map<*, *> && v.size == 1 && v["emissionType"] in engines
                else -> false
            }
        }
    }

    private fun options(value: Any?, allowed: Set<String>) = value == null ||
        (value is List<*> && value.size <= allowed.size && value.all { it in allowed })

    private fun validRoute(args: Map<*, *>): Boolean {
        if (args.keys.any { it !in routeKeys } || args["languageCode"] != "de" ||
            args["polylineQuality"] != "HIGH_QUALITY" ||
            args["routingPreference"] !in setOf("TRAFFIC_AWARE", "TRAFFIC_AWARE_OPTIMAL") ||
            !waypoint(args["origin"]) || !waypoint(args["destination"])) return false
        val via = args["intermediates"]
        if (via != null && (via !is List<*> || via.size > 25 || !via.all(::waypoint))) return false
        val departure = args["departureTime"]
        if (departure != null && (departure !is String || departure.length > 32 ||
                runCatching { Instant.parse(departure) }.isFailure)) return false
        return (args["trafficModel"] == null || args["trafficModel"] in models) &&
            (args["optimizeWaypointOrder"] == null || args["optimizeWaypointOrder"] == true) &&
            (args["computeAlternativeRoutes"] == null || args["computeAlternativeRoutes"] == true) &&
            modifiers(args["routeModifiers"], false) &&
            options(args["extraComputations"], extras) &&
            options(args["requestedReferenceRoutes"], references)
    }

    private fun validMatrix(args: Map<*, *>): Boolean {
        if (args.size != 4 || args["routingPreference"] != "TRAFFIC_AWARE") return false
        val origins = args["origins"] as? List<*> ?: return false
        val origin = origins.singleOrNull() as? Map<*, *> ?: return false
        if (origin.keys.any { it != "waypoint" && it != "routeModifiers" } ||
            !waypoint(origin["waypoint"]) || !modifiers(origin["routeModifiers"], true)) return false
        val targets = args["destinations"] as? List<*> ?: return false
        return targets.size in 1..25 && targets.all {
            it is Map<*, *> && it.size == 1 && waypoint(it["waypoint"])
        }
    }

    fun payload(endpoint: RoutesEndpoint, args: Map<*, *>?): String? {
        if (endpoint == RoutesEndpoint.COMPARE) return body(args)
        if (args == null || args["travelMode"] != "DRIVE") return null
        if (endpoint == RoutesEndpoint.MATRIX) {
            if (!validMatrix(args)) return null
        } else if (!validRoute(args)) return null
        return JSONObject(args).toString().takeIf { it.length <= 16384 }
    }

    private fun fields(endpoint: RoutesEndpoint, args: Map<*, *>): String = when (endpoint) {
        RoutesEndpoint.COMPARE -> "routes.duration,routes.distanceMeters,fallbackInfo.routingMode"
        RoutesEndpoint.MATRIX -> "originIndex,destinationIndex,status,condition,duration,fallbackInfo.routingMode"
        RoutesEndpoint.ROUTE -> {
            val extra = args["extraComputations"] as? List<*> ?: emptyList<Any>()
            val modifiers = args["routeModifiers"] as? Map<*, *>
            buildList {
                add("routes.duration")
                add("routes.staticDuration")
                add("routes.legs.duration")
                add("routes.distanceMeters")
                add("routes.polyline.encodedPolyline")
                add("routes.warnings")
                add("fallbackInfo.routingMode")
                if (args["optimizeWaypointOrder"] == true) add("routes.optimizedIntermediateWaypointIndex")
                if (args["requestedReferenceRoutes"] != null) add("routes.routeLabels")
                if ("TRAFFIC_ON_POLYLINE" in extra) add("routes.travelAdvisory.speedReadingIntervals")
                if ("TUNNEL_INFO_ON_POLYLINE" in extra || modifiers?.get("avoidTunnels") == true) {
                    add("routes.polylineDetails.tunnelInfo")
                }
                if ("TOLLS" in extra) add("routes.travelAdvisory.tollInfo")
                if ("FUEL_CONSUMPTION" in extra) add("routes.travelAdvisory.fuelConsumptionMicroliters")
            }.joinToString(",")
        }
    }

    fun request(endpoint: RoutesEndpoint, args: Map<*, *>, json: String,
                key: String, pkg: String, cert: String, current: () -> Boolean): Request {
        val bytes = json.toByteArray()
        val body = object : RequestBody() {
            override fun contentType() = "application/json".toMediaType()
            override fun contentLength() = bytes.size.toLong()
            // Also forbid status-driven replays such as 503 with Retry-After 0.
            override fun isOneShot() = true
            override fun writeTo(sink: BufferedSink) {
                // In particular, a comparison can become stale during TLS setup.
                if (!current()) throw IOException()
                sink.write(bytes)
            }
        }
        return Request.Builder().url(endpoint.url)
            .header("X-Goog-Api-Key", key)
            .header("X-Android-Package", pkg)
            .header("X-Android-Cert", cert)
            .header("X-Goog-FieldMask", fields(endpoint, args))
            .post(body).build()
    }

    fun read(endpoint: RoutesEndpoint, response: Response, key: String): Any {
        when (response.code) {
            200 -> Unit
            400 -> return "invalid"
            401, 403 -> return "denied"
            429 -> return "quota"
            else -> return "unavailable"
        }
        val body = response.body ?: return "unavailable"
        val source = body.source()
        // Check the decoded stream too, including chunked and compressed responses.
        if (body.contentLength() > endpoint.maxBytes || source.request(endpoint.maxBytes + 1)) {
            return "unavailable"
        }
        val text = source.readUtf8()
        if (text.isBlank() || text.contains(key)) return "unavailable"
        return if (endpoint == RoutesEndpoint.COMPARE) parse(text) ?: "unavailable"
        else mapOf("json" to text)
    }

    // Only the original one-time comparison is allowed to use a v1 credential.
    private val duration = Regex("""[0-9]{1,5}(?:\.[0-9]{1,9})?s""")

    fun body(args: Map<*, *>?): String? {
        fun waypoint(lat: String, lng: String): JSONObject? {
            val y = (args?.get(lat) as? Number)?.toDouble() ?: return null
            val x = (args?.get(lng) as? Number)?.toDouble() ?: return null
            if (y !in -90.0..90.0 || x !in -180.0..180.0) return null
            val point = JSONObject().put("latitude", y).put("longitude", x)
            return JSONObject().put("location", JSONObject().put("latLng", point))
        }
        return JSONObject().put("origin", waypoint("lat", "lon") ?: return null)
            .put("destination", waypoint("endLat", "endLon") ?: return null)
            .put("travelMode", "DRIVE").put("routingPreference", "TRAFFIC_AWARE").toString()
    }

    fun parse(text: String): Map<String, Number>? {
        val response = JSONObject(text)
        if (response.has("fallbackInfo") &&
            response.optJSONObject("fallbackInfo")?.optString("routingMode") != "FALLBACK_TRAFFIC_AWARE") return null
        val routes = response.optJSONArray("routes") ?: return null
        if (routes.length() != 1) return null
        val row = routes.optJSONObject(0) ?: return null
        val raw = row.opt("duration") as? String ?: return null
        if (!duration.matches(raw)) return null
        val seconds = raw.dropLast(1).toDoubleOrNull() ?: return null
        val meters = (row.opt("distanceMeters") as? Number)?.toDouble() ?: return null
        if (seconds !in 1.0..86400.0 || meters !in 1.0..5000000.0) return null
        return mapOf("seconds" to seconds, "meters" to meters)
    }

}
