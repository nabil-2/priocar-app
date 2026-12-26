import 'package:latlong2/latlong.dart' show LatLng;
import 'drive.dart';
import 'fuel_trip.dart';
import 'journey_planner.dart';
import 'municipal_data.dart';
import 'route.dart';
import 'visit_weather.dart';

typedef VisitChange = ({
  PlannedTrip plan,
  int index,
  int minutes,
  int basePause,
  int parking,
  int walking,
});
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
  bool get canBrowse =>
      drive.canEditWhileParked &&
      !drive.demo &&
      !plan.demo &&
      plan.stops.isNotEmpty &&
      plan.stops.length == draft.visits.length &&
      drive.visible &&
      drive.routing.revision == revision &&
      identical(drive.route, _active) &&
      drive.visitedStops == _visited &&
      drive.routePreferences.bits == plan.preferences.bits;
  bool get available =>
      canBrowse &&
      !plan.route.offline &&
      !plan.stops.any(drive.restChecks.unverified) &&
      !drive.offlineMode &&
      (plan.customOrigin || drive.canStartPlan(plan));

  // A named refuelling visit and an inspected motorway access carry
  // navigation obligations. Only ordinary visits can become parking sites.
  bool canReplace(int index) =>
      index >= 0 &&
      index < plan.stops.length &&
      !plan.stops[index].fuelStop &&
      !drive.restChecks.contains(plan.stops[index]);

  // The driver can start moving and stop again between two rendered frames.
  // Observe every drive notification while the parking sheet is on the stack.
  bool _parkingEnded = false;
  bool get canPark =>
      !_parkingEnded &&
      available &&
      !drive.working &&
      canReplace(plan.stops.length - 1) &&
      !plan.stops.last.chargingStop &&
      plan.stops.indexed.every(
        (e) => identical(e.$2, draft.visits[e.$1].place),
      );

  void checkParking() {
    if (!canPark) _parkingEnded = true;
  }

  Future<bool> online(bool Function() active) async {
    if (!active() || !available) return false;
    final store = drive.services.offline;
    try {
      if (store != null && await store.policy() == LocalPolicy.local) {
        return false;
      }
    } catch (_) {
      return false;
    }
    return active() && available;
  }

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
        !canReplace(index) ||
        plan.stops[index].chargingStop && !entry.chargingStop ||
        !await online(active)) {
      throw failure;
    }
    final ordered = List<Place>.of(plan.stops);
    final visit = plan.stops[index];
    ordered[index] = Place(
      visit.name,
      entry.point,
      originalName: visit.originalName ?? visit.name,
      addressPoint: door(index),
      chargingStop: entry.chargingStop,
      parkingStop: !entry.chargingStop,
    );
    final via = await drive.orderedVisitRoute(plan.origin, ordered, valid);
    final after = via.route.seconds;
    if (!valid() ||
        via.route.offline ||
        after == null ||
        !after.isFinite ||
        after <= 0 ||
        via.arrivals.length != ordered.length ||
        !via.arrivals[index].isFinite ||
        via.arrivals[index] < 0 ||
        via.arrivals[index] > via.route.totalMeters + .5 ||
        nearbyDistance(via.route.positionAt(via.arrivals[index]), entry.point) >
            35) {
      throw failure;
    }
    final checked = drive.restChecks.verify(
      PlannedTrip(
        route: via.route,
        arrivals: List.unmodifiable(via.arrivals),
        stops: List.unmodifiable(ordered),
        origin: plan.origin,
        preferences: plan.preferences,
        customOrigin: plan.customOrigin,
        preserveGeometry: true,
      ),
    );
    if (!await online(active)) throw failure;
    final there = await drive.services.streetPath(
      exit,
      pedestrianTarget ?? door(index),
      current: valid,
    );
    if (!await online(active)) throw failure;
    final back = await drive.services.streetPath(
      pedestrianTarget ?? door(index),
      exit,
      current: valid,
    );
    if (!valid()) throw failure;
    return (
      plan: checked,
      there: there,
      back: back,
      extraSeconds: (after - plan.route.seconds!).ceil(),
    );
  }
}
