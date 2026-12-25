part of 'drive.dart';

class Detour {
  const Detour(
    this.original,
    this.plan,
    this.at,
    this.start,
    this.fork,
    this.saving,
    this.extra,
    this.visited,
  );
  final DriveRoute original;
  final PlannedTrip plan;
  final DateTime at;
  final double start, fork, saving, extra;
  final int visited;
}

/// One budget, privacy switch and session for every automatic Routes call.
/// The device key is never exposed to Flutter. Only settings and a daily
/// counter survive a restart, never coordinates, route details or forecasts.
class TrafficRouting {
  TrafficRouting(this._d, this._api);
  final Drive _d;
  final RoutesApi _api;
  int _revision = 0;
  SharedPreferences? _storage;
  String? tollPass;
  bool _saved = false, _editing = false;
  bool get saved => _saved;
  bool get editing => _editing;
  bool get enabled =>
      saved && !_editing && !_d.demo && !_d.offlineMode && !_d._disposed;
  String? failure;
  DateTime? _retry;
  String _day = '';
  int _requests = 0;
  int limit = 96, minimumSaving = 5;
  String engine = 'GASOLINE';
  double consumption = 7, price = 1.8;
  bool avoidTunnels = false, sideOfRoad = false, pickup = false;
  bool municipal = true;
  bool get useCity =>
      municipal && !_d.demo && !_d.offlineMode && _storage != null;

  void setMunicipal(bool value) {
    municipal = value;
    _storage?.setBool('routes.city', value);
    reset();
    _changed();
  }

  bool get electric => engine == 'ELECTRIC';
  static const engines = {
    'GASOLINE': 'Benzin',
    'DIESEL': 'Diesel',
    'HYBRID': 'Hybrid',
    'ELECTRIC': 'Elektro',
  };
  static const limits = [20, 50, 96, 250, 500, 1000];
  String get _today => _d.now.toLocal().toIso8601String().substring(0, 10);
  int get used => _day == _today ? _requests : 0;
  int get left => math.max(0, limit - used);
  bool get available =>
      enabled && left > 0 && (_retry == null || !_d.now.isBefore(_retry!));
  String get status {
    if (_d.offlineMode) return 'Offline · lokale Route';
    if (_d.demo) return 'Beispiel · Abruf pausiert';
    if (!_saved) return 'Ohne Schlüssel · PrioCar';
    if (left == 0) return 'Tageslimit erreicht · PrioCar';
    return switch (failure) {
      'denied' ||
      'missing' => 'Schlüssel, Freigabe und Abrechnung prüfen · PrioCar',
      'quota' || 'limit' => 'Kontingent erschöpft · PrioCar',
      'budget' => 'Zu wenig Einheiten für diese Anfrage · PrioCar',
      'storage' => 'Zähler nicht speicherbar · PrioCar',
      'different' => 'Google Maps wählt einen anderen Weg · PrioCar',
      null => 'Google Maps · Routes API aktiv',
      _ => 'Google Maps nicht verfügbar · PrioCar',
    };
  }

  void _changed() {
    scheduleMicrotask(() {
      if (!_d._disposed) _d._emit();
    });
  }

  Future<void> restore(SharedPreferences prefs) async {
    _storage = prefs;
    municipal = prefs.get('routes.city') != false;
    final pass = prefs.get('routes.pass');
    if (pass is String && googleTollPasses.containsKey(pass)) tollPass = pass;
    final revision = _revision;
    final tally = prefs.get('routes.usage');
    if (tally is String) {
      final values = tally.split('/');
      if (values.length == 2) {
        _day = values.first;
        _requests = (int.tryParse(values.last) ?? 0).clamp(0, 1000);
      }
    }
    final value = prefs.get('routes.limit');
    if (value is int && limits.contains(value)) limit = value;
    final threshold = prefs.get('routes.minimum');
    if (threshold is int && threshold >= 2 && threshold <= 15) {
      minimumSaving = threshold;
    }
    final name = prefs.get('routes.engine');
    if (name is String && engines.containsKey(name)) engine = name;
    _energy(prefs);
    sideOfRoad = prefs.get('routes.side') == true;
    pickup = prefs.get('routes.pickup') == true;
    avoidTunnels = prefs.get('routes.tunnels') == true;
    try {
      final hasKey = await _api.saved();
      if (revision != _revision || _d._disposed) return;
      _saved = hasKey;
      _changed();
    } catch (_) {
      /* Optional native service. */
    }
  }

  void _energy(SharedPreferences? prefs) {
    final rate = prefs?.get('routes.rate.$engine');
    final cost = prefs?.get('routes.cost.$engine');
    consumption = rate is double && rate > 0 && rate <= 200
        ? rate
        : (electric ? 18 : 7);
    price = cost is double && cost >= 0 && cost <= 100
        ? cost
        : (electric ? .39 : 1.8);
  }

  void configure({
    int? daily,
    int? saving,
    bool? tunnels,
    bool? side,
    bool? stop,
    String? motor,
    double? rate,
    double? cost,
  }) {
    final prefs = _storage;
    if (daily != null && limits.contains(daily)) {
      limit = daily;
      prefs?.setInt('routes.limit', daily);
    }
    if (saving != null && saving >= 2 && saving <= 15) {
      minimumSaving = saving;
      prefs?.setInt('routes.minimum', saving);
      _offer = null;
    }
    if (tunnels != null || side != null || stop != null || motor != null) {
      reset();
      if (tunnels != null) {
        prefs?.setBool('routes.tunnels', avoidTunnels = tunnels);
      }
      if (side != null) prefs?.setBool('routes.side', sideOfRoad = side);
      if (stop != null) prefs?.setBool('routes.pickup', pickup = stop);
      if (motor != null && engines.containsKey(motor)) {
        engine = motor;
        prefs?.setString('routes.engine', engine);
        _energy(prefs);
      }
    }
    if (rate != null && rate > 0 && rate <= 200) {
      prefs?.setDouble('routes.rate.$engine', consumption = rate);
    }
    if (cost != null && cost >= 0 && cost <= 100) {
      prefs?.setDouble('routes.cost.$engine', price = cost);
    }
    _changed();
  }

  double cost(DriveRoute route) {
    final litres = info(route)?.google?.fuelLitres;
    // Fuel-equivalent litres aren't kWh or hybrid pump litres.
    return (litres != null && !electric && engine != 'HYBRID'
            ? litres
            : route.totalMeters * consumption / 100000) *
        price;
  }

  void setPass(String code) {
    if (code.isNotEmpty && !googleTollPasses.containsKey(code)) return;
    tollPass = code.isEmpty ? null : code;
    _storage?.setString('routes.pass', code);
    reset();
    _changed();
  }

  Future<String> edit({bool remove = false}) async {
    if (_editing || _d._disposed) return 'busy';
    _editing = true;
    reset();
    _changed();
    try {
      final result = remove
          ? (await _api.delete() ? 'deleted' : 'unavailable')
          : await _api.setup();
      if (result == 'saved' || result == 'deleted') _saved = result == 'saved';
      return result;
    } catch (_) {
      return 'unavailable';
    } finally {
      _editing = false;
      _changed();
    }
  }

  void reset() {
    ++_revision;
    _data = Expando<RouteTraffic>();
    _offer = null;
    _lastCheck = null;
    _retry = null;
    failure = null;
    if (_saved) unawaited(_api.cancel().catchError((_) {}));
  }

  Future<T?> _request<T>(int units, Future<T> Function() call) async {
    if (!available || units < 1) return null;
    if (units > left) {
      failure = 'budget';
      _changed();
      return null;
    }
    final rev = _revision;
    final today = _today;
    if (_day != today) {
      _day = today;
      _requests = 0;
    }
    _requests += units;
    _changed();
    bool valid() => rev == _revision && enabled;
    try {
      // Reserve before crossing the async boundary, including every matrix
      // element. A timeout does not imply the request was not billed.
      if (await _storage?.setString('routes.usage', '$today/$_requests') !=
          true) {
        throw const RoutesFailure('storage');
      }
      if (!valid()) return null;
      final data = await call();
      if (!valid()) return null;
      failure = null;
      _retry = null;
      return data;
    } catch (e) {
      if (valid()) {
        failure = e is RoutesFailure ? e.code : 'unavailable';
        final restricted = [
          'denied',
          'limit',
          'quota',
          'missing',
        ].contains(failure);
        _retry = _d.now.add(Duration(seconds: restricted ? 900 : 60));
      }
      return null;
    } finally {
      if (valid()) _changed();
    }
  }

  Future<List<GoogleTrip>> compute(
    List<LatLng> points, {
    bool alternatives = false,
    bool details = false,
    bool optimize = false,
    bool eco = false,
    bool tolls = false,
    bool? avoidTunnels,
    double? heading,
    bool? sideOfRoad,
    bool? pickup,
    String? engine,
    DateTime? departure,
    String? trafficModel,
    bool via = false,
  }) async {
    final orientation =
        heading ??
        (_d.here != null &&
                points.isNotEmpty &&
                _d.readyForRoute &&
                CameraIndex.distance(points.first, _d.here!) < 20
            ? _d._routeCourse
            : null);
    return await _request(
          1,
          () => _api.compute(
            points,
            preferences: _d.routePreferences,
            alternatives: alternatives,
            details: details,
            optimize: optimize,
            eco: eco,
            tolls: tolls,
            avoidTunnels: !optimize && (avoidTunnels ?? this.avoidTunnels),
            heading: orientation,
            sideOfRoad: sideOfRoad ?? this.sideOfRoad,
            pickup: pickup ?? this.pickup,
            tollPasses: [?tollPass],
            engine: engine ?? this.engine,
            departure: departure,
            trafficModel: trafficModel,
            via: via,
          ),
        ) ??
        const [];
  }

  Future<List<double?>> matrix(LatLng from, List<LatLng> targets) async =>
      await _request(
        targets.length,
        () => _api.matrix(from, targets, preferences: _d.routePreferences),
      ) ??
      List.filled(targets.length, null);

  Expando<RouteTraffic> _data = Expando<RouteTraffic>();
  RouteTraffic? info(DriveRoute? route) {
    if (route == null || _d.demo || _d.offlineMode || route.offline) {
      return null;
    }
    final row = _data[route];
    if (row == null || row.google != null && !enabled) return null;
    final age = _d.now.difference(row.at);
    return age.isNegative ||
            age > const Duration(minutes: 2) ||
            row.expires != null && !_d.now.isBefore(row.expires!)
        ? null
        : row;
  }

  double estimate(DriveRoute route) {
    final data = info(route);
    if (data != null) return data.seconds;
    final raw = route.seconds ?? route.totalMeters / 12;
    final range = _d.demo ? null : _d.reports.etaRange(route, _d.now);
    return range == null ? raw : raw * (range.low + range.high) / 2;
  }

  double get _along =>
      (_d.route?.totalMeters ?? 0) - (_d.progress?.meters ?? 0);
  RouteTraffic? get active => _d.progress?.offRoute == false && _d.readyForRoute
      ? info(_d.route)
      : null;
  RoadSection? get nextQueue => active?.ahead(_along);
  bool get queueNearSignal {
    final queue = nextQueue;
    return queue != null &&
        queue.start - _along <= (_d.approach?.meters ?? 0) + 40;
  }

  bool get queueNearWave =>
      nextQueue != null && nextQueue!.start - _along < 1200;
  double? get remaining => active?.remaining(_along);
  String? get queueLabel {
    final queue = nextQueue;
    if (queue == null) return null;
    final distance = queue.start - _along;
    String units(double m) => m < 1000
        ? '${(m / 10).ceil() * 10} m'
        : '${(m / 1000).toStringAsFixed(1)} km';
    return '${queue.level == 2 ? 'Stau' : 'Zäh'}${distance > 10 ? ' in ${units(distance)}' : ''} · ${units(queue.end - math.max(queue.start, _along))} lang';
  }

  /// Try Google's alternatives together. A local shape with no equivalent
  /// gets a bounded second chance using *local* via points. A different
  /// Google route is never copied into guidance or assigned to a nearby road.
  Future<void> check(
    LatLng origin,
    List<Place> stops,
    List<DriveRoute> routes, {
    double start = 0,
    bool live = false,
    bool traffic = true,
  }) async {
    if (_d._disposed ||
        _d.demo ||
        _d.offlineMode ||
        routes.isEmpty ||
        stops.isEmpty ||
        routes.first.offline) {
      return;
    }
    final id = _revision;
    final at = _d.now;
    bool valid() =>
        !_d._disposed &&
        !_d.demo &&
        !_d.offlineMode &&
        id == _revision &&
        (!live ||
            _d.readyForRoute &&
                _d.route == routes.first &&
                _d.progress?.offRoute == false);
    if (available && traffic) {
      final direct = stops.length == 1;
      final results = await compute(
        [origin, ...stops.map((s) => s.point)],
        details: true,
        alternatives: direct,
        eco: direct && !live,
        tolls: !live,
      );
      if (!valid()) return;
      var constrained = 0;
      for (final route in routes) {
        final offset = route == routes.first ? start : 0.0;
        RouteTraffic? matched;
        for (final result in results) {
          matched = matchTraffic(route, result, at, start: offset);
          if (matched != null) break;
        }
        final remaining = route.totalMeters - offset;
        if (matched == null &&
            remaining >= 300 &&
            results.isNotEmpty &&
            available &&
            constrained < (live ? 1 : 2)) {
          constrained++;
          final parts = (remaining / 650).ceil().clamp(3, 12);
          final shaped = await compute(
            [
              origin,
              for (var i = 1; i < parts; i++)
                route.positionAt(offset + remaining * i / parts),
              stops.last.point,
            ],
            via: true,
            details: true,
            tolls: !live,
          );
          if (!valid()) return;
          for (final result in shaped) {
            matched = matchTraffic(route, result, at, start: offset);
            if (matched != null) break;
          }
        }
        if (matched != null) _data[route] = matched;
      }
      if (results.isNotEmpty && routes.every((route) => info(route) == null)) {
        failure ??= 'different';
      }
    }
    if (!valid()) return;
    if (useCity && routes.any((r) => info(r)?.google == null)) {
      try {
        final lines = await _device
            .invokeListMethod<Object?>('roadFlow', {
              'lat': (origin.latitude * 1000).round() / 1000,
              'lon': (origin.longitude * 1000).round() / 1000,
            })
            .timeout(const Duration(milliseconds: 1700));
        if (!valid()) return;
        if (lines != null && lines.isNotEmpty) {
          final candidates = routes
              .where((r) => info(r)?.google == null && !r.offline)
              .toList();
          final now = _d.now;
          final rows = await computeCity((
            origin: origin,
            lines: lines,
            at: now,
            routes: candidates,
            partial: routes.first,
            start: start,
          ));
          if (!valid()) return;
          for (final (i, row) in rows.indexed) {
            if (row != null && info(candidates[i])?.google == null) {
              _data[candidates[i]] = row.forRoute(candidates[i]);
            }
          }
        }
      } catch (_) {
        // No feed or no platform. Keep the local estimate and learned range.
      }
    }
    _changed();
  }

  void rank(List<DriveRoute> routes) {
    if (routes.length < 2 || !routes.any((r) => info(r) != null)) return;
    final previous = List.of(routes);
    routes.sort((a, b) {
      if (avoidTunnels) {
        int score(DriveRoute r) => info(r)?.tunnels.isNotEmpty == true
            ? 2
            : info(r)?.google == null
            ? 1
            : 0;
        final priority = score(a).compareTo(score(b));
        if (priority != 0) return priority;
      }
      final byTime = _d.routePreferences.shortest
          ? a.totalMeters.compareTo(b.totalMeters)
          : estimate(a).compareTo(estimate(b));
      return byTime != 0
          ? byTime
          : previous.indexOf(a).compareTo(previous.indexOf(b));
    });
  }

  DateTime? _lastCheck,
      _lastOfferCheck,
      _dismissed,
      _lastRecovery,
      _firstMiss,
      _missFix;
  DriveRoute? _observed;
  int _misses = 0;
  bool _checking = false;
  Detour? _offer;

  Detour? get offer {
    final o = _offer;
    if (o == null ||
        _d.working ||
        !_d.readyForRoute ||
        _d.progress?.offRoute != false ||
        _d.route != o.original ||
        _d.visitedStops != o.visited ||
        _d.now.difference(o.at) > const Duration(seconds: 60) ||
        o.fork - _along < math.max(180, _d.kmh * 4) ||
        _d.routePreferences.bits != o.plan.preferences.bits ||
        info(o.original) == null ||
        info(o.plan.route) == null) {
      return null;
    }
    return o;
  }

  double get untilFork => offer == null ? 0 : offer!.fork - _along;
  void decline() {
    _dismissed = _d.now;
    _offer = null;
    _changed();
  }

  Future<String?> accept({bool car = false}) {
    final o = offer;
    if (o == null || !_d.canStartPlan(o.plan)) {
      return Future.value('Vorschlag abgelaufen.');
    }
    decline();
    return _d._navigate(
      o.plan.stops.last,
      fromCar: car,
      plan: o.plan,
      countStart: false,
    );
  }

  void started(bool same) {
    _observed = _d.route;
    _firstMiss = _missFix = null;
    _misses = 0;
    _offer = null;
    _lastCheck = info(_observed)?.at;
    _lastOfferCheck = null;
    if (!same) _dismissed = null;
    if (!same && _observed != null && _d.viaPoints.isEmpty) {
      final data = info(_observed);
      if (data?.google != null && data!.start == 0) {
        _d.reports.googleBaseline(data.seconds);
      }
    }
  }

  /// Triggered from the existing clock, also on an attached car display.
  /// Require distinct accurate moving fixes, never three timer polls of one
  /// stale location. A failure leaves every unvisited stop intact.
  void tick() {
    final route = _d.route, progress = _d.progress, fix = _d._fix;
    final now = _d.now;
    if (route == null ||
        _d.demo ||
        !_d.readyForRoute ||
        progress == null ||
        _d.working ||
        progress.atDestination ||
        _d.accuracy > 20 ||
        _d.accuracy <= 0) {
      _firstMiss = null;
      _misses = 0;
      return;
    }
    if (route != _observed) started(true);
    if (progress.offRoute) {
      _offer = null;
      if (fix == null ||
          _missFix == fix ||
          _d._routeCourse == null ||
          _d.kmh < 7) {
        return;
      }
      _missFix = fix;
      _firstMiss ??= fix;
      _misses++;
      if (_misses >= 3 &&
          fix.difference(_firstMiss!) >= const Duration(seconds: 3) &&
          (_lastRecovery == null ||
              now.difference(_lastRecovery!) >= const Duration(seconds: 30))) {
        _lastRecovery = now;
        _misses = 0;
        _firstMiss = null;
        unawaited(_d.rerouteStops(fromCar: !_d.visible));
      }
      return;
    }
    _firstMiss = null;
    _misses = 0;
    if (_checking ||
        route.offline ||
        _d.offlineMode ||
        progress.meters < 120 ||
        !available && !useCity) {
      return;
    }
    final due =
        _lastCheck == null ||
        now.difference(_lastCheck!) >= const Duration(seconds: 90);
    final queue = nextQueue;
    final changed =
        queue != null &&
        _d.kmh > 35 &&
        queue.level == 2 &&
        queue.start <= _along &&
        now.difference(_lastCheck ?? now) >= const Duration(seconds: 25);
    if (!due && !changed) return;
    _checking = true;
    _lastCheck = now;
    unawaited(
      _refresh(route, _d.here!, _along).whenComplete(() {
        _checking = false;
      }),
    );
  }

  Future<void> _refresh(DriveRoute current, LatLng origin, double start) async {
    final stops = _d.remainingStops;
    if (stops.isEmpty) return;
    final epoch = _revision, visited = _d.visitedStops, at = _d.now;
    bool valid() =>
        epoch == _revision &&
        !_d.working &&
        _d.readyForRoute &&
        _d.route == current &&
        _d.visitedStops == visited &&
        _d.progress?.offRoute == false &&
        _d.now.difference(at) < const Duration(seconds: 40);
    try {
      await check(origin, stops, [current], start: start, live: true);
      if (!valid()) return;
      final row = info(current);
      if (row == null ||
          row.at.isBefore(at) ||
          ((row.delay ?? 0) < minimumSaving * 40 &&
              !row.sections.any((s) => s.level == 2)) ||
          (_dismissed != null &&
              at.difference(_dismissed!) < const Duration(minutes: 10)) ||
          (_lastOfferCheck != null &&
              at.difference(_lastOfferCheck!) < const Duration(minutes: 4))) {
        return;
      }
      _lastOfferCheck = at;
      final options = await _d.services.tripChoices(origin, stops);
      if (!valid()) return;
      final forks = <DriveRoute, double>{};
      for (final item in options) {
        final fork = sharedApproach(current, start, item.route);
        if (fork != null && fork > 250 && fork <= 1900) {
          forks[item.route] = fork;
        }
      }
      if (forks.isEmpty) return;
      final choices = forks.keys.take(3).toList();
      await check(origin, stops, choices);
      if (!valid()) return;
      rank(choices);
      for (final route in choices) {
        final choice = info(route);
        if (choice == null ||
            choice.source != row.source ||
            avoidTunnels && choice.tunnels.isNotEmpty ||
            !route.passes(_d.here!)) {
          continue;
        }
        final saving = row.seconds - choice.seconds;
        if (saving < minimumSaving * 60) continue;
        _offer = Detour(
          current,
          PlannedTrip(
            route: route,
            arrivals: options.firstWhere((e) => e.route == route).arrivals,
            stops: stops,
            origin: origin,
            preferences: _d.routePreferences,
          ),
          at,
          start,
          start + forks[route]!,
          saving,
          route.totalMeters - (current.totalMeters - start),
          visited,
        );
        _changed();
        return;
      }
    } catch (_) {
      // Continue independent guidance during a failed background comparison.
    }
  }
}
