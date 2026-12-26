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
  TrafficRouting(this._d, this._api, {RoadworkLoader? roadworkLoader}) {
    busLanes = BusLaneFeed(() => _d.now, _changed);
    roadworks = RoadworkFeed(() => _d.now, _changed, load: roadworkLoader);
  }

  late final RoadworkFeed roadworks;
  late final BusLaneFeed busLanes;
  void refreshStreets(DriveRoute route) {
    if (!useCity || !roadworks.covers(route)) return;
    unawaited(roadworks.refresh(route));
    unawaited(busLanes.refresh(route, crossings(route)));
  }

  RoadworkNotice? get roadworkAhead {
    final route = _d.route, progress = _d.progress;
    if (route == null ||
        progress == null ||
        !useCity ||
        !_d.readyForRoute ||
        _d.approachingRoad ||
        progress.atDestination ||
        progress.offRoute ||
        _d.estimatedPosition != null ||
        !(_d.accuracy > 0 && _d.accuracy <= 20) ||
        roadworks.snapshot == null ||
        !roadworks.covers(route)) {
      return null;
    }
    return roadworks
        .notices(route, crossings(route), along: _along, traffic: active)
        .where((notice) => notice.showOnDrive)
        .firstOrNull;
  }

  final Drive _d;
  final RoutesApi _api;
  int _revision = 0;
  int get revision => _revision;
  bool get preferAlternatives => avoidTunnels || sideOfRoad || pickup;
  int _keyEdit = 0;
  SharedPreferences? _storage;
  final _pendingSettings = <String, Object>{};

  void _save(String name, Object value) {
    final prefs = _storage;
    if (prefs == null) {
      _pendingSettings[name] = value;
      return;
    }
    switch (value) {
      case int n:
        prefs.setInt(name, n);
      case String s:
        prefs.setString(name, s);
      case bool b:
        prefs.setBool(name, b);
      case double n:
        prefs.setDouble(name, n);
    }
  }

  String? tollPass;
  bool _saved = false, _editing = false, _legacy = false;
  bool get saved => _saved;
  bool get legacy => _legacy;
  void forgetLegacy() {
    _legacy = false;
    _changed();
  }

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
    _save('routes.city', value);
    reset();
    _changed();
  }

  bool get electric => engine == 'ELECTRIC';
  final _crossings = Expando<List<RoadCrossing>>();
  List<RoadCrossing> crossings(DriveRoute route) =>
      _crossings[route] ??= roadCrossings(route);
  bool hasTunnel(DriveRoute route) =>
      info(route)?.tunnels.isNotEmpty == true ||
      crossings(route).any((c) => c.kind == 'tunnel');

  /// Offset of the destination pin from the final direction of travel.
  /// A pin close to the centre line is ambiguous.
  String? arrivalSide(DriveRoute route, LatLng target) {
    if (route.totalMeters < 20) return null;
    final end = route.points.last;
    final width = 111320 * math.cos(end.latitudeInRad);
    final x = (target.longitude - end.longitude) * width,
        y = (target.latitude - end.latitude) * 111320;
    if (x * x + y * y > 2500) return null;
    final before = route.positionAt(route.totalMeters - 15);
    final dx = (end.longitude - before.longitude) * width,
        dy = (end.latitude - before.latitude) * 111320;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 8 || (dx * x + dy * y).abs() / len > 12) return null;
    final offset = (dx * y - dy * x) / len;
    return offset.abs() < 4
        ? null
        : offset < 0
        ? 'rechts'
        : 'links';
  }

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
      'invalid' =>
        'Diese Anfrage wird von Google Maps nicht unterstützt · PrioCar',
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
    // SharedPreferences synchronously updates its in-memory view on set.
    // A choice made while the plugin was loading takes precedence.
    _pendingSettings.forEach(_save);
    _pendingSettings.clear();
    municipal = prefs.get('routes.city') != false;
    final pass = prefs.get('routes.pass');
    if (pass is String && googleTollPasses.containsKey(pass)) tollPass = pass;
    final revision = _keyEdit;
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
      if (revision != _keyEdit || _d._disposed) return;
      _saved = hasKey;
      _changed();
      if (!hasKey) {
        final old = await _api.legacy();
        if (revision != _keyEdit || _d._disposed) return;
        _legacy = old;
        _changed();
      }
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
      _save('routes.limit', daily);
    }
    if (saving != null && saving >= 2 && saving <= 15) {
      minimumSaving = saving;
      _save('routes.minimum', saving);
      _offer = null;
    }
    if (tunnels != null || side != null || stop != null || motor != null) {
      reset();
      if (tunnels != null) {
        avoidTunnels = tunnels;
        _save('routes.tunnels', avoidTunnels);
      }
      if (side != null) {
        sideOfRoad = side;
        _save('routes.side', side);
      }
      if (stop != null) {
        pickup = stop;
        _save('routes.pickup', stop);
      }
      if (motor != null && engines.containsKey(motor)) {
        engine = motor;
        _save('routes.engine', engine);
        _energy(prefs);
      }
    }
    if (rate != null && rate > 0 && rate <= 200) {
      consumption = rate;
      _save('routes.rate.$engine', rate);
    }
    if (cost != null && cost >= 0 && cost <= 100) {
      price = cost;
      _save('routes.cost.$engine', cost);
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
    _save('routes.pass', code);
    reset();
    _changed();
  }

  Future<String> edit({bool remove = false}) async {
    if (!remove && !_d.parked) return 'moving';
    if (_editing || _d._disposed) return 'busy';
    _editing = true;
    ++_keyEdit;
    reset();
    _changed();
    try {
      final result = remove
          ? (await _api.delete() ? 'deleted' : 'unavailable')
          : await _api.setup();
      if (result == 'saved' || result == 'deleted') {
        _saved = result == 'saved';
        _legacy = false;
      } else {
        _saved = await _api.saved();
        _legacy = !_saved && await _api.legacy();
      }
      return result;
    } catch (_) {
      return 'unavailable';
    } finally {
      _editing = false;
      _changed();
    }
  }

  void reset() {
    if (!useCity || _d._disposed) {
      roadworks.reset();
      busLanes.reset();
      _d.clearWeather();
    }
    _city = null;
    ++_revision;
    _data = Expando<RouteTraffic>();
    _attempts = Expando<DateTime>();
    _offer = null;
    _lastCheck = null;
    _retry = null;
    failure = null;
    if (_saved) unawaited(_api.cancel().catchError((_) {}));
  }

  Future<T?> _request<T>(
    int units,
    Future<T> Function() call, {
    bool Function()? current,
  }) async {
    if (!available || units < 1 || current?.call() == false) return null;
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
    bool valid() => rev == _revision && enabled && current?.call() != false;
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
        if (failure != 'invalid') {
          _retry = _d.now.add(Duration(seconds: restricted ? 900 : 60));
        }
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
    bool Function()? current,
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
          current: current,
        ) ??
        const [];
  }

  Future<List<double?>> matrix(
    LatLng from,
    List<LatLng> targets, {
    bool Function()? current,
  }) async =>
      await _request(
        targets.length,
        () => _api.matrix(from, targets, preferences: _d.routePreferences),
        current: current,
      ) ??
      List.filled(targets.length, null);

  Expando<RouteTraffic> _data = Expando<RouteTraffic>();
  Expando<DateTime> _attempts = Expando<DateTime>();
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
  bool get blockageBeyondSignal {
    final signal = _d.approach;
    if (signal == null || signal.usesIndicator) return false;
    final line = _along + signal.meters;
    return active?.sections.any(
      (s) => s.level == 2 && s.start <= line + 40 && s.end >= line + 25,
    ) ?? false;
  }

  /// Use an unadjusted local route profile, never a city congestion estimate
  /// or a trip-wide mean in place of a local comparison section.
  double? get referenceKmh {
    final route = _d.route;
    if (route == null ||
        !route.hasSegmentTimes ||
        _d.progress?.offRoute != false) {
      return null;
    }
    final a = math.max(0.0, _along - 40);
    final b = math.min(route.totalMeters, _along + 40);
    final first = route.secondsAt(a), last = route.secondsAt(b);
    if (first == null || last == null || last <= first || b - a < 35) {
      return null;
    }
    return (b - a) * 3.6 / (last - first);
  }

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

  ({LatLng center, DateTime at, List<Object?> lines})? _city;
  Future<List<Object?>> _observations(LatLng origin) async {
    if (!useCity) return const [];
    final old = _city;
    if (old != null &&
        _d.now.difference(old.at).abs() < const Duration(seconds: 25) &&
        CameraIndex.distance(origin, old.center) < 300) {
      return old.lines;
    }
    final rev = _revision;
    try {
      final lines =
          await _device
              .invokeListMethod<Object?>('roadFlow', {
                'lat': (origin.latitude * 1000).round() / 1000,
                'lon': (origin.longitude * 1000).round() / 1000,
              })
              .timeout(const Duration(milliseconds: 1700)) ??
          const <Object?>[];
      if (!useCity || rev != _revision || _d._disposed) return const [];
      _city = (center: origin, at: _d.now, lines: lines);
      return lines;
    } catch (_) {
      return const [];
    }
  }

  /// Do not replace ordinary direct routing with an alternatives search
  /// where we have neither observations nor a route preference to evaluate.
  Future<bool> compareOnStart(LatLng origin) async =>
      available ||
      avoidTunnels ||
      sideOfRoad ||
      pickup ||
      useCity && (await _observations(origin)).isNotEmpty;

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
    bool Function()? current,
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
        current?.call() != false &&
        (!live ||
            _d.readyForRoute &&
                _d.route == routes.first &&
                _d.progress?.offRoute == false);
    if (!valid()) return;
    if (available && traffic) {
      final direct = stops.length == 1;
      for (final route in routes) {
        _attempts[route] = at;
      }
      // Central European coverage includes Germany and its neighbours.
      // Outside this area do not risk losing traffic to an unsupported
      // reference-route request. The independent trip costs still work.
      final eco =
          direct &&
          !live &&
          origin.latitude >= 45 &&
          origin.latitude <= 56 &&
          origin.longitude >= -4 &&
          origin.longitude <= 19;
      final results = await compute(
        [origin, ...stops.map((s) => s.point)],
        details: true,
        alternatives: direct,
        eco: eco,
        tolls: !live,
        current: valid,
      );
      if (!valid()) return;
      var constrained = 0;
      for (final route in routes) {
        final offset = route == routes.first ? start : 0.0;
        RouteTraffic? matched = await matchOptions(route, results, at, offset);
        if (!valid()) return;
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
            current: valid,
          );
          if (!valid()) return;
          matched = await matchOptions(route, shaped, at, offset);
          if (!valid()) return;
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
        final lines = await _observations(origin);
        if (!valid()) return;
        if (lines.isNotEmpty) {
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

  void rank(List<DriveRoute> routes, {LatLng? goal}) {
    if (routes.length < 2) return;
    final heading = _d._routeCourse;
    double penalty(DriveRoute route) {
      var seconds = 0.0;
      if (goal != null &&
          sideOfRoad &&
          goal.latitude >= 53.3 &&
          goal.latitude <= 53.8 &&
          goal.longitude >= 9.6 &&
          goal.longitude <= 10.4 &&
          arrivalSide(route, goal) == 'links') {
        seconds += 120;
      }
      if (goal != null && pickup) {
        seconds += CameraIndex.distance(goal, route.points.last).clamp(0, 120);
      }
      if (heading != null &&
          _d.readyForRoute &&
          _d.here != null &&
          CameraIndex.distance(_d.here!, route.points.first) < 30 &&
          route.totalMeters > 30) {
        final at = route.points.first, to = route.positionAt(25);
        final course =
            math.atan2(
              (to.longitude - at.longitude) * math.cos(at.latitudeInRad),
              to.latitude - at.latitude,
            ) *
            180 /
            math.pi;
        if (math.cos((course - heading) * math.pi / 180) < -.4) seconds += 90;
      }
      return seconds;
    }

    final previous = List.of(routes);
    if (!avoidTunnels &&
        !sideOfRoad &&
        !pickup &&
        heading == null &&
        !routes.any(
          (r) => info(r) != null || _d.reports.etaRange(r, _d.now) != null,
        )) {
      return;
    }
    final times = {for (final r in routes) r: estimate(r) + penalty(r)};
    routes.sort((a, b) {
      if (avoidTunnels) {
        int score(DriveRoute r) => hasTunnel(r)
            ? 2
            : info(r)?.google == null
            ? 1
            : 0;
        final priority = score(a).compareTo(score(b));
        if (priority != 0) return priority;
      }
      final byTime = _d.routePreferences.shortest
          ? a.totalMeters.compareTo(b.totalMeters)
          : times[a]!.compareTo(times[b]!);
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
  bool _arrived = false;
  void arrived() {
    _arrived = true;
    _offer = null;
  }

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
    _arrived = false;
    _observed = _d.route;
    _firstMiss = _missFix = null;
    _misses = 0;
    _offer = null;
    _lastCheck =
        info(_observed)?.at ??
        (_observed == null ? null : _attempts[_observed!]);
    _lastOfferCheck = null;
    if (!same) _dismissed = null;
    if (!same && _observed != null) {
      final data = info(_observed);
      if (data != null) _d.reports.departureTraffic(data);
    }
    if (!same && _observed != null && _d.viaPoints.isEmpty) {
      final data = info(_observed);
      if (data?.google != null && data!.start == 0) {
        _d.reports.googleBaseline(data.seconds);
      }
    }
  }

  void lostFix() {
    _misses = 0;
    _firstMiss = _missFix = null;
    _offer = null;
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
        _d.approachingRoad ||
        progress.atDestination ||
        _d.accuracy > 20 ||
        _d.accuracy <= 0) {
      _firstMiss = null;
      _misses = 0;
      return;
    }
    if (route != _observed) started(true);
    if (_arrived) return;
    if (progress.offRoute) {
      _offer = null;
      if (fix == null || _d._routeCourse == null || _d.kmh < 7) {
        lostFix();
        return;
      }
      if (_missFix == fix) return;
      if (_missFix != null &&
          (fix.isBefore(_missFix!) ||
              fix.difference(_missFix!) > const Duration(seconds: 3))) {
        lostFix();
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
        unawaited(_d.rerouteStops(fromCar: !_d.visible && _d.projecting));
      }
      return;
    }
    _firstMiss = null;
    _misses = 0;
    if (useCity && _d.estimatedPosition == null) {
      refreshStreets(route);
    }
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
        !_arrived &&
        !_d.working &&
        _d.readyForRoute &&
        _d.route == current &&
        _d.visitedStops == visited &&
        _d.progress?.offRoute == false &&
        _d.now.difference(at) < const Duration(seconds: 40);
    try {
      await check(
        origin,
        stops,
        [current],
        start: start,
        live: true,
        current: valid,
      );
      if (!valid()) return;
      final row = info(current);
      if (row != null && !row.at.isBefore(at)) _d.reports.departureTraffic(row);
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
      final options = await _d.services.tripChoices(
        origin,
        stops,
        current: valid,
      );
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
      await check(origin, stops, choices, current: valid);
      if (!valid()) return;
      rank(choices, goal: stops.last.point);
      for (final route in choices) {
        final choice = info(route);
        if (choice == null ||
            choice.source != row.source ||
            avoidTunnels && hasTunnel(route) ||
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
