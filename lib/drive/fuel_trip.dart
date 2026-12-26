import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';
import 'drive.dart';
import 'route.dart';

/// Compare two complete road itineraries at the same origin. Never derive
/// detours from a POI's lateral offset or mix remaining and total lengths.
class FuelTrip {
  const FuelTrip(this.plan, this.index, this.direct);
  final PlannedTrip plan;
  final int index;
  final DriveRoute direct;

  double get toStop => plan.arrivals[index];
  double get extraMeters =>
      math.max(0, plan.route.totalMeters - direct.totalMeters);
  double? get extraSeconds {
    final before = direct.seconds, after = plan.route.seconds;
    if (before == null || after == null) return null;
    return math.max(0, after - before);
  }

  bool reachable(double? range) => range == null || toStop < range;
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
              CameraIndex.distance(origin!, drive.here!) <= 35);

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
    bool Function() active,
  ) async {
    final start = origin;
    bool valid() => active() && canCheck && start == origin;
    const stale = RouteException(
      'Standort oder Route geändert. Bitte neu planen.',
    );
    if (!valid() || start == null || stops.isEmpty) throw stale;
    final result =
        _direct ?? await drive.services.itinerary(start, stops, active: valid);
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
    bool preserveGeometry = false,
  }) async {
    final snapshot = origin;
    bool valid() => active() && canCheck && snapshot == origin;
    const stale = RouteException(
      'Standort oder Route geändert. Bitte neu planen.',
    );
    if (!valid() || index < 0 || index >= stops.length || stops.length >= 9) {
      throw stale;
    }
    final start = origin!;
    final direct = (await baseline(valid)).route;
    if (!valid()) throw stale;
    final ordered = List<Place>.of(stops)..insert(index, station);
    // Range review returns just a DriveRoute to the original caller.
    // Preserve its station marker so navigation can recreate the visit.
    final ({DriveRoute route, List<double> arrivals}) via;
    if (preview && stops.length == 1) {
      final result = await drive.services.viaStation(
        start,
        station,
        stops.single.point,
        electric: false,
        active: valid,
      );
      via = (
        route: result.route,
        arrivals: [result.toStop, result.route.totalMeters],
      );
    } else {
      via = await drive.services.itinerary(start, ordered, active: valid);
    }
    if (!valid()) throw stale;
    if (direct.offline != via.route.offline) {
      _direct = null;
      throw const RouteException(
        'Routendienst gewechselt. Umweg erneut prüfen.',
      );
    }
    return FuelTrip(
      PlannedTrip(
        route: via.route,
        arrivals: List.unmodifiable(via.arrivals),
        stops: List.unmodifiable(ordered),
        origin: start,
        customOrigin: custom,
        preserveGeometry: preserveGeometry,
        preferences: drive.routePreferences,
      ),
      index,
      direct,
    );
  }
}
