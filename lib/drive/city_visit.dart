import 'package:latlong2/latlong.dart' show LatLng;
import 'drive.dart';
import 'journey_planner.dart';
import 'municipal_data.dart';
import 'route.dart';
import 'visit_weather.dart';

typedef VisitChange = ({PlannedTrip plan, int index, int minutes});
typedef VisitRoads = ({
  PlannedTrip plan,
  StreetPath there,
  StreetPath back,
  int extraSeconds,
});

/// A planning snapshot. Reject replies from a superseded preview, route,
/// location or routing policy before displaying or accepting a visit.
class CityVisit {
  CityVisit(this.drive, this.plan, this.draft, this.revision, {this.weather})
    : _active = drive.route,
      _visited = drive.visitedStops;
  final Drive drive;
  final VisitWeather? weather;
  final PlannedTrip plan;
  final JourneyDraft draft;
  final int revision;
  final DriveRoute? _active;
  final int _visited;
  bool get available =>
      !drive.demo &&
      !drive.offlineMode &&
      drive.visible &&
      drive.routing.revision == revision &&
      identical(drive.route, _active) &&
      drive.visitedStops == _visited &&
      drive.routePreferences.bits == plan.preferences.bits &&
      (plan.customOrigin || drive.canStartPlan(plan));

  LatLng door(int index) =>
      plan.stops[index].addressPoint ?? plan.stops[index].point;

  Future<VisitRoads> roads(
    int index,
    Place entry,
    LatLng exit,
    bool Function() active, {
    LatLng? pedestrianTarget,
  }) async {
    bool valid() => active() && available;
    const failure = RouteException(
      'Keine durchgehende Route mit Fahrzeit. Bitte Fahrt prüfen.',
    );
    if (!valid() ||
        plan.route.offline ||
        plan.route.seconds == null ||
        index < 0 ||
        index >= plan.stops.length) {
      throw failure;
    }
    final ordered = List<Place>.of(plan.stops);
    ordered[index] = Place(entry.name, entry.point, addressPoint: door(index));
    final via = await drive.services.itinerary(
      plan.origin,
      ordered,
      active: valid,
    );
    final after = via.route.seconds;
    if (!valid() ||
        via.route.offline ||
        after == null ||
        via.arrivals.length != ordered.length ||
        nearbyDistance(via.route.positionAt(via.arrivals[index]), entry.point) >
            35) {
      throw failure;
    }
    final there = await drive.services.streetPath(
      exit,
      pedestrianTarget ?? door(index),
      current: valid,
    );
    if (!valid()) throw failure;
    final back = await drive.services.streetPath(
      pedestrianTarget ?? door(index),
      exit,
      current: valid,
    );
    if (!valid()) throw failure;
    return (
      plan: PlannedTrip(
        route: via.route,
        arrivals: List.unmodifiable(via.arrivals),
        stops: List.unmodifiable(ordered),
        origin: plan.origin,
        preferences: plan.preferences,
        customOrigin: plan.customOrigin,
        preserveGeometry: true,
      ),
      there: there,
      back: back,
      extraSeconds: (after - plan.route.seconds!).ceil(),
    );
  }
}
