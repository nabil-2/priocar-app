import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'drive.dart';
import 'route.dart';

/// Compare two complete road itineraries at the same origin. Never derive
/// detours from a POI's lateral offset or mix remaining and total lengths.
class FuelTrip {
  const FuelTrip(
    this.plan,
    this.index,
    this.direct, {
    this.firstDirect,
    this.rangeMeters,
  });
  final PlannedTrip plan;
  final int index;
  final DriveRoute direct;
  final double? firstDirect;
  final double? rangeMeters;

  // Use the longer provider distance for the range check only. Navigation
  // and stop progression need the precise geometry offset of the maneuver.
  double get toStop => rangeMeters ?? plan.arrivals[index];
  double get extraMeters =>
      math.max(0, plan.route.totalMeters - direct.totalMeters);
  double? get extraSeconds {
    final before = direct.seconds, after = plan.route.seconds;
    if (before == null || after == null) return null;
    return math.max(0, after - before);
  }

  bool reachable(double? range) => range == null || toStop < range;

  bool stillOnBoth(LatLng here) =>
      direct.passes(here, beforeMeters: firstDirect) &&
      plan.route.passes(here, beforeMeters: plan.arrivals.first);
}

/// Snapshot one editing or navigation session. The driver may have continued
/// through a stop or accepted a new route on the head unit while comparing.
class FuelJourney {
  FuelJourney(
    this.drive,
    List<Place> stops, {
    LatLng? from,
    this.navigating = false,
    this.preview = false,
  }) : stops = List.unmodifiable(stops),
       _origin = from ?? (drive.located ? drive.here : null),
       custom = from != null,
       _route = drive.route,
       _visited = drive.visitedStops,
       _revision = drive.routing.revision,
       _options = drive.routePreferences.bits;

  final Drive drive;
  LatLng? _origin;
  LatLng? get origin => _origin;
  final List<Place> stops;
  final bool custom, navigating;
  final bool preview;
  bool get needsRoute => navigating || preview;
  final DriveRoute? _route;
  final int _visited, _revision, _options;
  ({DriveRoute route, List<double> arrivals})? _direct;

  bool get current =>
      !drive.demo &&
      identical(_route, drive.route) &&
      _visited == drive.visitedStops &&
      _revision == drive.routing.revision &&
      _options == drive.routePreferences.bits &&
      (!navigating ||
          stops.isNotEmpty &&
              drive.destination == stops.last &&
              drive.canCompare &&
              drive.progress?.offRoute == false);

  bool get canCheck =>
      current &&
      origin != null &&
      !drive.offlineMode &&
      drive.visible &&
      (custom ||
          drive.located &&
              drive.here != null &&
              (navigating || CameraIndex.distance(origin!, drive.here!) <= 35));

  bool accepts(FuelTrip trip) {
    if (!canCheck) return false;
    if (!navigating && trip.plan.origin != origin) return false;
    if (custom || !needsRoute) return true;
    final here = drive.here!;
    final moved = CameraIndex.distance(trip.plan.origin, here);
    // At very close stations even a 35 m movement can pass the stop.
    final first = math.min(
      trip.firstDirect ?? trip.direct.totalMeters,
      trip.plan.arrivals.first,
    );
    if (moved <= 35 && moved < first) return true;
    return trip.stillOnBoth(here);
  }

  // Moving the start invalidates only the detour comparison. A route
  // chosen elsewhere or a newly visited waypoint still invalidates the page.
  bool get canRefresh =>
      !custom &&
      !preview &&
      current &&
      drive.located &&
      drive.here != null &&
      !drive.offlineMode;

  void refreshOrigin() {
    if (!canRefresh) return;
    _origin = drive.here;
    _direct = null;
  }

  /// Use the same road, ordered visits and origin when looking for breaks.
  Future<({DriveRoute route, List<double> arrivals})> baseline(
    bool Function() active, {
    bool refresh = false,
  }) async {
    final start = origin;
    bool valid() => active() && canCheck && start == origin;
    const stale = RouteException(
      'Standort oder Route geändert. Bitte neu planen.',
    );
    if (!valid() || start == null || stops.isEmpty) throw stale;
    if (refresh) _direct = null;
    final result =
        _direct ?? await drive.orderedVisitRoute(start, stops, valid);
    if (!valid()) throw stale;
    if (!result.route.offline && result.route.seconds != null) {
      _direct = result;
    }
    return result;
  }

  Future<FuelTrip> check(
    Place station,
    int index,
    bool Function() active, {
    bool rest = false,
  }) async {
    if (!rest && navigating && canRefresh && active() && drive.here != origin) {
      refreshOrigin();
    }
    final snapshot = origin;
    bool valid() => active() && canCheck && snapshot == origin;
    const stale = RouteException(
      'Standort oder Route geändert. Bitte neu planen.',
    );
    if (!valid() || index < 0 || index >= stops.length || stops.length >= 9) {
      throw stale;
    }
    final start = origin!;
    final direct = await baseline(valid);
    if (!valid()) throw stale;
    final ordered = List<Place>.of(stops)..insert(index, station);
    // Range review returns just a DriveRoute to the original caller.
    // Preserve its station marker so navigation can recreate the visit.
    final ({DriveRoute route, List<double> arrivals}) via;
    double? rangeMeters;
    if (!rest &&
        preview &&
        stops.length == 1 &&
        !drive.routing.preferAlternatives) {
      final result = await drive.services.viaStation(
        start,
        station,
        stops.single.point,
        electric: false,
        active: valid,
      );
      rangeMeters = result.toStop;
      via = (
        route: result.route,
        arrivals: [
          result.route.stationMeters ?? result.toStop,
          result.route.totalMeters,
        ],
      );
    } else {
      via = await drive.orderedVisitRoute(start, ordered, valid);
    }
    if (!valid()) throw stale;
    if (direct.route.offline != via.route.offline) {
      _direct = null;
      throw const RouteException(
        'Routendienst gewechselt. Umweg erneut prüfen.',
      );
    }
    if (!rest && (preview || navigating) && via.route.station == null) {
      via.route.noteFuelStop(station, via.arrivals[index]);
    }
    final result = FuelTrip(
      PlannedTrip(
        route: via.route,
        arrivals: List.unmodifiable(via.arrivals),
        stops: List.unmodifiable(ordered),
        origin: start,
        customOrigin: custom,
        preserveGeometry: rest,
        preferences: drive.routePreferences,
      ),
      index,
      direct.route,
      firstDirect: direct.arrivals.first,
      rangeMeters: rangeMeters,
    );
    if (!accepts(result)) throw stale;
    return result;
  }
}

/// Price, rest, charging and parking comparisons all use the same local
/// preferences as the planner, without paying for live traffic previews.
extension OrderedVisits on Drive {
  Future<({DriveRoute route, List<double> arrivals})> orderedVisitRoute(
    LatLng start,
    List<Place> visits,
    bool Function() valid,
  ) async {
    if (!routing.preferAlternatives) {
      return services.itinerary(start, visits, active: valid);
    }
    // Apply the same local route preferences as the planner, without
    // making a paid traffic comparison on every inspected station.
    final ranked = await compareRoutes(
      start,
      visits,
      current: valid,
      traffic: false,
    );
    final best = ranked.isEmpty ? null : planForChoice(ranked.first);
    if (best == null) throw const RouteException('Keine passende Route.');
    return (route: best.route, arrivals: best.arrivals);
  }
}
