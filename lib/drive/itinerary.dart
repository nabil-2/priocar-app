part of 'drive.dart';

/// The preview and the navigation session use exactly the same road geometry.
/// Arrival offsets are cumulative (including the destination).
class PlannedTrip {
  const PlannedTrip({
    required this.route,
    required this.arrivals,
    required this.stops,
    required this.origin,
    required this.preferences,
    this.demo = false,
    this.customOrigin = false,
    this.preserveGeometry = false,
  });
  final DriveRoute route;
  final List<double> arrivals;
  final List<Place> stops;
  final LatLng origin;
  final RoutePreferences preferences;
  final bool demo, customOrigin;
  // A verified detour is valid only on the exact route that was checked.
  final bool preserveGeometry;
}

class _StopProgress {
  _StopProgress(this.plan);
  final PlannedTrip plan;
  int index = 0;
  bool get pending => index < plan.stops.length - 1;
  double? meters(RouteProgress? p) => !pending || p == null || p.offRoute
      ? null
      : (plan.arrivals[index] - plan.route.totalMeters + p.meters)
            .clamp(0, double.infinity)
            .toDouble();

  /// Keep the stop visible on arrival. Clear it once we have driven past it,
  /// including after a GPS interruption. Never advance on an off-route fix.
  bool advance(RouteProgress? p) {
    if (!pending || p == null || p.offRoute) return false;
    final along = plan.route.totalMeters - p.meters;
    final before = index;
    while (pending) {
      final next = plan.arrivals[index + 1] - plan.arrivals[index];
      if (along < plan.arrivals[index] + (next / 2).clamp(0, 15)) break;
      index++;
    }
    return before != index;
  }
}

/// Retained for this drive, including detours and recalculations. Edits can
/// move a stop onto the carriageway even when the coordinates are unchanged.
class RestChecks {
  final _passes = Expando<RestPass>();
  static const renew = 'Rastplatz im Routenplaner entfernen und erneut suchen.';
  bool unverified(Place place) => place.restStop && _passes[place] == null;
  bool contains(Place place) => place.restStop || _passes[place] != null;

  void remember(PlannedTrip plan, int index, RestPass pass) {
    if (!pass.matches(plan.route, plan.arrivals[index])) {
      throw const RouteException(renew);
    }
    _passes[plan.stops[index]] = pass;
  }

  void checkVisitAccess(Place stop, DriveRoute route, double arrival) {
    if (!stop.checkedEntrance) return;
    if (!arrival.isFinite ||
        arrival < 0 ||
        arrival > route.totalMeters + .5 ||
        !(CameraIndex.distance(stop.point, route.positionAt(arrival)) <= 35)) {
      throw RouteException(
        stop.parkingStop
            ? 'Parkzufahrt geändert. Bitte Einfahrt und Fußweg erneut prüfen.'
            : 'Zufahrt zum Ladepunkt geändert. Bitte erneut prüfen.',
      );
    }
  }

  PlannedTrip verify(PlannedTrip plan) {
    var checked = false;
    for (var i = 0; i < plan.stops.length; i++) {
      final stop = plan.stops[i];
      if (stop.checkedEntrance) {
        checkVisitAccess(
          stop,
          plan.route,
          i < plan.arrivals.length ? plan.arrivals[i] : double.nan,
        );
        checked = true;
      }
      if (unverified(stop)) throw const RouteException(renew);
      final pass = _passes[stop];
      if (pass == null) continue;
      if (i >= plan.arrivals.length ||
          !pass.matches(plan.route, plan.arrivals[i])) {
        throw RouteException(
          'Zufahrt zu „${stop.name}“ geändert. Bitte Stopp entfernen und Rastplatz erneut suchen.',
        );
      }
      checked = true;
    }
    if (!checked || plan.preserveGeometry) return plan;
    return PlannedTrip(
      route: plan.route,
      arrivals: plan.arrivals,
      stops: plan.stops,
      origin: plan.origin,
      preferences: plan.preferences,
      customOrigin: plan.customOrigin,
      demo: plan.demo,
      preserveGeometry: true,
    );
  }
}

extension TripPlanning on Drive {
  List<Place> get remainingStops {
    final path = _stops;
    if (path == null) return [?destination];
    return path.plan.stops.sublist(path.index);
  }

  List<Place> get viaPoints {
    final path = _stops;
    if (path == null || !path.pending) return const [];
    return path.plan.stops.sublist(path.index, path.plan.stops.length - 1);
  }

  int get visitedStops => _stops?.index ?? 0;
  double? get toNextStop => _stops?.meters(progress);

  /// Bind each geometry to the exact origin, waypoint offsets and settings
  /// shown in the comparison. A second screen cannot overwrite an offer.
  PlannedTrip? planForChoice(DriveRoute choice) => _choices[choice];

  /// Keep the arrival offsets and pending stops when a comparison returns
  /// a newly checked route via a station instead of an original alternative.
  bool registerChoice(PlannedTrip plan) {
    if (!canStartPlan(plan) || plan.customOrigin) return false;
    _choices[plan.route] = plan;
    return true;
  }

  Future<List<DriveRoute>> compareRoutes(
    LatLng origin,
    List<Place> stops, {
    bool Function()? current,
    bool traffic = true,
  }) async {
    final ordered = List<Place>.unmodifiable(stops);
    final options = routePreferences;
    final simulated = demo;
    final revision = routing._revision;
    bool valid() =>
        !_disposed && revision == routing._revision && current?.call() != false;
    final candidates = await services.tripChoices(
      origin,
      ordered,
      current: valid,
    );
    final routes = [for (final c in candidates) c.route];
    if (!_disposed &&
        simulated == demo &&
        routePreferences.bits == options.bits) {
      await routing.check(
        origin,
        ordered,
        routes,
        current: valid,
        traffic: traffic,
      );
      routing.rank(routes, goal: ordered.last.point);
    }
    if (!valid() ||
        simulated != demo ||
        routePreferences.bits != options.bits) {
      throw const RouteException(
        'Routenoptionen geändert. Bitte neu vergleichen.',
      );
    }
    for (final c in candidates) {
      _choices[c.route] = PlannedTrip(
        route: c.route,
        arrivals: c.arrivals,
        origin: origin,
        preferences: options,
        demo: simulated,
        stops: ordered,
      );
    }
    return routes;
  }

  bool canStartPlan(PlannedTrip plan) =>
      readyForRoute &&
      !working &&
      plan.stops.isNotEmpty &&
      plan.stops.length <= (plan.customOrigin ? 9 : 10) &&
      plan.arrivals.length == plan.stops.length &&
      plan.demo == demo &&
      routePreferences.bits == plan.preferences.bits &&
      here != null &&
      (plan.customOrigin ||
          CameraIndex.distance(plan.origin, here!) <= 50 ||
          route != null && plan.route.passes(here!)) &&
      (!offlineMode || plan.route.offline);

  /// Only deliberately chosen starts may need a separate driving leg.
  /// A nearby route entrance is represented by a dotted access link.
  bool needsApproach(PlannedTrip plan) =>
      plan.customOrigin &&
      here != null &&
      CameraIndex.distance(plan.origin, here!) > 120 &&
      CameraIndex.distance(plan.route.points.first, here!) > 120;

  Future<String?> startPlan(PlannedTrip plan, {bool countStart = true}) async {
    if (!canStartPlan(plan)) {
      return 'Standort oder Optionen geändert. Bitte neu planen.';
    }
    return _navigate(
      plan.stops.last,
      fromCar: false,
      countStart: countStart,
      chosen: plan.route,
      plan: plan,
    );
  }

  Future<String?> rerouteStops({bool skip = false, bool fromCar = false}) {
    final stops = remainingStops;
    if (stops.isEmpty || working) return Future.value('Keine aktive Route.');
    if (skip && stops.length > 1) stops.removeAt(0);
    return _navigate(
      stops.last,
      fromCar: fromCar,
      countStart: false,
      via: stops,
      followOnRoad: !skip,
    );
  }

  void _advanceStops() {
    if (_stops?.advance(progress) != true) return;
    if (!demo && _vehicle.hasJourney) {
      unawaited(
        places.unfinished(destination, via: viaPoints, onlyIfCurrent: true),
      );
    }
  }
}
