package btools.router;

import btools.mapaccess.PhysicalFile;
import java.io.File;
import java.util.List;
import java.util.Map;

/** Network-free check using the production adapter without an Android runtime. */
public final class BRouterCheck {
    public static void main(String[] args) throws Exception {
        File graphs = new File(args[0]), profile = new File(args[1]), missing = new File(args[2]);
        for (String tile : List.of("E5_N50.rd5", "E10_N50.rd5")) {
            File source = new File(graphs, tile);
            assert PhysicalFile.checkVersionIntegrity(source) == 11;
            assert PhysicalFile.checkFileIntegrity(source) == null;
        }
        try {
            hamburg(missing, profile);
            throw new AssertionError("A missing graph must never yield a straight line");
        } catch (IllegalStateException expected) {
            // Routing failed, as it should.
        }
        try {
            PrioCarRouting.route(graphs, profile, Double.NaN, 10, 53.55, 10);
            throw new AssertionError("Expected an invalid waypoint");
        } catch (IllegalArgumentException expected) {
            // Rejected before coordinate conversion.
        }
        VoiceHint hint = new VoiceHint();
        hint.cmd = VoiceHint.RNLB;
        hint.roundaboutExit = -3;
        assert PrioCarRouting.maneuver(hint).equals(Map.of("type", "roundabout", "exit", 3));
        hint.cmd = VoiceHint.KL;
        assert PrioCarRouting.maneuver(hint).equals(Map.of("type", "fork", "modifier", "left"));
        hint.cmd = VoiceHint.BL;
        try {
            PrioCarRouting.maneuver(hint);
            throw new AssertionError("Unexpected beeline instruction");
        } catch (IllegalStateException expected) {
            // No invented car guidance for an off-road segment.
        }
        var result = hamburg(graphs, profile);
        assert result.equals(hamburg(graphs, profile)) : "unstable repeated routing";
        assert "Ok".equals(result.get("code"));
        var route = (Map<?, ?>) ((List<?>) result.get("routes")).get(0);
        var geometry = (Map<?, ?>) route.get("geometry");
        var line = (List<?>) geometry.get("coordinates");
        assert "LineString".equals(geometry.get("type")) && line.size() > 10;
        assert (double) ((List<?>) line.get(0)).get(0) < 10;
        assert (double) ((List<?>) line.get(line.size() - 1)).get(0) > 10;
        var leg = (Map<?, ?>) ((List<?>) route.get("legs")).get(0);
        var steps = (List<?>) leg.get("steps");
        assert steps.size() >= 3 : "expected at least one real turn";
        int index = -1;
        double elapsed = 0;
        for (int i = 0; i < steps.size(); ++i) {
            var step = (Map<?, ?>) steps.get(i);
            var turn = (Map<?, ?>) step.get("maneuver");
            var seconds = (double) step.get("duration");
            Object location = turn.get("location");
            int offset = line.subList(index + 1, line.size()).indexOf(location);
            assert offset >= 0 : "maneuver missing or out of order";
            index += offset + 1;
            if (i == 0) assert "depart".equals(turn.get("type")) && index == 0;
            if (i == steps.size() - 1) {
                assert "arrive".equals(turn.get("type")) && index == line.size() - 1;
                assert seconds == 0;
            } else {
                assert seconds > 0;
                elapsed += seconds;
            }
        }
        assert Math.abs(elapsed - (double) route.get("duration")) < 0.001;
        System.out.printf("Hamburg offline, %d m, %.1f s, %d points, %d maneuvers%n",
                route.get("distance"), elapsed, line.size(), steps.size() - 2);
    }

    private static Map<String, Object> hamburg(File graphs, File profile) {
        // Demo origin on Willy-Brandt-Straße and Hamburg Hauptbahnhof.
        return PrioCarRouting.route(graphs, profile, 53.5475256, 9.9873799, 53.5528, 10.00638);
    }
}
