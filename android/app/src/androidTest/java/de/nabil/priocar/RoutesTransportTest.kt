package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import java.io.IOException
import java.util.UUID

/** In-memory requests and responses only. Never opens a connection. */
@RunWith(AndroidJUnit4::class)
class RoutesTransportTest {
    private val sample = "AIza" + UUID.randomUUID().toString().take(35)
    private val wp = mapOf("location" to mapOf("latLng" to mapOf("latitude" to 53.5, "longitude" to 10.1)))
    private val route = mapOf(
        "origin" to wp,
        "destination" to wp,
        "travelMode" to "DRIVE",
        "languageCode" to "de",
        "polylineQuality" to "HIGH_QUALITY",
        "routingPreference" to "TRAFFIC_AWARE_OPTIMAL"
    )
    private val target = mapOf("waypoint" to wp)
    private val matrix = mapOf(
        "origins" to listOf(target + ("routeModifiers" to mapOf("avoidFerries" to true))),
        "destinations" to listOf(target, target),
        "travelMode" to "DRIVE",
        "routingPreference" to "TRAFFIC_AWARE"
    )

    private fun request(endpoint: RoutesEndpoint, data: Map<*, *>, authorized: Boolean = true) =
        RoutesRequest.request(
            endpoint, data, checkNotNull(RoutesRequest.payload(endpoint, data)),
            sample, "sample.package", "ABCDEF"
        ) { authorized }

    @Test fun activeConsentNamesAutomaticLookupsAndCost() {
        val app = InstrumentationRegistry.getInstrumentation().targetContext
        val confirmation = app.getString(R.string.routes_confirm)
        assertTrue("automatische" in confirmation)
        assertTrue("kostenpflichtige" in confirmation)
        val instructions = app.getString(R.string.routes_instructions, app.packageName, "AA:BB:CC")
        assertTrue("Android Auto" in instructions)
        assertTrue("pro Ziel" in instructions)
    }

    @Test fun fixedPostUsesAndroidHeadersAndRequiredFieldsOnly() {
        val data = route + mapOf(
            "routeModifiers" to mapOf("avoidTunnels" to true, "vehicleInfo" to mapOf("emissionType" to "DIESEL"),
                "tollPasses" to listOf("JP_ETC", "US_CA_FASTRAK")),
            "requestedReferenceRoutes" to listOf("FUEL_EFFICIENT"),
            "extraComputations" to listOf("TRAFFIC_ON_POLYLINE", "TUNNEL_INFO_ON_POLYLINE", "FUEL_CONSUMPTION", "TOLLS")
        )
        val post = request(RoutesEndpoint.ROUTE, data)
        assertEquals("POST", post.method)
        assertEquals("https://routes.googleapis.com/directions/v2:computeRoutes", post.url.toString())
        assertEquals("sample.package", post.header("X-Android-Package"))
        assertEquals("ABCDEF", post.header("X-Android-Cert"))
        assertEquals(sample, post.header("X-Goog-Api-Key"))
        val fields = checkNotNull(post.header("X-Goog-FieldMask"))
        for (field in listOf("routes.duration", "routes.staticDuration", "routes.legs.duration",
            "routes.distanceMeters", "routes.polyline.encodedPolyline", "routes.warnings",
            "routes.routeLabels", "routes.travelAdvisory.speedReadingIntervals",
            "routes.polylineDetails.tunnelInfo", "routes.travelAdvisory.tollInfo",
            "routes.travelAdvisory.fuelConsumptionMicroliters")) assertTrue(field in fields)
        assertFalse("*" in fields || "steps" in fields || "description" in fields)
        val simple = request(RoutesEndpoint.ROUTE, route)
        assertFalse("travelAdvisory" in checkNotNull(simple.header("X-Goog-FieldMask")))
        val buffer = Buffer()
        checkNotNull(post.body).writeTo(buffer)
        val json = buffer.readUtf8()
        assertFalse(sample in json)
        assertEquals(53.5, JSONObject(json).getJSONObject("origin").getJSONObject("location")
            .getJSONObject("latLng").getDouble("latitude"), 0.00001)
    }

    @Test fun noRetryRedirectOrWriteAfterCancellation() {
        val client = RoutesRequest.client
        assertFalse(client.retryOnConnectionFailure)
        assertFalse(client.followRedirects)
        assertFalse(client.followSslRedirects)
        assertTrue(client.callTimeoutMillis in 1..12000)
        val body = checkNotNull(request(RoutesEndpoint.ROUTE, route, false).body)
        assertTrue(body.isOneShot())
        val buffer = Buffer()
        assertTrue(runCatching { body.writeTo(buffer) }.exceptionOrNull() is IOException)
        assertEquals(0L, buffer.size)
    }

    @Test fun matrixHasBoundedDestinationsAndRequiresStatus() {
        val post = request(RoutesEndpoint.MATRIX, matrix)
        assertEquals("https://routes.googleapis.com/distanceMatrix/v2:computeRouteMatrix", post.url.toString())
        assertEquals("originIndex,destinationIndex,status,condition,duration,fallbackInfo.routingMode",
            post.header("X-Goog-FieldMask"))
        assertNull(RoutesRequest.payload(RoutesEndpoint.MATRIX, matrix + ("origins" to listOf(target, target))))
        assertNull(RoutesRequest.payload(RoutesEndpoint.MATRIX, matrix + ("destinations" to List(26) { target })))
    }

    @Test fun rejectUnrecognizedOptionsCoordinatesAndPersonalData() {
        for (invalid in listOf(
            "url" to "https://example.org",
            "headers" to mapOf("X-Goog-FieldMask" to "*"),
            "extraComputations" to listOf("UNKNOWN"),
            "origin" to (wp + ("address" to "private alias")),
            "destination" to mapOf("location" to mapOf("latLng" to mapOf("latitude" to 91, "longitude" to 11))),
            "intermediates" to List(26) { wp },
            "routeModifiers" to mapOf("tollPasses" to listOf("private account")),
            "routeModifiers" to mapOf("vehicleInfo" to mapOf("emissionType" to "other"))
        )) assertNull(RoutesRequest.payload(RoutesEndpoint.ROUTE, route + invalid))
    }

    @Test fun boundResponsesSuppressRejectedAndReflectedCredentialBodies() {
        val request = request(RoutesEndpoint.MATRIX, matrix)
        fun response(code: Int, text: String): Any = Response.Builder().request(request)
            .code(code).protocol(Protocol.HTTP_1_1).message("fixture").body(text.toResponseBody())
            .build().use { RoutesRequest.read(RoutesEndpoint.MATRIX, it, sample) }
        assertEquals(mapOf("json" to "[]"), response(200, "[]"))
        assertEquals("unavailable", response(200, "x".repeat(65537)))
        assertEquals("unavailable", response(200, "[\"$sample\"]"))
        assertEquals("denied", response(403, sample))
        assertEquals("invalid", response(400, sample))
        assertEquals("quota", response(429, sample))
        assertEquals("unavailable", response(503, sample))
    }
}
