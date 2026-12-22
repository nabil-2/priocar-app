import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import 'auto_panel.dart';
import 'cameras.dart';
import 'camera_feed.dart';
import 'lanes.dart';
import 'google_messages.dart';
import 'phone_estimate.dart';
import 'road_scene.dart';
import 'route.dart';
import 'signals.dart';

part 'projection.dart';

const hamburg = LatLng(53.5475256, 9.9873799);
const _device = MethodChannel('priocar/device');
LaneCatalog _decodeLanes(String text) => LaneCatalog.fromJson(jsonDecode(text));

class Drive extends ChangeNotifier {
  Drive({CameraFeed? feed, RouteService? services})
    : _feed = feed ?? CameraFeed(),
      services = services ?? RouteService();
  final CameraFeed _feed;
  CameraMode? _source;
  bool get warnings => _source != null;
  CameraMode get cameraMode => _source ?? CameraMode.offline;
  bool get supportsDirect => _feed.endpoint == 'native';
  bool get _useOriginal => _source == CameraMode.direct;
  bool get _useDash => _source == CameraMode.dash;
  bool get hasDirectData => _useOriginal && located && _feed.fresh(here!, now);

  void _selectSource(bool enabled, CameraMode mode) {
    // An unavailable saved source should never turn on another one.
    _source = enabled && (mode != CameraMode.direct || supportsDirect)
        ? mode
        : null;
  }

  String get sourceStatus {
    if (_useOriginal) {
      if (!located) return 'Blitzer.de · Warte auf GPS';
      if (hasDirectData) return _feed.status;
      if (_feed.busy) return 'Blitzer.de · Abruf …';
      if (_feed.failed) return _feed.status;
      return 'Blitzer.de · Warte auf Aktualisierung';
    }
    if (_useDash) {
      return dashAvailable
          ? 'Dash erreichbar'
          : 'Dash nicht erreichbar · Offline-Karte';
    }
    return camerasFailed ? 'Offline-Daten fehlen' : 'Nur Offline-Karte';
  }

  String cameraSource(Camera camera) => switch (camera.origin) {
    CameraOrigin.dash => 'Blitzer.de Dash',
    CameraOrigin.direct => 'Blitzer.de',
    CameraOrigin.offline =>
      parked && !demo && route == null ? 'Umkreis · OSM' : 'OSM',
  };

  final RouteService services;
  late final _projection = _Projection(this);
  final _client = http.Client();
  SharedPreferences? _prefs;
  StreamSubscription<Position>? _gps;
  StreamSubscription<ServiceStatus>? _status;
  Timer? _timer, _panelTimer;
  bool _visible = true, _startingTrip = false, _publishing = false;
  bool get projecting => _projection.attached;
  bool get tripActive => _panelTimer != null;
  bool get visible => _visible;
  static const _google = MethodChannel('priocar/google');
  bool googleEnabled = false, googleSaved = false, googleBusy = false;
  String? googleIssue;

  // A local route and the Hamburg simulation always stay on the local map.
  bool get googleMap => googleEnabled && !demo && destination == null;
  bool get useGoogleRoute => googleMap && !googleBusy;

  Future<void> protectKey(bool visible) async {
    try {
      await _google.invokeMethod<void>('secure', visible);
    } on PlatformException {
      // The input itself is always obscured.
    } on MissingPluginException {
      // No native window in widget tests.
    }
  }

  Future<void> configureGoogle(String action, {String? key}) async {
    if (_disposed ||
        googleBusy ||
        (action != 'status' && (destination != null || working))) {
      return;
    }
    googleBusy = true;
    _emit();
    try {
      final status = await _google.invokeMapMethod<String, dynamic>(
        action,
        key == null ? null : {'key': key.trim()},
      );
      if (_disposed) return;
      googleSaved = status?['saved'] == true;
      googleEnabled = googleSaved && status?['enabled'] == true;
      googleIssue = googleMessage(status?['error'] as String?);
    } catch (_) {
      googleEnabled = false;
      googleIssue = action == 'status' ? null : googleMessage('unavailable');
    } finally {
      googleBusy = false;
      _emit();
    }
  }

  LatLng? _lastMoving;
  DateTime? _lastHeadingAt;
  double? _lastHeading;
  DriveRoute? _lastMovingRoute;
  LaneCatalog? _catalog;
  LaneCatalog? get catalog => _catalog;
  bool hasLocalSignal = false;
  CameraIndex? _index;
  Camera? _dash;
  final _streets = <LatLng, String>{};
  DateTime? _fix, _checked, _queried;
  int _epoch = 0, _routes = 0, _signals = 0, _warnings = 0;
  bool _active = true, _disposed = false, _requesting = false;
  int _pollFailures = 0;
  bool _polling = false, _reading = false, _gettingStreet = false;

  bool demo = false, working = false, live = true;
  bool signalError = false,
      dashAvailable = false,
      catalogFailed = false,
      camerasFailed = false;
  int cap = 30;
  LatLng? here;
  double? heading;
  double kmh = 0, accuracy = 0;
  String location = 'Standort aktivieren';
  bool needsSettings = false, needsService = false;
  Place? destination;
  DriveRoute? route;
  DriveRoute? _guidance;
  bool _googleGuidance = false;

  // A missing Google polyline can also mean that the SDK is rerouting.
  // Keep the car map isolated for the entire native guidance session.
  void setGoogleGuidance(bool active) {
    if (_disposed || _googleGuidance == active) return;
    _googleGuidance = active;
    if (!active && _guidance != null) guidancePath(null);
    _projection.refresh();
  }

  void guidancePath(Float64List? coords) {
    if (_disposed) return;
    _guidance = googleMap ? DriveRoute.fromGuidance(coords) : null;
    _match();
  }

  RouteProgress? progress;
  Approach? approach;
  History? history;
  List<Camera> nearby = const [];
  CameraHit? warning;

  DateTime get now => DateTime.now().toUtc();
  bool get located =>
      demo ||
      here != null &&
          _fix != null &&
          now.difference(_fix!).inSeconds.abs() < 7 &&
          accuracy <= 35;
  bool get parked => demo || !located || kmh < 4;
  String get street {
    final cam = warning?.camera;
    if (cam == null) return '';
    if (cam.street.trim().isNotEmpty) return cam.street;
    return _streets[cam.point] ?? 'Straße unbekannt';
  }

  History? get current =>
      located && history?.fresh(now) == true ? history : null;

  bool _freshFix(DateTime at) =>
      demo ||
      (_fix != null && at.difference(_fix!).inMilliseconds.abs() <= 2200);

  PhoneEstimate get phoneEstimate {
    final at = now;
    return estimateForPhone(
      history: current,
      now: at,
      meters: approach?.meters ?? 0,
      accuracy: accuracy,
      kmh: kmh,
      cap: cap,
      freshFix: located && _freshFix(at),
      band: speed,
      unavailable: signalError
          ? 'Keine Live-Daten'
          : history == null
          ? 'Abruf läuft'
          : 'Daten zu alt',
    );
  }

  SpeedBand? get speed {
    final window = current?.estimate(now);
    if (window == null || approach == null || !_freshFix(now)) {
      return null;
    }
    return window.band(
      now,
      meters: approach!.meters,
      accuracy: accuracy + 3,
      kmh: kmh,
      cap: cap,
    );
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    if (_disposed || _timer != null) return;
    _projection.start();
    _device.setMethodCallHandler((call) async {
      if (call.method == 'tripStopped' && !_disposed) stopTrip(native: true);
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_active) return;
      if (!located) {
        if (_fix != null) _loseFix('GPS-Signal fehlt');
        return;
      }
      _refresh();
      _emit();
    });
    unawaited(configureGoogle('status'));
    unawaited(_loadLights());
    try {
      _prefs = await SharedPreferences.getInstance();
      // A legacy toggle alone never authorizes a provider or another app.
      final mode = switch (_prefs!.getString('cameraMode')) {
        'direct' => CameraMode.direct,
        'dash' => CameraMode.dash,
        _ => CameraMode.offline,
      };
      _selectSource(_prefs!.getBool('warnings') ?? false, mode);
      live = _prefs!.getBool('lights') ?? true;
      cap = _prefs!.getInt('cap') ?? 30;
    } catch (_) {
      /* Preferences are optional. */
    }
    if (_disposed) return;
    if (warnings && !_useOriginal) unawaited(_loadCameras());
    _status = Geolocator.getServiceStatusStream().listen((s) {
      if (!_active || demo) return;
      if (s == ServiceStatus.enabled) {
        startGps();
      } else {
        _stopGps();
        needsService = true;
        _loseFix('Standortdienst ausgeschaltet');
      }
    }, onError: (_) {});
    if (_active && !demo) await startGps();
  }

  Future<void> _loadLights() async {
    try {
      _catalog = await compute(
        _decodeLanes,
        await rootBundle.loadString('assets/drive/hamburg.json'),
      );
    } catch (_) {
      catalogFailed = true;
    }
    if (!_disposed) _match();
  }

  Future<void> _loadCameras() async {
    if (_index == null) {
      try {
        final data = await Future.wait(
          [
            'cameras',
            'streets',
          ].map((name) => rootBundle.loadString('assets/drive/$name.json')),
        );
        _index = await compute(CameraIndex.decode, data);
      } catch (_) {
        camerasFailed = true;
      }
    }
    if (!_disposed) _match();
  }

  void setLive(bool enabled) {
    live = enabled;
    _prefs?.setBool('lights', enabled);
    _match();
  }

  void setCap(int value) {
    cap = value;
    _prefs?.setInt('cap', value);
    _emit();
  }

  void setWarnings(bool enabled, {CameraMode mode = CameraMode.offline}) {
    _selectSource(enabled, mode);
    _prefs?.setString('cameraMode', cameraMode.name);
    _prefs?.setBool('warnings', warnings);
    _clearWarnings();
    if (warnings && !_useOriginal && _index == null) unawaited(_loadCameras());
    _match();
  }

  void _clearWarnings({bool suspend = false}) {
    _warnings++;
    if (suspend) {
      _feed.suspend();
    } else {
      _feed.clear();
    }
    _dash = null;
    _queried = null;
    dashAvailable = false;
    nearby = const [];
    warning = null;
    _streets.clear();
  }

  void _resetHistory() {
    _signals++;
    _pollFailures = 0;
    _checked = null;
    _polling = false;
    history = null;
    signalError = false;
  }

  void _loseFix(String reason) {
    _fix = null;
    heading = null;
    _lastMoving = null;
    _lastHeadingAt = null;
    location = reason;
    approach = null;
    progress = null;
    _clearWarnings(suspend: true);
    _resetHistory();
    _emit();
  }

  void _stopGps() {
    _epoch++;
    _gps?.cancel();
    _gps = null;
    unawaited(_awake(false));
  }

  Future<void> _awake(bool value) async {
    try {
      await _device.invokeMethod<void>('awake', value);
    } on MissingPluginException {
      // Car-only startup may have no phone window.
    } on PlatformException {
      // A detached phone window does not invalidate a location fix.
    }
  }

  Map<String, Object> get panel {
    final time = now;
    final valid =
        !demo &&
        located &&
        _fix != null &&
        time.difference(_fix!).inMilliseconds.abs() <= 2200;
    final data = autoPanel(
      live ? current : null,
      time,
      meters: approach?.meters,
      accuracy: accuracy,
      kmh: kmh,
      cap: cap,
      freshFix: valid,
    );
    final hit = warning;
    if (valid &&
        warnings &&
        hit != null &&
        hit.meters.isFinite &&
        hit.meters >= 0 &&
        hit.meters <= 1800) {
      final cam = hit.camera;
      final age = cam.updated == null ? null : time.difference(cam.updated!);
      if ((cam.mobile && (age == null || age.inMinutes >= 10)) ||
          (cam.origin == CameraOrigin.dash &&
              (age == null || age.inSeconds >= 15)) ||
          (age?.isNegative ?? false)) {
        return data;
      }
      data['metres'] = hit.meters.round();
      if (street.isNotEmpty && street != 'Straße unbekannt') {
        data['street'] = street;
      }
      if (cam.direction case final direction?) data['direction'] = direction;
    }
    return data;
  }

  Future<void> _publish() async {
    if (_disposed || !tripActive || _publishing) return;
    _publishing = true;
    try {
      await _device
          .invokeMethod<void>('panel', panel)
          .timeout(const Duration(seconds: 1));
    } catch (_) {
      // The service also clears the last frame if a heartbeat is missing.
    } finally {
      _publishing = false;
    }
  }

  Future<bool> startTrip() async {
    if (tripActive || _startingTrip || !_visible || _disposed || demo) {
      return tripActive;
    }
    _startingTrip = true;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (_disposed ||
          !_visible ||
          demo ||
          (permission != LocationPermission.always &&
              permission != LocationPermission.whileInUse)) {
        return false;
      }
      if (await _device.invokeMethod<bool>('startTrip') != true) return false;
      if (_disposed) {
        await _device.invokeMethod<void>('stopTrip');
        return false;
      }
      _panelTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => unawaited(_publish()),
      );
      unawaited(_publish());
      _emit();
      if (_gps == null) unawaited(startGps());
      return true;
    } catch (_) {
      return false;
    } finally {
      _startingTrip = false;
    }
  }

  void stopTrip({bool native = false}) {
    if (!tripActive) return;
    _panelTimer?.cancel();
    _panelTimer = null;
    if (!native) unawaited(_device.invokeMethod<void>('stopTrip'));
    if (!_visible) active(false);
    _emit();
  }

  Future<bool> playCard(bool play) async {
    if (!tripActive) return false;
    return await _device.invokeMethod<bool>('playPanel', play) == true;
  }

  void active(bool active) {
    _visible = active;
    _syncActivity(retry: active);
  }

  /// Unlike a pause, removing the Activity stops Geolocator's native location
  /// client and destroys Google's view. The cached engine can outlive both.
  void phoneDetached() {
    if (_disposed) return;
    _googleGuidance = false;
    _guidance = null;
    active(false);
    if (!_active || demo || _gps == null) return;
    _loseFix('Standort wird ermittelt');
    _projection.refresh();
    unawaited(startGps());
  }

  void _syncActivity({bool retry = false}) {
    if (_disposed) return;
    final active = _visible || tripActive || _projection.attached;
    if (_active == active) {
      if (retry && active && !demo && _gps == null && _status != null) {
        unawaited(startGps());
      }
      return;
    }
    _active = active;
    if (!active) {
      _stopGps();
      _loseFix('Standort wird ermittelt');
    } else if (demo) {
      heading = 104.28;
      _match();
    } else if (!_requesting) {
      startGps();
    }
  }

  void example() {
    stopTrip();
    _stopGps();
    _loseFix('Beispiel in Hamburg');
    stopRoute();
    demo = true;
    _projection.refresh();
    here = hamburg;
    heading = 104.28;
    accuracy = 3;
    kmh = 30;
    _match();
  }

  Future<void> startGps({bool ask = false}) async {
    if (_requesting || _disposed) return;
    if (demo) {
      demo = false;
      here = null;
      stopRoute();
      _loseFix('Standort aktivieren');
    }
    _stopGps();
    _requesting = true;
    needsService = false;
    needsSettings = false;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (_disposed || demo || !_active) return;
        needsService = true;
        _loseFix('Standortdienst ausgeschaltet');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (_disposed || demo || !_active) return;
      if (ask && permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (_disposed || demo || !_active) return;
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        needsSettings = permission == LocationPermission.deniedForever;
        _loseFix(
          needsSettings
              ? 'Standort in Einstellungen erlauben'
              : 'Standort aktivieren',
        );
        return;
      }
      final epoch = ++_epoch;
      _loseFix('GPS-Signal wird gesucht');
      unawaited(_awake(true));
      _gps =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              forceLocationManager: true,
              accuracy: LocationAccuracy.bestForNavigation,
              intervalDuration: const Duration(milliseconds: 500),
              distanceFilter: 0,
            ),
          ).listen(
            (p) {
              if (_disposed || epoch != _epoch || !_active) return;
              final age = now.difference(p.timestamp).inMilliseconds;
              if (age > 6000 ||
                  age < -1000 ||
                  _fix != null && p.timestamp.isBefore(_fix!)) {
                return;
              }
              if (!p.accuracy.isFinite || p.accuracy > 35 || p.accuracy <= 0) {
                _loseFix('Genauer Standort erforderlich');
                needsSettings = true;
                return;
              }
              needsSettings = false;
              _fix = p.timestamp;
              here = LatLng(p.latitude, p.longitude);
              kmh = p.speed.isFinite && p.speed > 0 ? p.speed * 3.6 : 0;
              heading =
                  p.hasHeading &&
                      p.hasSpeed &&
                      kmh >= 6 &&
                      p.heading >= 0 &&
                      p.heading <= 360 &&
                      p.headingAccuracy <= 35
                  ? p.heading
                  : null;
              accuracy = p.accuracy;
              // A stationary GPS fix has no new bearing. Reuse an approach
              // only near the last matched point, on the same route.
              if (heading != null) {
                _lastMoving = here;
                _lastHeadingAt = _fix;
                _lastMovingRoute = route;
                _lastHeading = heading;
              } else if ((tripActive || _projection.attached) &&
                  approach != null &&
                  kmh < 6 &&
                  accuracy <= 12 &&
                  _lastHeadingAt != null &&
                  identical(route, _lastMovingRoute) &&
                  _lastMoving != null &&
                  now.difference(_lastHeadingAt!).inSeconds < 100 &&
                  CameraIndex.distance(_lastMoving!, here!) < 7) {
                heading = _lastHeading;
              }
              location = 'GPS';
              _match();
            },
            onError: (_) {
              if (epoch == _epoch) {
                _stopGps();
                _loseFix('GPS nicht verfügbar');
              }
            },
          );
    } catch (_) {
      if (!demo) _loseFix('Standort nicht verfügbar');
    } finally {
      _requesting = false;
      _emit();
    }
  }

  void _match() {
    if (located && _active) {
      progress = (route ?? (googleMap ? _guidance : null))?.progress(here!);
      final path = progress?.offRoute == false ? progress!.remaining : null;
      final next =
          live &&
              heading != null &&
              accuracy <= 18 &&
              progress?.offRoute != true
          ? _catalog?.match(here!, heading!, route: path)
          : null;
      if (approach?.lane.stream != next?.lane.stream) _resetHistory();
      approach = next;
      hasLocalSignal =
          live && (next != null || _catalog?.hasLocalSignal(here!) == true);
      if (warnings) {
        _updateNearby();
      }
      _refresh();
    }
    _emit();
  }

  void _refresh() {
    if (!located || !_active) return;
    final updated = _dash?.updated;
    if (updated != null &&
        (now.isBefore(updated) || now.difference(updated).inSeconds >= 15)) {
      _dash = null;
      _matchWarnings();
    }
    if (approach != null &&
        !_polling &&
        (_checked == null ||
            now.difference(_checked!).inSeconds >=
                (4 * _pollFailures.clamp(1, 3)))) {
      unawaited(_poll(approach!.lane.stream));
    }
    if (_useOriginal) {
      if (nearby.isNotEmpty &&
          (!_feed.fresh(here!, now) ||
              nearby.any(
                (p) =>
                    p.mobile &&
                    p.updated != null &&
                    now.difference(p.updated!).inMinutes >= 10,
              ))) {
        _updateNearby();
      }
      if (_feed.shouldPoll(here!, now)) unawaited(_fetchCameras());
    }
    if (_useDash &&
        !demo &&
        !_reading &&
        (_queried == null || now.difference(_queried!).inSeconds >= 2)) {
      unawaited(_readWarning());
    }
  }

  Future<void> _poll(int stream) async {
    final token = _signals;
    _polling = true;
    _checked = now;
    try {
      final sample = await hamburgHistory(_client, stream);
      if (token != _signals || _disposed) return;
      _pollFailures = 0;
      history = sample;
      signalError = false;
    } catch (_) {
      if (token != _signals) return;
      _pollFailures++;
      history = null;
      signalError = true;
    } finally {
      if (token == _signals) {
        _polling = false;
        _emit();
      }
    }
  }

  void _updateNearby() {
    nearby = _useOriginal
        ? _feed.nearby(here!, now)
        : _index?.nearby(here!) ?? const <Camera>[];
    _matchWarnings();
  }

  Future<void> _fetchCameras() async {
    final token = _warnings;
    await _feed.poll(here!, now, kmh: kmh, heading: heading, clock: () => now);
    if (_disposed ||
        !_active ||
        !located ||
        token != _warnings ||
        !_useOriginal) {
      return;
    }
    _updateNearby();
    _emit();
  }

  Future<void> _readWarning() async {
    final token = _warnings;
    _reading = true;
    _queried = now;
    Map<Object?, Object?>? row;
    try {
      row = await _device
          .invokeMapMethod<Object?, Object?>('camera')
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      /* No compatible provider. */
    }
    _reading = false;
    if (token != _warnings || _disposed || !located || !_useDash) return;
    dashAvailable = row != null;
    _dash = Camera.fromDash(row, now);
    _matchWarnings();
    _emit();
  }

  void _matchWarnings() {
    final path = progress?.offRoute == false ? progress!.remaining : null;
    warning = CameraIndex.ahead(
      nearby,
      here!,
      heading,
      route: path,
      dash: _useDash ? _dash : null,
    );
    if (warning == null && path == null && parked && !demo) {
      for (final point in nearby) {
        final distance = CameraIndex.distance(here!, point.point);
        if (distance < (warning?.meters ?? 1800)) {
          warning = CameraHit(point, distance);
        }
      }
    }
    final camera = warning?.camera;
    if (camera != null &&
        camera.origin != CameraOrigin.direct &&
        camera.street.isEmpty &&
        !_gettingStreet &&
        !_streets.containsKey(camera.point)) {
      unawaited(_street(camera.point));
    }
  }

  Future<void> _street(LatLng point) async {
    _gettingStreet = true;
    final token = _warnings;
    String? name;
    try {
      name = await _device
          .invokeMethod<String>('street', {
            'lat': point.latitude,
            'lon': point.longitude,
          })
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      /* Geocoder is optional. */
    }
    _gettingStreet = false;
    if (_disposed || token != _warnings) return;
    if (_streets.length >= 100) _streets.clear();
    _streets[point] = name == null || name.isEmpty ? 'Straße unbekannt' : name;
    _emit();
  }

  Future<String?> navigate(Place goal) async {
    if (!located) return 'Zuerst Standort aktivieren';
    final token = ++_routes;
    working = true;
    _emit();
    try {
      final result = await services.directions(here!, goal.point);
      if (token != _routes || _disposed) return null;
      destination = goal;
      route = result;
      _match();
      return null;
    } on RouteException catch (e) {
      return e.message;
    } catch (_) {
      return 'Route nicht verfügbar';
    } finally {
      if (token == _routes) {
        working = false;
        _emit();
      }
    }
  }

  void stopRoute() {
    _routes++;
    working = false;
    destination = null;
    progress = null;
    route = null;
    _match();
  }

  @override
  void dispose() {
    _disposed = true;
    _projection.dispose();
    _device.setMethodCallHandler(null);
    stopTrip();
    _timer?.cancel();
    _stopGps();
    _status?.cancel();
    services.dispose();
    _feed.clear();
    _client.close();
    super.dispose();
  }
}
