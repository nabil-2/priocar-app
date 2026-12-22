package de.nabil.priocar;

import android.content.Context;
import android.os.Build;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Assume;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.io.File;
import java.io.InputStream;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.UUID;

import static org.junit.Assert.*;

/** Uses the real packaged profile. No permission, location or network requests. */
@RunWith(AndroidJUnit4.class)
public class OfflineRouterTest {
    private final Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();

    private Map<String, Object> hamburg(File directory) {
        return OfflineRouter.INSTANCE.route(app, directory, 53.5475256, 9.9873799, 53.5528, 10.00638);
    }

    @Test public void packagedEngineRejectsMissingGraphInsteadOfDrawingALine() throws Exception {
        try (InputStream license = app.getAssets().open("brouter/LICENSE")) {
            assertTrue(license.read() != -1);
        }
        File empty = new File(app.getCacheDir(), "no-segments-" + UUID.randomUUID());
        assertTrue(empty.mkdir());
        try {
            hamburg(empty);
            fail("Missing RD5 files must not produce a route");
        } catch (IllegalStateException expected) {
            assertEquals("Keine durchgehende Offline-Autoroute gefunden.", expected.getMessage());
        } finally {
            assertTrue(empty.delete());
        }
    }

    /** Stage E5_N50.rd5 and E10_N50.rd5 in files/offline-fixture, then pass -e segments true. */
    @Test public void realHamburgSegmentsYieldOrderedTurnsAndTime() {
        Assume.assumeTrue("true".equals(InstrumentationRegistry.getArguments().getString("segments")));
        Assume.assumeTrue("ranchu".equals(Build.HARDWARE) || "goldfish".equals(Build.HARDWARE));
        File directory = new File(app.getFilesDir(), "offline-fixture");
        assertTrue(new File(directory, "E5_N50.rd5").isFile());
        assertTrue(new File(directory, "E10_N50.rd5").isFile());
        Map<String, Object> response = hamburg(directory);
        assertEquals("Ok", response.get("code"));
        Map<?, ?> route = (Map<?, ?>) ((List<?>) response.get("routes")).get(0);
        Map<?, ?> geometry = (Map<?, ?>) route.get("geometry");
        assertEquals("LineString", geometry.get("type"));
        List<?> line = (List<?>) geometry.get("coordinates");
        assertTrue(line.size() > 10);
        assertTrue((double) ((List<?>) line.get(0)).get(0) < 10);
        assertTrue((double) ((List<?>) line.get(line.size() - 1)).get(0) > 10);
        Map<?, ?> leg = (Map<?, ?>) ((List<?>) route.get("legs")).get(0);
        List<?> steps = (List<?>) leg.get("steps");
        assertTrue("Expected a turn along the route", steps.size() >= 3);
        int cursor = -1;
        double duration = 0;
        for (int i = 0; i < steps.size(); ++i) {
            Map<?, ?> step = (Map<?, ?>) steps.get(i);
            Map<?, ?> turn = (Map<?, ?>) step.get("maneuver");
            int offset = line.subList(cursor + 1, line.size()).indexOf(turn.get("location"));
            assertTrue("Turn is missing or out of order", offset >= 0);
            cursor += offset + 1;
            if (i == 0) {
                assertEquals("depart", turn.get("type"));
                assertEquals(0, cursor);
            }
            if (i == steps.size() - 1) {
                assertEquals("arrive", turn.get("type"));
                assertEquals(line.size() - 1, cursor);
            } else {
                assertTrue((double) step.get("duration") > 0);
                duration += (double) step.get("duration");
            }
        }
        assertEquals((double) route.get("duration"), duration, 0.001);
    }

    @Test public void distanceSearchRetainsCarTimingAndDoesNotAffectTheNextRoute() {
        Assume.assumeTrue("true".equals(InstrumentationRegistry.getArguments().getString("segments")));
        Assume.assumeTrue("ranchu".equals(Build.HARDWARE) || "goldfish".equals(Build.HARDWARE));
        File directory = new File(app.getFilesDir(), "offline-fixture");
        Map<?, ?> fastest = (Map<?, ?>) ((List<?>) hamburg(directory).get("routes")).get(0);
        Map<String, Object> response = OfflineRouter.INSTANCE.route(app, directory,
                53.5475256, 9.9873799, 53.5528, 10.00638,
                Collections.singletonMap("routeMode", "shortest"));
        Map<?, ?> shortest = (Map<?, ?>) ((List<?>) response.get("routes")).get(0);
        assertTrue((int) shortest.get("distance") <= (int) fastest.get("distance"));
        assertTrue((double) shortest.get("duration") > 0);
        if (shortest.get("geometry").equals(fastest.get("geometry"))) {
            assertEquals((double) fastest.get("duration"), (double) shortest.get("duration"), 0.01);
        }
        assertEquals(fastest, ((List<?>) hamburg(directory).get("routes")).get(0));
    }
}
