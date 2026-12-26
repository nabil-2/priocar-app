part of 'drive.dart';

/// One car host shares the phone's Drive and location subscription. Its own
/// scene keeps camera state and route deltas independent of the phone map.
class _Projection {
  _Projection(this.drive);

  static const _channel = MethodChannel('priocar/projection');
  final Drive drive;
  final _scene = RoadScene();
  Timer? _timer;
  bool _registered = false;
  bool _parkedOnly = false;
  int _laneRevision = 0;
  int _revision = 0;
  int _session = 0;
  int _queryId = 0;
  int? _publishing;

  bool get attached => _timer != null;
  bool get _fresh =>
      !drive.reversing &&
      !drive.demo &&
      drive.located &&
      drive._freshFix(drive.now);

  void start() {
    _registered = true;
    _channel.setMethodCallHandler(_handle);
    unawaited(_ready());
  }

  Future<void> _ready() async {
    final revision = _revision;
    try {
      final connected = await _channel.invokeMethod<bool>('ready');
      // attach/detach can arrive before the startup handshake returns.
      if (_registered && _revision == revision && connected == true) _attach();
    } on MissingPluginException {
      // The phone remains usable without the car service.
    } on PlatformException {
      // A later explicit attach can still connect.
    }
  }

  void _attach() {
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => unawaited(_publish()),
    );
    drive._syncActivity(retry: true);
    drive._emit();
    refresh();
  }

  void refresh() {
    if (!attached) return;
    _revision++;
    _scene.reset();
    unawaited(_publish());
  }

  void _detach() {
    if (attached && !drive._vehicle._linked) drive._vehicle.disconnected();
    _session++;
    _cancelOffers();
    _revision++;
    _timer?.cancel();
    _timer = null;
    _scene.reset();
    // Keep an existing route, including an independently requested phone
    // route. Only invalidate the car's outstanding replacement request.
    if (drive._routingFromCar) drive._cancelRequest();
    drive._syncActivity();
    drive._emit();
  }

  void dispose() {
    if (!_registered) return;
    _registered = false;
    _channel.setMethodCallHandler(null);
    _detach();
  }

  static Map<String, Object> _place(Place p) => {
    'name': p.name,
    'lat': p.point.latitude,
    'lon': p.point.longitude,
  };

  Place? _destination(Object? data) {
    if (data case {'name': String name, 'lat': num lat, 'lon': num lon}) {
      if (name.trim().isNotEmpty && lat.abs() <= 90 && lon.abs() <= 180) {
        final point = Place(
          name.trim(),
          LatLng(lat.toDouble(), lon.toDouble()),
        );
        if (data['journey'] != null) {
          final current = switch (data['journey']) {
            'resume' => drive.resumeGoal,
            'parking' => drive.places.lastParking,
            _ => null,
          };
          return current?.point == point.point && current?.name == name
              ? current
              : null;
        }
        // Only a local suggestion may substitute the configured entrance.
        // Re-read on tap so a removed pin cannot survive in a cached car row.
        if (data['saved'] == true) {
          final entry = drive.places.find(point);
          if (entry == null ||
              !entry.saved ||
              entry.original.point != point.point) {
            return null;
          }
          return entry.defaultTarget;
        }
        return point;
      }
    }
    return null;
  }

  static bool _validPlace(Place p) =>
      p.name.trim().isNotEmpty &&
      p.point.latitude.abs() <= 90 &&
      p.point.longitude.abs() <= 180;

  static Map<String, Object> _suggestion(PlaceEntry entry) => {
    // Keep aliases out of search requests and route arguments.
    ..._place(entry.original),
    if (entry.saved) 'saved': true,
    'title': entry.place.name,
    'source': switch (entry.tag) {
      _ when entry.entrance?.preferred == true => 'Einfahrt',
      PlaceTag.home => 'Zuhause',
      PlaceTag.work => 'Arbeit',
      PlaceTag.normal when entry.saved => 'Gespeichert',
      PlaceTag.normal when entry.frequent => 'Häufig',
      PlaceTag.normal => 'Zuletzt',
    },
  };

  Future<List<Map<String, Object>>> _search(Object? query, String mode) async {
    final id = ++_queryId;
    final session = _session;
    bool current() =>
        attached && !drive.demo && session == _session && id == _queryId;
    if (!current() || query is! String) return const [];
    final text = query.trim();
    if (mode == 'search' && text.isEmpty) return const [];
    final library = drive.places;
    var remote = const <Place>[];
    try {
      if (mode == 'autocomplete' && canSuggestPlace(text)) {
        remote = await drive.services.suggest(
          text,
          _fresh ? drive.here : null,
          isCurrent: current,
        );
      } else if (mode == 'search') {
        remote = await drive.services.search(text, _fresh ? drive.here : null);
      }
    } catch (_) {
      // Keep local matches on a failed lookup. Never forward a server error.
    }
    if (!current()) return const [];
    await library.ready;
    if (!current()) return const [];
    final memory = <Map<String, Object>>[];
    if (text.isEmpty && mode == 'suggest') {
      final resume = drive.resumeGoal;
      if (resume != null) {
        memory.add({
          ..._place(resume),
          'title': library.displayName(resume),
          'source': 'Fortsetzen',
          'journey': 'resume',
        });
      }
      final parking = library.lastParking;
      if (parking != null) {
        memory.add({
          ..._place(parking),
          'source': 'Parkplatz',
          'journey': 'parking',
        });
      }
    }
    final local = library
        .suggestions(text)
        .where((e) => _validPlace(e.original))
        .take(5)
        .toList();
    if (remote.isEmpty) {
      return [
        ...memory,
        ...local
            .where(
              (e) => memory.every(
                (row) =>
                    row['lat'] != e.defaultTarget.point.latitude ||
                    row['lon'] != e.defaultTarget.point.longitude,
              ),
            )
            .map(_suggestion),
      ].take(5).toList();
    }

    // Keep local rows first, with room for two distinct geocoder hits.
    final hits = <Place>[];
    for (final p in remote) {
      if (!_validPlace(p) ||
          local.any((e) => PlaceLibrary.same(e.original, p)) ||
          hits.any((other) => PlaceLibrary.same(other, p))) {
        continue;
      }
      hits.add(p);
      if (hits.length == 5) break;
    }
    final first = local.take(5 - hits.take(2).length);
    return [
      ...first.map(_suggestion),
      for (final hit in hits.take(5 - first.length))
        {
          ..._place(hit),
          if (hit.offline)
            'source': hit.offlineDetail(_fresh ? drive.here : null),
        },
    ];
  }

  int _offerEpoch = 0, _nextOffer = 0;
  final _offers = <int, PlannedTrip>{};
  int? _offeredRoute, _offeredVisit;
  bool _activeOffer = false;

  void _cancelOffers() {
    _offerEpoch++;
    _offers.clear();
  }

  Future<Object?> _chooseRoute(MethodCall call) async {
    const changed = 'Die Route hat sich geändert. Bitte erneut vergleichen.';
    final args = call.arguments;
    if (args is! Map || !attached || !_fresh || drive.working) {
      return 'Route derzeit nicht verfügbar.';
    }
    final session = _session,
        routeId = drive._routeId,
        visited = drive.visitedStops;
    final active = args['routeId'] != null;
    if (active && (args['routeId'] != routeId || drive.destination == null)) {
      return changed;
    }
    final raw = args['goal'];
    final goal = active ? drive.destination : _destination(raw);
    if (goal == null) return changed;
    final stops = active
        ? drive.remainingStops
        : [
            if (raw is Map && raw['journey'] == 'resume')
              ...drive.places.unfinishedVia,
            goal,
          ];
    if (call.method == 'routeOptions') {
      _cancelOffers();
      final ticket = _offerEpoch;
      // CarRouteOptions expires its panel at 35 s. Stop dispatching work
      // a little earlier even if the native timeout event is still queued.
      final elapsed = Stopwatch()..start();
      try {
        final routes = await drive.compareRoutes(
          drive.here!,
          stops,
          current: () =>
              attached &&
              elapsed.elapsed < const Duration(seconds: 34) &&
              session == _session &&
              ticket == _offerEpoch &&
              routeId == drive._routeId &&
              visited == drive.visitedStops &&
              _fresh &&
              !drive.working,
        );
        if (!attached ||
            session != _session ||
            ticket != _offerEpoch ||
            routeId != drive._routeId ||
            visited != drive.visitedStops ||
            !_fresh ||
            drive.working) {
          return changed;
        }
        _offeredRoute = routeId;
        _offeredVisit = visited;
        _activeOffer = active;
        final result = <Map<String, Object>>[];
        for (final route in routes) {
          final id = ++_nextOffer;
          _offers[id] = drive.planForChoice(route)!;
          result.add({
            'id': id,
            'title': 'Route ${result.length + 1}',
            'metres': route.totalMeters,
            'seconds': ?(drive.routing.info(route)?.seconds ?? route.seconds),
            'trafficSource': ?drive.routing.info(route)?.source,
            if (route.via.isNotEmpty) 'via': route.via,
          });
        }
        if (result.isEmpty) return 'Keine Route gefunden.';
        return result;
      } on RouteException catch (e) {
        return e.message;
      } catch (_) {
        return 'Routen derzeit nicht verfügbar.';
      }
    }
    final plan = _offers[args['id']];
    _cancelOffers();
    if (plan == null ||
        _offeredRoute != routeId ||
        visited != _offeredVisit ||
        active != _activeOffer ||
        stops.length != plan.stops.length ||
        stops.indexed.any((s) => s.$2.point != plan.stops[s.$1].point) ||
        !drive.canStartPlan(plan)) {
      return changed;
    }
    final result = await drive._navigate(
      goal,
      fromCar: true,
      plan: plan,
      chosen: plan.route,
      countStart: !active,
    );
    if (attached && session == _session) refresh();
    return result;
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'acceptDetour':
      case 'declineDetour':
        final args = call.arguments, detour = drive.routing.offer;
        if (!attached ||
            !_fresh ||
            detour == null ||
            args is! Map ||
            args['id'] != detour.at.microsecondsSinceEpoch ||
            args['routeId'] != drive._routeId) {
          return 'Vorschlag abgelaufen.';
        }
        if (call.method == 'acceptDetour') {
          return drive.routing.accept(car: true);
        }
        drive.routing.decline();
        return null;
      case 'attach':
        _attach();
        return null;
      case 'detach':
        _detach();
        // The car-only engine can be destroyed as soon as we respond.
        await Future.wait([drive.places.pendingWrites, drive.reports.settled]);
        return null;
      case 'cancelRequest':
        // The centre screen may close while the cluster is still attached.
        _queryId++;
        if (attached && drive._routingFromCar) {
          drive._cancelRequest();
          drive._emit();
          refresh();
        }
        return null;
      case 'cancelSearch':
        _queryId++;
        return null;
      case 'suggest':
      case 'autocomplete':
      case 'search':
        return _search(call.arguments, call.method);
      case 'cancelRouteOptions':
        _cancelOffers();
        return null;
      case 'routeOptions':
      case 'selectRoute':
        return _chooseRoute(call);
      case 'route':
      case 'reroute':
      case 'stop':
        _queryId++;
        if (!attached) return 'Android Auto ist nicht verbunden.';
        if (drive.demo) return 'Hamburg-Beispiel auf dem Handy beenden.';
        if (call.method == 'stop') {
          drive.stopRoute();
          refresh();
          return null;
        }
        if (drive.working) return 'Route wird bereits berechnet.';
        if (!_fresh) return _status;
        final goal = call.method == 'reroute'
            ? drive.destination
            : _destination(call.arguments);
        if (goal == null) return 'Kein gültiges Ziel.';
        final session = _session;
        final saved =
            call.arguments is Map && call.arguments['journey'] == 'resume'
            ? drive.places.unfinishedVia
            : const <Place>[];
        final result = call.method == 'reroute' && drive.viaPoints.isNotEmpty
            ? await drive.rerouteStops(fromCar: true)
            : await drive._navigate(
                goal,
                fromCar: true,
                via: saved.isEmpty ? null : [...saved, goal],
              );
        if (attached && session == _session) refresh();
        return result;
      default:
        throw MissingPluginException();
    }
  }

  Future<DriveRoute?> lowRange(
    LatLng origin,
    Place goal,
    DriveRoute direct,
    int token,
  ) async {
    final range = drive.vehicleRangeMeters;
    if (range == null) return direct;
    bool valid() =>
        attached &&
        token == drive._routes &&
        drive.readyForRoute &&
        !drive.demo &&
        CameraIndex.distance(origin, drive.here!) <= 35;
    try {
      final electric = drive.vehicleElectric;
      final choice = await _channel.invokeMethod<String>('shortRange', {
        'rangeKm': (range / 1000).floor(),
        'tripKm': (direct.totalMeters / 1000).ceil(),
        'electric': electric,
        'offline': direct.offline || drive.offlineMode,
      });
      if (!valid() || choice == null) return null;
      if (choice == 'direct') return direct;
      if ((choice != 'charge' && choice != 'fuel') ||
          direct.offline ||
          drive.offlineMode) {
        return null;
      }
      final charge = choice == 'charge';
      if (electric != null && electric != charge) return null;
      bool compatible() =>
          valid() &&
          !drive.offlineMode &&
          (drive.vehicleElectric == null || drive.vehicleElectric == charge) &&
          (drive.vehicleRangeMeters ?? 0) > 0;
      if (!compatible()) return null;
      final plan = FuelPlan(
        direct.points,
        direct.totalMeters,
        drive.vehicleRangeMeters!,
      );
      final stations = await drive.services.stations(
        plan.center,
        electric: charge,
      );
      if (!compatible()) return null;
      final nearby = plan.nearby(stations);
      if (nearby.isEmpty) {
        throw const RouteException('Kein passender Stopp entlang der Route.');
      }
      final station = nearby.first.place;
      final via = await drive.services.viaStation(
        origin,
        station,
        goal.point,
        electric: charge,
        active: compatible,
      );
      if (!compatible()) return null;
      if (via.toStop >= drive.vehicleRangeMeters!) {
        throw const RouteException('Stopp außerhalb der Restreichweite.');
      }
      final accept = await _channel.invokeMethod<bool>('confirmStation', {
        'name': station.name,
        'km': (via.toStop / 1000).ceil(),
        'extra': ((via.route.totalMeters - direct.totalMeters) / 1000)
            .ceil()
            .clamp(0, 100000),
        'electric': charge,
      });
      return accept == true &&
              compatible() &&
              via.toStop < drive.vehicleRangeMeters!
          ? via.route
          : null;
    } on MissingPluginException {
      throw const RouteException('Reichweite am Handy prüfen.');
    } on PlatformException {
      throw const RouteException('Stopp am Handy planen.');
    }
  }

  String get _status {
    if (drive.reversing) return 'Rückwärtsgang';
    if (drive.estimateStatus case final text?) return text;
    if (drive.demo) return 'Hamburg-Beispiel auf dem Handy beenden';
    if (!_fresh) {
      if (drive.located && drive.parked) return 'Standort wird aktualisiert';
      if (drive.needsService) return 'GPS auf dem Handy einschalten';
      if (drive.location == 'Standort aktivieren' || drive.needsSettings) {
        return 'Genauen Standort auf dem Handy erlauben';
      }
      return drive.location == 'GPS' ? 'GPS-Signal fehlt' : drive.location;
    }
    if (drive.working) return 'Route wird berechnet …';
    if (drive.progress?.offRoute == true) return 'Route verlassen';
    return drive.destination == null ? 'Freie Fahrt' : 'Navigation aktiv';
  }

  Map<String, Object> _frame() {
    final fresh = _fresh;
    final located =
        fresh ||
        (!drive.demo &&
            drive.located &&
            (drive.parked ||
                drive.estimatedPosition != null ||
                drive.reversing));
    final goal = drive.destination;
    final progress = drive.progress;
    final eta = drive.eta;
    final road = <String, Object>{};
    if (located) {
      // Stationary devices may report less often. Keep the map visible for
      // Drive's seven-second fix window, but expire live markers and turns.
      final parkedOnly = !fresh;
      final revision = drive.route?.laneRevision ?? 0;
      if (_parkedOnly != parkedOnly || _laneRevision != revision) {
        _scene.reset();
      }
      _laneRevision = revision;
      _parkedOnly = parkedOnly;
      final changes = _scene.frame(drive, null);
      if (changes != null) road.addAll(changes);
      final pins = road['pins'];
      if (parkedOnly && pins is List) {
        road['pins'] = [
          for (final p in pins)
            if (const {'car', 'goal', 'home', 'work'}.contains(p[0]) ||
                (p[0] as String).startsWith('via'))
              p,
        ];
      }
      if (road.containsKey('path') && drive.route != null) {
        road['steps'] = drive.route!.projectionSteps;
        final lanes = drive.route!.projectionLanes;
        if (lanes.isNotEmpty) road['laneSteps'] = lanes;
        road['distance'] = drive.route!.totalMeters;
      }
    } else {
      _scene.reset();
      road['weather'] = Float64List(0);
      road['path'] = Float64List(0);
      road['pins'] = const [];
      road['focus'] = false;
      road['approachingStop'] = false;
      road['speedMps'] = 0.0;
      road['vehicleLights'] = 0;
      road['vehicleDoors'] = 0;
    }
    return {
      'road': road,
      if (fresh) 'roadLimitKmh': ?drive.roadLimitKmh,
      'canFocus': fresh && drive.garage.canProjectPreview,
      'panel': fresh ? drive.panel : const <String, Object>{},
      'located': located,
      'fresh': fresh,
      'activeRoute': !drive.demo && goal != null,
      'routeId': drive._routeId,
      'status': _status,
      'demo': drive.demo,
      'working': drive.working && !drive.demo,
      'routingFromCar': drive._routingFromCar,
      if (fresh && goal != null && progress != null)
        'nav': {
          ..._place(goal),
          'offRoute': progress.offRoute,
          'remaining': progress.meters,
          'turn': progress.turnMeters,
          'remainingSeconds': ?eta?.remaining,
          'trafficSource': ?drive.routing.active?.source,
          'queueLabel': ?drive.routing.queueLabel,
          'roadworkLabel': ?drive.routing.roadworkAhead?.label,
          if (drive.routing.offer case final detour?)
            'detour': {
              'id': detour.at.microsecondsSinceEpoch,
              'saving': detour.saving,
              'untilFork': drive.routing.untilFork,
            },
          'turnSeconds': ?eta?.turn,
          'cue': progress.instruction,
          'street': progress.street,
          'type': progress.type,
          'modifier': progress.modifier,
          if (progress.guidance case final guide?) ...{
            'laneMeters': guide.meters,
            'laneSeconds': ?guide.seconds,
            'lanes': [for (final lane in guide.lanes) lane.wire],
          },
        },
    };
  }

  Future<void> _publish() async {
    final revision = _revision;
    if (!attached || _publishing == revision) return;
    _publishing = revision;
    try {
      await _channel
          .invokeMethod<void>('frame', _frame())
          .timeout(const Duration(seconds: 1));
    } catch (_) {
      // Retry with full geometry if the host missed a delta.
      if (revision == _revision) _scene.reset();
    } finally {
      if (_publishing == revision) _publishing = null;
    }
  }
}
