package de.nabil.priocar;

import android.content.Context;
import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

import static org.junit.Assert.*;

/** Synthetic fixtures only. Does not read the user's keys or connect to Google. */
@RunWith(AndroidJUnit4.class)
public class RoutesRequestTest {
    @Test public void instructionsShowTheAppAndCertificateOnSeparateLines() {
        Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String instructions = app.getString(R.string.routes_instructions, app.getPackageName(), "AA:BB:CC");
        assertTrue(instructions.contains("Routes API"));
        assertTrue(instructions.endsWith("\n" + app.getPackageName() + "\nSHA-1\nAA:BB:CC"));
    }

    @Test public void minimizedTrafficRequestAndBoundedResponse() throws Exception {
        Map<String, Object> input = new HashMap<>();
        input.put("lat", 53.5);
        input.put("lon", 10.1);
        input.put("endLat", 53.6);
        input.put("endLon", 10.2);
        input.put("label", "Private alias");
        RoutesRequest request = RoutesRequest.INSTANCE;
        String body = request.body(input);
        assertFalse(body.contains("Private alias"));
        JSONObject json = new JSONObject(body);
        assertEquals(4, json.length());
        assertEquals("TRAFFIC_AWARE", json.getString("routingPreference"));
        assertEquals("DRIVE", json.getString("travelMode"));
        assertEquals(53.5, json.getJSONObject("origin").getJSONObject("location")
            .getJSONObject("latLng").getDouble("latitude"), 0.00001);
        assertEquals(10.2, json.getJSONObject("destination").getJSONObject("location")
            .getJSONObject("latLng").getDouble("longitude"), 0.00001);
        input.put("lat", Double.NaN);
        assertNull(request.body(input));
        input.put("lat", 91.0);
        assertNull(request.body(input));
        String valid = "{\"routes\":[{\"duration\":\"183.25s\",\"distanceMeters\":1591}]}";
        Map<String, Number> result = request.parse(valid);
        assertEquals(2, result.size());
        assertEquals(183.25, result.get("seconds").doubleValue(), 0.00001);
        assertEquals(1591, result.get("meters").intValue());
        assertNull(request.parse(valid.replace("183.25s", "183.25")));
        assertNull(request.parse(valid.replace("183.25s", "86401s")));
        assertNull(request.parse(valid.replace("1591", "-1")));
        assertNull(request.parse("{\"routes\":[]}"));
    }

    @Test public void deletingOneCredentialPreservesTheOther() {
        Context app = InstrumentationRegistry.getInstrumentation().getTargetContext();
        String id = "test." + UUID.randomUUID();
        ProtectedKey first = new ProtectedKey(id + ".first", id + ".first");
        ProtectedKey second = new ProtectedKey(id + ".second", id + ".second");
        String sample = "AIza" + UUID.randomUUID().toString().substring(0, 35);
        try {
            first.save(app, sample);
            assertNull(second.read(app));
            second.save(app, sample);
            second.clear(app);
            assertFalse(second.exists(app));
            assertEquals(sample, first.read(app));
        } finally {
            first.clear(app);
            second.clear(app);
        }
    }
}
