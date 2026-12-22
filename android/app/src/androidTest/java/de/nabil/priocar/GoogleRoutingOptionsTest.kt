package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import com.google.android.libraries.navigation.RoutingOptions
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

/** Real SDK options, no key, navigator, location or route request. */
@RunWith(AndroidJUnit4::class)
class GoogleRoutingOptionsTest {
    @Test fun passesEveryCombinationIncludingFerriesAllowed() {
        for ((mode, strategy) in listOf(
            "fastest" to RoutingOptions.RoutingStrategy.DEFAULT_BEST,
            "shortest" to RoutingOptions.RoutingStrategy.SHORTER
        )) {
            for (mask in 0..7) {
                val options = requireNotNull(googleRoutingOptions(mapOf(
                    "routeMode" to mode,
                    "avoidTolls" to (mask and 1 != 0),
                    "avoidHighways" to (mask and 2 != 0),
                    "avoidFerries" to (mask and 4 != 0)
                )))
                assertEquals(RoutingOptions.TravelMode.DRIVING, options.getTravelMode())
                assertEquals(strategy, options.getRoutingStrategy())
                assertEquals(mask and 1 != 0, options.getAvoidTolls())
                assertEquals(mask and 2 != 0, options.getAvoidHighways())
                assertEquals(mask and 4 != 0, options.getAvoidFerries())
            }
        }
    }

    @Test fun previousSelectionsDoNotOverrideDefaultsOnANewRequest() {
        val first = requireNotNull(googleRoutingOptions(mapOf(
            "routeMode" to "shortest", "avoidTolls" to true, "avoidFerries" to false
        )))
        val defaults = RoutingOptions()
        val second = requireNotNull(googleRoutingOptions(mapOf("title" to "Hamburg")))
        assertNotSame(first, second)
        assertEquals(defaults.getRoutingStrategy(), second.getRoutingStrategy())
        assertEquals(defaults.getAvoidTolls(), second.getAvoidTolls())
        assertEquals(defaults.getAvoidHighways(), second.getAvoidHighways())
        assertEquals(defaults.getAvoidFerries(), second.getAvoidFerries())
    }

    @Test fun unsupportedPreferencesCannotSilentlySelectAnotherRoute() {
        assertNull(googleRoutingOptions(mapOf("routeMode" to "unrecognised")))
        for (key in listOf("avoidFerries", "avoidHighways", "avoidTolls")) {
            assertNull(googleRoutingOptions(mapOf(key to "true")))
        }
    }
}
