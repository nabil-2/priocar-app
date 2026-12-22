package de.nabil.priocar

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class OfflineStoreTest {
    @Test fun segmentNamesUseFlooredDegreesOnBothSidesOfZero() {
        assertEquals(setOf("W75_N40"), MapBounds(40.68, -74.11, 40.80, -73.95).segments())
        assertEquals(setOf("E150_S35"), MapBounds(-33.9, 151.1, -33.8, 151.2).segments())
        assertEquals(setOf("W5_S5", "E0_S5", "W5_N0", "E0_N0"), MapBounds(-.1, -.1, .1, .1).segments())
        assertEquals(setOf("E5_N50", "E10_N50"), MapBounds(53.35, 9.73, 53.75, 10.36).segments())
    }

    @Test fun bothEndpointsCoveredDoesNotGuaranteeRouteCoverage() {
        val west = MapBounds(53.4, 9.8, 53.6, 10.0)
        val east = MapBounds(53.4, 10.0, 53.6, 10.2)
        val start = RoadPoint(53.5, 9.9)
        val end = RoadPoint(53.55, 10.1)
        assertTrue(listOf(east, west).covers(start, end))
        assertTrue(listOf(west, east).covers(end, start))
        assertTrue(listOf(west, east.copy(west = 9.99)).covers(start, end))
        assertFalse(listOf(west, east.copy(west = 10.001)).covers(start, end))
        assertFalse(listOf(west).covers(start, end))
        assertFalse(listOf(west).covers(end, end))
    }

    @Test fun rejectInvalidBoundsBeforeFetchingMetadata() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val store = OfflineStore.get(context)
        val valid = MapBounds(53.54, 9.98, 53.56, 10.02).values()
        for (pair in listOf("south" to Double.NaN, "west" to Double.POSITIVE_INFINITY,
                "north" to 54.99, "west" to -181.0, "east" to 9.97)) {
            assertEquals(false, store.estimate(valid + pair)["valid"])
        }
        val plan = store.estimate(valid)
        assertEquals("OpenFreeMap", plan["source"])
        assertEquals(MapBounds.from(valid).tileCount(), plan["tileCount"])
        assertTrue((plan["tiles"] as Long) in 1..50_000_000L)
    }

    @Test fun largeAreaHasIndependentBoundsOnDistanceAndTileCount() {
        assertTrue(MapBounds(53.32, 9.7, 53.81, 10.28).tileCount() > 400)
        assertTrue(MapBounds(40.0, -74.5, 41.0, -73.0).tileCount() < 60_000)
        assertThrows(IllegalArgumentException::class.java) { MapBounds(83.0, 1.0, 84.2, 11.8) }
        assertThrows(IllegalArgumentException::class.java) { MapBounds(-1.0, 179.0, -.99, -179.9) }
    }
}
