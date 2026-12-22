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
  int _revision = 0;
  int _session = 0;
  int? _publishing;

  bool get attached => _timer != null;
  bool get _fresh => !drive.demo && drive.located && drive._freshFix(drive.now);
  bool get _google => drive._googleGuidance || drive._guidance != null;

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
    _session++;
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

  static Place? _destination(Object? data) {
    if (data case {'name': String name, 'lat': num lat, 'lon': num lon}) {
      if (name.trim().isNotEmpty && lat.abs() <= 90 && lon.abs() <= 180) {
        return Place(name.trim(), LatLng(lat.toDouble(), lon.toDouble()));
      }
    }
    return null;
  }

  Future<List<Map<String, Object>>> _search(Object? query) async {
    if (!attached ||
        drive.demo ||
        _google ||
        query is! String ||
        query.trim().isEmpty) {
      return const [];
    }
    final session = _session;
    try {
      final places = await drive.services.search(
        query.trim(),
        _fresh ? drive.here : null,
      );
      if (_session != session || drive.demo || _google) return const [];
      return places.take(5).map(_place).toList();
    } catch (_) {
      // Never send a URI, query or location from an HTTP error to the host.
      return const [];
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'attach':
        _attach();
        return null;
      case 'detach':
        _detach();
        return null;
      case 'cancelRequest':
        // The centre screen may close while the cluster is still attached.
        if (attached && drive._routingFromCar) {
          drive._cancelRequest();
          drive._emit();
          refresh();
        }
        return null;
      case 'search':
        return _search(call.arguments);
      case 'route':
      case 'reroute':
      case 'stop':
        if (!attached) return 'Android Auto ist nicht verbunden.';
        if (drive.demo) return 'Hamburg-Beispiel auf dem Handy beenden.';
        if (_google) return 'Google-Navigation auf dem Handy beenden.';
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
        final result = await drive._navigate(goal, fromCar: true);
        if (attached && session == _session) refresh();
        return result;
      default:
        throw MissingPluginException();
    }
  }

  String get _status {
    if (drive.demo) return 'Hamburg-Beispiel auf dem Handy beenden';
    if (_google) return 'Google-Navigation auf dem Handy';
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
    final located = fresh || (!drive.demo && drive.located && drive.parked);
    final google = _google;
    final goal = drive.destination;
    final progress = drive.progress;
    final road = <String, Object>{};
    if (located && !google) {
      // Stationary devices may report less often. Keep the map visible for
      // Drive's seven-second fix window, but expire live markers and turns.
      final parkedOnly = !fresh;
      if (_parkedOnly != parkedOnly) _scene.reset();
      _parkedOnly = parkedOnly;
      final changes = _scene.frame(drive, null);
      if (changes != null) road.addAll(changes);
      final pins = road['pins'];
      if (parkedOnly && pins is List) {
        road['pins'] = [
          for (final p in pins)
            if (p[0] == 'car' || p[0] == 'goal') p,
        ];
      }
      if (road.containsKey('path') && drive.route != null) {
        road['steps'] = drive.route!.projectionSteps;
        road['distance'] = drive.route!.totalMeters;
      }
    } else {
      // Do not feed even a Google-derived bearing or simulated position into
      // the independent map. The next valid fix must restore a full scene.
      _scene.reset();
      road['path'] = Float64List(0);
      road['pins'] = const [];
    }
    return {
      'road': road,
      'panel': fresh ? drive.panel : const <String, Object>{},
      'located': located,
      'fresh': fresh && !google,
      'activeRoute': !google && !drive.demo && goal != null,
      'routeId': drive._routeId,
      'status': _status,
      'demo': drive.demo,
      'google': google,
      'working': drive.working && !drive.demo && !google,
      'routingFromCar': drive._routingFromCar,
      if (fresh && !google && goal != null && progress != null)
        'nav': {
          ..._place(goal),
          'offRoute': progress.offRoute,
          'remaining': progress.meters,
          'turn': progress.turnMeters,
          'remainingSeconds': ?progress.remainingSeconds,
          'turnSeconds': ?progress.turnSeconds,
          'cue': progress.instruction,
          'street': progress.street,
          'type': progress.type,
          'modifier': progress.modifier,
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
