import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import 'cameras.dart';
import 'lanes.dart';
import 'route.dart';
import 'signals.dart';

const hamburg = LatLng(53.5475256, 9.9873799);
const _device = MethodChannel('priocar/device');
LaneCatalog _decodeLanes(String text) => LaneCatalog.fromJson(jsonDecode(text));

class Drive extends ChangeNotifier {
  final services = RouteService();
  final _client = http.Client();
  SharedPreferences? _prefs;
  StreamSubscription<Position>? _gps;
  StreamSubscription<ServiceStatus>? _status;
  Timer? _timer;
  LaneCatalog? _catalog;
  CameraIndex? _index;
  Camera? _dash;
  final _streets = <LatLng, String>{};
  DateTime? _fix, _checked, _queried;
  int _epoch = 0, _routes = 0, _signals = 0, _warnings = 0;
  bool _active = true, _disposed = false, _requesting = false;
  bool _polling = false, _reading = false, _gettingStreet = false;

  bool demo = false, warnings = false, working = false, live = true;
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
  SpeedBand? get speed {
    final window = current?.estimate(now);
    if (window == null ||
        approach == null ||
        (!demo && now.difference(_fix!).inMilliseconds.abs() > 2200)) {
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
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_active) return;
      if (!located) {
        if (_fix != null) _loseFix('GPS-Signal fehlt');
        return;
      }
      _refresh();
      _emit();
    });
    unawaited(_loadLights());
    try {
      _prefs = await SharedPreferences.getInstance();
      warnings = _prefs!.getBool('warnings') ?? false;
      live = _prefs!.getBool('lights') ?? true;
      cap = _prefs!.getInt('cap') ?? 30;
    } catch (_) {
      /* Preferences are optional. */
    }
    if (_disposed) return;
    if (warnings) unawaited(_loadCameras());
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

  void setWarnings(bool enabled) {
    warnings = enabled;
    _prefs?.setBool('warnings', enabled);
    _clearWarnings();
    if (enabled) unawaited(_loadCameras());
    _match();
  }

  void _clearWarnings() {
    _warnings++;
    _dash = null;
    _queried = null;
    dashAvailable = false;
    nearby = const [];
    warning = null;
    _streets.clear();
  }

  void _resetHistory() {
    _signals++;
    _checked = null;
    _polling = false;
    history = null;
    signalError = false;
  }

  void _loseFix(String reason) {
    _fix = null;
    heading = null;
    location = reason;
    approach = null;
    progress = null;
    _clearWarnings();
    _resetHistory();
    _emit();
  }

  void _stopGps() {
    _epoch++;
    _gps?.cancel();
    _gps = null;
    _device.invokeMethod<void>('awake', false);
  }

  void active(bool active) {
    if (_active == active) return;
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
    _stopGps();
    _loseFix('Beispiel in Hamburg');
    stopRoute();
    demo = true;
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
      _device.invokeMethod<void>('awake', true);
      _gps =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              forceLocationManager: true,
              accuracy: LocationAccuracy.bestForNavigation,
              intervalDuration: const Duration(seconds: 1),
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
      progress = route?.progress(here!);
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
      if (warnings) {
        nearby = _index?.nearby(here!) ?? const [];
        _matchWarnings();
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
            now.difference(_checked!).inSeconds >= (signalError ? 12 : 4))) {
      unawaited(_poll(approach!.lane.stream));
    }
    if (warnings &&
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
      history = sample;
      signalError = false;
    } catch (_) {
      if (token != _signals) return;
      history = null;
      signalError = true;
    } finally {
      if (token == _signals) {
        _polling = false;
        _emit();
      }
    }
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
    if (token != _warnings || _disposed || !located) return;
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
      dash: _dash,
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
    _timer?.cancel();
    _stopGps();
    _status?.cancel();
    services.dispose();
    _client.close();
    super.dispose();
  }
}
