package btools.router;

import btools.expressions.BExpressionContextNode;
import btools.expressions.BExpressionContextWay;
import java.util.Map;

/**
 * Search by metres while keeping BRouter's car timing and junction model.
 * The built-in StdModel would estimate a second, incompatible ETA for the
 * same road. Keep the pinned car profile, including all access checks.
 */
final class PrioCarDistanceModel extends OsmPathModel {
    private final RoutingContext timing = new RoutingContext();

    PrioCarDistanceModel(KinematicModel model, RoutingContext config) {
        timing.pm = model;
        timing.expctxWay = config.expctxWay;
        timing.expctxNode = config.expctxNode;
    }

    @Override public void init(BExpressionContextWay way, BExpressionContextNode node,
                              Map<String, String> parameters) {
        timing.expctxWay = way;
        timing.expctxNode = node;
        timing.pm.init(way, node, parameters);
    }

    @Override public OsmPrePath createPrePath() { return timing.pm.createPrePath(); }
    @Override public OsmPath createPath() { return new DistancePath(); }

    private final class DistancePath extends OsmPath {
        private KinematicPath car;

        @Override protected void init(OsmPath previous) {
            KinematicPath before = ((DistancePath) previous).car;
            if (before != null) {
                car = new KinematicPath();
                car.init(before);
            }
        }

        @Override protected void resetState() { car = null; }

        @Override protected double processWaySection(RoutingContext rc, double distance,
                double climb, double elevation, double angle, double cosine, boolean start,
                int section, int lastPriority) {
            // OsmPath already evaluates oneway, access and turn constraints.
            // Keep the car's energy and time accumulation independent of the
            // cost used by the search. Each request owns its own model.
            // Search candidates only need distance. Allocate the extra car
            // state during BRouter's detailed retrace of the chosen path.
            if (message == null) return distance;
            if (car == null) car = new KinematicPath();
            timing.inverseDirection = rc.inverseDirection;
            timing.firstPrePath = rc.firstPrePath;
            car.priorityclassifier = priorityclassifier;
            car.message = message;
            double cost = car.processWaySection(timing, distance, climb, elevation, angle,
                    cosine, start, section, lastPriority);
            return cost < 0 ? cost : distance;
        }

        @Override protected double processTargetNode(RoutingContext rc) {
            if (targetNode.nodeDescription == null) return 0;
            // Keep barriers and access restrictions in both passes.
            KinematicPath node = car == null ? new KinematicPath() : car;
            node.targetNode = targetNode;
            node.message = message;
            return node.processTargetNode(timing);
        }

        @Override public double getTotalTime() { return car == null ? 0 : car.getTotalTime(); }
        @Override public double getTotalEnergy() { return car == null ? 0 : car.getTotalEnergy(); }
        @Override public int elevationCorrection() { return 0; }
        @Override public boolean definitlyWorseThan(OsmPath other) { return cost > other.cost; }
    }
}
