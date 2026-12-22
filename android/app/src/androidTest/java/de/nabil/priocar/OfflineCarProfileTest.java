package de.nabil.priocar;

import android.content.Context;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import btools.expressions.BExpressionContext;
import btools.expressions.BExpressionContextNode;
import btools.expressions.BExpressionContextWay;
import btools.router.ProfileCache;
import btools.router.RoutingContext;
import java.io.File;
import java.io.InputStream;
import java.nio.file.Files;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import org.junit.Test;
import org.junit.runner.RunWith;

import static org.junit.Assert.*;

/** Evaluates the actual packaged routing expressions with synthetic OSM tags. */
@RunWith(AndroidJUnit4.class)
public class OfflineCarProfileTest {
    private static float cost(BExpressionContext context, String... pairs) {
        int[] tags = context.createNewLookupData();
        for (int i = 0; i < pairs.length; i += 2) {
            context.addLookupValue(pairs[i], pairs[i + 1], tags);
        }
        context.evaluate(false, context.encode(tags));
        if (context instanceof BExpressionContextWay) {
            return ((BExpressionContextWay) context).getCostfactor();
        }
        return ((BExpressionContextNode) context).getInitialcost();
    }

    @Test public void allProfilesKeepCarAccessAndApplyOnlyRequestedExclusions() throws Exception {
        Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        File directory = Files.createTempDirectory(app.getCacheDir().toPath(), "profile").toFile();
        try {
            for (String name : new String[]{"lookups.dat", "car-vario.brf"}) {
                try (InputStream input = app.getAssets().open("brouter/" + name)) {
                    Files.copy(input, new File(directory, name).toPath());
                }
            }
            byte[] original = Files.readAllBytes(new File(directory, "car-vario.brf").toPath());
            assertArrayEquals(original, new OfflineCarProfile(Collections.emptyMap()).apply(original));
            Set<String> profiles = new HashSet<>();
            for (int mask = 0; mask < 16; ++mask) {
                boolean shortest = (mask & 1) != 0;
                boolean tolls = (mask & 2) != 0;
                boolean motorways = (mask & 4) != 0;
                boolean ferries = (mask & 8) != 0;
                Map<String, Object> options = new HashMap<>();
                options.put("routeMode", shortest ? "shortest" : "fastest");
                options.put("avoidTolls", tolls);
                options.put("avoidHighways", motorways);
                options.put("avoidFerries", ferries);
                OfflineCarProfile profile = new OfflineCarProfile(options);
                assertTrue(profiles.add(profile.getName()));
                File file = new File(directory, profile.getName());
                Files.write(file.toPath(), profile.apply(original));
                RoutingContext rc = new RoutingContext();
                rc.localFunction = file.getAbsolutePath();
                rc.turnInstructionMode = 3;
                ProfileCache.parseProfile(rc);
                try {
                    assertTrue(rc.carMode && rc.considerTurnRestrictions && !rc.buildBeelineOnRange);
                    assertEquals(3, rc.turnInstructionMode);
                    BExpressionContextWay way = rc.expctxWay;
                    assertEquals(shortest, way.getVariableValue("prioDistance", 0f) == 1f);
                    assertTrue(cost(way, "highway", "residential") < 9999);
                    assertTrue(cost(way, "highway", "residential", "motorcar", "no") >= 10000);
                    assertTrue(cost(way, "highway", "residential", "oneway", "-1") >= 10000);
                    assertEquals(motorways, cost(way, "highway", "motorway") >= 10000);
                    assertEquals(motorways, cost(way, "highway", "motorway_link") >= 10000);
                    assertEquals(tolls, cost(way, "highway", "primary", "toll", "yes") >= 10000);
                    assertEquals(ferries, cost(way, "route", "ferry") >= 10000);
                    assertEquals(tolls, cost(rc.expctxNode, "barrier", "toll_booth") >= 1000000);
                    assertEquals(tolls, cost(rc.expctxNode, "highway", "toll_gantry") >= 1000000);
                } finally {
                    ProfileCache.releaseProfile(rc);
                }
            }
        } finally {
            File[] files = directory.listFiles();
            if (files != null) for (File file : files) file.delete();
            directory.delete();
        }
    }

    @Test(expected = IllegalArgumentException.class) public void rejectsUnknownMode() {
        new OfflineCarProfile(Collections.singletonMap("routeMode", "unknown"));
    }

    @Test(expected = IllegalArgumentException.class) public void rejectsNonBooleanSwitch() {
        new OfflineCarProfile(Collections.singletonMap("avoidFerries", "true"));
    }

    @Test(expected = IllegalArgumentException.class) public void rejectsExplicitNullSwitch() {
        new OfflineCarProfile(Collections.singletonMap("avoidTolls", null));
    }
}
