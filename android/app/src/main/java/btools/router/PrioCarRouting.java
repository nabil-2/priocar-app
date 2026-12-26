package btools.router;

import java.io.File;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Same package as BRouter to access VoiceHint's actual commands and track
 * offsets. Do not infer directions from the polyline or parse translated GPX.
 */
public final class PrioCarRouting {
    private PrioCarRouting() {}

    public static Map<String, Object> route(File directory, File profile,
            double startLat, double startLon, double endLat, double endLon) {
        if (!directory.isDirectory()) throw new IllegalArgumentException("Offline-Daten fehlen.");
        List<OsmNodeNamed> waypoints = new ArrayList<>();
        waypoints.add(point("from", startLat, startLon));
        waypoints.add(point("to", endLat, endLon));
        RoutingContext config = new RoutingContext();
        config.localFunction = profile.getAbsolutePath();
        config.turnInstructionMode = 3; // Generate turn hints including roundabout exits.
        RoutingEngine engine = new RoutingEngine(null, null, directory, waypoints, config);
        engine.quite = true; // BRouter spelling. Never print a GPX track.
        if (!config.carMode || !(config.pm instanceof KinematicModel)
                || !config.considerTurnRestrictions || config.buildBeelineOnRange
                || config.turnInstructionMode != 3) {
            ProfileCache.releaseProfile(config);
            throw new IllegalStateException("Ungültiges Profil für Autorouten.");
        }
        if (config.expctxWay.getVariableValue("prioDistance", 0f) == 1f) {
            config.pm = new PrioCarDistanceModel((KinematicModel) config.pm, config);
        }
        engine.doRun(15_000L);
        OsmTrack track = engine.getFoundTrack();
        if (engine.getErrorMessage() != null || track == null || track.isDirty
                || track.distance <= 0 || track.nodes.size() < 2 || config.hasDirectRouting
                || track.voiceHints == null || track.voiceHints.transportMode() != VoiceHintList.TRANS_MODE_CAR) {
            throw new IllegalStateException("Keine durchgehende Offline-Autoroute gefunden.");
        }
        return encode(track);
    }

    private static OsmNodeNamed point(String name, double lat, double lon) {
        if (!(lat > -90 && lat < 90 && lon >= -180 && lon < 180)) {
            throw new IllegalArgumentException("Ungültiger Routenpunkt.");
        }
        OsmNodeNamed point = new OsmNodeNamed();
        point.name = name;
        point.ilon = 180000000 + (int) Math.round(lon * 1e6);
        point.ilat = 90000000 + (int) Math.round(lat * 1e6);
        return point;
    }

    // OSRM-style response consumed by DriveRoute.fromOsrm. RD5 omits street
    // names. Durations are differences of BRouter's cumulative travel times.
    private static Map<String, Object> encode(OsmTrack track) {
        List<OsmPathElement> nodes = track.nodes;
        int last = nodes.size() - 1;
        List<List<Double>> coordinates = new ArrayList<>(nodes.size());
        for (OsmPathElement node : nodes) {
            coordinates.add(Arrays.asList(
                    (node.getILon() - 180000000) / 1e6,
                    (node.getILat() - 90000000) / 1e6));
        }
        List<Map<String, Object>> steps = new ArrayList<>();
        Map<String, Object> current = new HashMap<>();
        current.put("type", "depart");
        int start = 0;
        for (VoiceHint hint : track.voiceHints.list) {
            int index = hint.indexInTrack;
            if (index < 0 || index > last || nodes.get(index).getILon() != hint.ilon
                    || nodes.get(index).getILat() != hint.ilat) {
                throw new IllegalStateException("Abbiegepunkt liegt außerhalb der Route.");
            }
            if (hint.cmd == VoiceHint.END) continue;
            Map<String, Object> next = maneuver(hint);
            // A heading at the very first vertex is covered by departure.
            if (index == 0) continue;
            steps.add(step(current, coordinates.get(start), nodes, start, index));
            current = next;
            start = index;
        }
        steps.add(step(current, coordinates.get(start), nodes, start, last));
        Map<String, Object> arrival = new HashMap<>();
        arrival.put("type", "arrive");
        steps.add(step(arrival, coordinates.get(last), nodes, last, last));
        Map<String, Object> geometry = new HashMap<>();
        geometry.put("type", "LineString");
        geometry.put("coordinates", coordinates);
        Map<String, Object> route = new HashMap<>();
        route.put("geometry", geometry);
        route.put("distance", track.distance);
        route.put("duration", (double) nodes.get(last).getTime());
        route.put("legs", Collections.singletonList(Collections.singletonMap("steps", steps)));
        Map<String, Object> response = new HashMap<>();
        response.put("code", "Ok");
        // The returned track starts and ends at the actual car network.
        response.put("waypoints", Arrays.asList(
                Collections.singletonMap("location", coordinates.get(0)),
                Collections.singletonMap("location", coordinates.get(last))));
        response.put("routes", Collections.singletonList(route));
        return response;
    }

    private static Map<String, Object> step(Map<String, Object> action, List<Double> location,
            List<OsmPathElement> nodes, int start, int end) {
        double duration = (double) nodes.get(end).getTime() - nodes.get(start).getTime();
        if (!"arrive".equals(action.get("type")) && (start >= end || !Double.isFinite(duration) || duration <= 0)) {
            throw new IllegalStateException("Ungültige Fahrzeit im Offline-Routenabschnitt.");
        }
        action.put("location", location);
        Map<String, Object> step = new HashMap<>();
        step.put("maneuver", action);
        step.put("name", "");
        step.put("duration", duration);
        return step;
    }

    static Map<String, Object> maneuver(VoiceHint hint) {
        Map<String, Object> result = new HashMap<>();
        String type = "turn";
        String modifier;
        switch (hint.cmd) {
            case VoiceHint.C: modifier = "straight"; break;
            case VoiceHint.TL: modifier = "left"; break;
            case VoiceHint.TR: modifier = "right"; break;
            case VoiceHint.TSLL: modifier = "slight left"; break;
            case VoiceHint.TSLR: modifier = "slight right"; break;
            case VoiceHint.TSHL: modifier = "sharp left"; break;
            case VoiceHint.TSHR: modifier = "sharp right"; break;
            case VoiceHint.KL: type = "fork"; modifier = "left"; break;
            case VoiceHint.KR: type = "fork"; modifier = "right"; break;
            case VoiceHint.EL: type = "off ramp"; modifier = "left"; break;
            case VoiceHint.ER: type = "off ramp"; modifier = "right"; break;
            case VoiceHint.TLU:
            case VoiceHint.TRU:
            case VoiceHint.TU: modifier = "uturn"; break;
            case VoiceHint.RNDB:
            case VoiceHint.RNLB:
                type = "roundabout";
                modifier = null;
                int exit = Math.abs(hint.getExitNumber());
                if (exit > 0) result.put("exit", exit);
                break;
            default: throw new IllegalStateException("Unbekannter Offline-Abbiegehinweis.");
        }
        result.put("type", type);
        if (modifier != null) result.put("modifier", modifier);
        return result;
    }
}
