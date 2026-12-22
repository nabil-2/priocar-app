import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import 'approach_motion.dart';
import 'auto_panel.dart';
import 'cameras.dart';
import 'camera_feed.dart';
import 'lanes.dart';
import 'offline_access.dart';
import 'forecast.dart';
import 'google_messages.dart';
import 'green_chime.dart';
import 'green_wave.dart';
import 'phone_estimate.dart';
import 'paint_catalog.dart';
import 'places.dart';
import 'reports.dart';
import 'road_scene.dart';
import 'route.dart';
import 'route_coast.dart';
import 'fuel.dart';
import 'route_eta.dart';
import 'signals.dart';

export 'paint_catalog.dart';

part 'garage.dart';
part 'brake_lights.dart';
part 'vehicle_paints.dart';
part 'projection.dart';
part 'vehicle_assist.dart';

// Simulated stop on the eastbound carriageway of Willy-Brandt-Straße.
const hamburg = LatLng(53.547504, 9.987369);
const _device = MethodChannel('priocar/device');
LaneCatalog _decodeLanes(String text) => LaneCatalog.fromJson(jsonDecode(text));

class Drive extends ChangeNotifier {
  Drive({CameraFeed? feed, RouteService? services, PlaceLibrary? places})
    : places = places ?? PlaceLibrary(),
      _feed = feed ?? CameraFeed(),
      services = services ?? RouteService(offline: OfflineAccess()) {
    this.places.addListener(_emit);
    reports = TripReports(
      followUp: (stream) => hamburgHistory(_client, stream),
      clock: () => now,
    );
  }
  final CameraFeed _feed;
  CameraMode? _source;
  bool get warnings => _source != null;
  CameraMode get cameraMode => _source ?? CameraMode.offline;
  bool get supportsDirect => _feed.endpoint == 'native';
  bool get _useOriginal => _source == CameraMode.direct;
  bool get hasDirectData => _useOriginal && located && _feed.fresh(here!, now);

  void _selectSource(bool enabled, CameraMode? mode) {
    // An unavailable saved source should never turn on another one.
    _source = enabled && (mode != CameraMode.direct || supportsDirect)
        ? mode
        : null;
  }

  String get signalStatus => !live
      ? 'Ampelanzeige ausgeschaltet'
      : catalogFailed
      ? 'Ampeldaten fehlen'
      : catalog == null
      ? 'Ampelkatalog wird geladen …'
      : !hasLocalSignal
      ? 'Keine Live-Ampeln in der Nähe'
      : heading == null
      ? 'Warte auf Fahrtrichtung'
      : 'Keine eindeutige Ampel voraus';

  String get sourceStatus {
    if (_useOriginal) {
      if (!located) return 'Blitzer.de · Warte auf GPS';
      if (hasDirectData) return _feed.status;
      if (_feed.busy) return 'Blitzer.de · Abruf …';
      if (_feed.failed) return _feed.status;
      return 'Blitzer.de · Warte auf Aktualisierung';
    }
    return camerasFailed ? 'Offline-Daten fehlen' : 'Nur Offline-Karte';
  }

  String cameraSource(Camera camera) => switch (camera.origin) {
    CameraOrigin.direct => 'Blitzer.de',
    CameraOrigin.offline =>
      parked && !demo && route == null ? 'Umkreis · OSM' : 'OSM',
  };

  final RouteService services;
  bool _changedRouting = false;
  RoutePreferences get routePreferences => services.preferences;

  void setRoutePreferences(RoutePreferences next) {
    if (working || _disposed) return;
    _changedRouting = true;
    services.preferences = next;
    _prefs?.setInt('routeOptions.v1', next.bits);
    _emit();
  }

  final PlaceLibrary places;
  late final Garage garage = Garage._(this);
  late final TripReports reports;

  void _reportFix() {
    if (_disposed || !_active || demo) return;
    if (!_canMatch ||
        !_speedKnown ||
        _unsafeStop ||
        approach?.usesIndicator == true) {
      reports.interrupt();
      return;
    }
    final at = now;
    final motion = approachState;
    final arrival = kmh <= cap ? motion.arrival : null;
    final phone = visible && approach != null && current != null;
    final previous = reports.current;
    reports.observe(
      at,
      approach: approach,
      history: current,
      kmh: kmh,
      accuracy: accuracy,
      cap: cap,
      live: live,
      progress: progress,
      here: here,
      phone: phone,
      auto: (tripActive || projecting) && !motion.queued,
      stopGo: motion.queued,
      phoneChange: phone ? phoneEstimate.transition : null,
      arrival: arrival == null
          ? null
          : at.add(Duration(milliseconds: (arrival.seconds * 1000).round())),
    );
    if (previous != null && previous.arrived) {
      _vehicle.arrived();
      if (garage.available || garage.projectedAvailable) garage._trip();
    }
  }

  bool _sdkTrip = false;
  void sdkStarted(double? seconds, {Place? goal}) {
    if (_disposed || demo || !_googleGuidance) return;
    _sdkTrip = true;
    if (goal != null) _vehicle.started(goal);
    reports.start(now, live: live, googleSeconds: seconds);
  }

  void sdkEnded({bool arrived = false}) {
    if (!_sdkTrip || _disposed) return;
    _sdkTrip = false;
    if (arrived) _vehicle.arrived();
    reports.finish(now, arrived: arrived);
  }

  late final _projection = _Projection(this);
  final _client = http.Client();
  SharedPreferences? _prefs;
  final _chime = GreenChime();
  bool _chimeChosen = false;
  bool greenChime = false;
  void setGreenChime(bool enabled) {
    _chimeChosen = true;
    greenChime = enabled;
    _prefs?.setBool('greenChime', enabled);
    _emit();
  }

  bool _sourceChosen = false, _liveChosen = false, _capChosen = false;
  StreamSubscription<Position>? _gps;
  StreamSubscription<ServiceStatus>? _status;
  Timer? _timer, _panelTimer;
  bool _visible = true, _startingTrip = false, _publishing = false;
  int _tripRequest = 0, _googleRequest = 0;
  bool get projecting => _projection.attached;
  bool get tripActive => _panelTimer != null;
  bool get visible => _visible;
  static const _google = MethodChannel('priocar/google');
  bool googleEnabled = false, googleSaved = false, googleBusy = false;
  String? googleIssue;

  // A local route and the Hamburg simulation always stay on the local map.
  bool offlineMode = false;
  bool get googleMap =>
      googleEnabled &&
      !demo &&
      destination == null &&
      (!offlineMode || _googleGuidance);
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
    final request = ++_googleRequest;
    _emit();
    try {
      final status = await _google.invokeMapMethod<String, dynamic>(
        action,
        key == null ? null : {'key': key.trim()},
      );
      if (_disposed || request != _googleRequest) return;
      googleSaved = status?['saved'] == true;
      googleEnabled = googleSaved && status?['enabled'] == true;
      googleIssue = googleMessage(status?['error'] as String?);
    } catch (_) {
      if (_disposed || request != _googleRequest) return;
      googleEnabled = false;
      googleIssue = action == 'status' ? null : googleMessage('unavailable');
    } finally {
      if (request == _googleRequest) {
        googleBusy = false;
        _emit();
      }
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
  final _streets = <LatLng, String>{};
  DateTime? _fix, _checked;
  int _epoch = 0, _routes = 0, _signals = 0, _warnings = 0;
  int _routeId = 0;
  bool _routingFromCar = false;
  bool _active = true, _disposed = false, _requesting = false;
  bool _retryGps = false;
  int _pollFailures = 0;
  bool _polling = false, _gettingStreet = false;

  bool demo = false, working = false, live = true;
  bool signalError = false, catalogFailed = false, camerasFailed = false;
  int cap = 30;
  LatLng? here;
  double? heading;
  double _locationKmh = 0, accuracy = 0;
  bool _locationSpeedKnown = false;
  bool _reverse = false;
  void dismissResume() {
    _vehicle.hasJourney = false;
    unawaited(places.unfinished(null));
  }

  bool get reversing => _reverse && !demo;
  late final _vehicle = _VehicleAssist(this);
  double? get vehicleRangeMeters => _vehicle.range;
  bool? get vehicleElectric =>
      vehicleRangeMeters == null ? null : _vehicle.electric;
  int get openDoors => garage.car
      ? _vehicle.visibleDoors & garage.vehicle.doorMask
      : _vehicle.visibleDoors;
  String? get maneuverToRepeat => _vehicle.prompt;
  RouteEstimate? get estimatedPosition => _vehicle.estimate;
  Place? get resumeGoal =>
      !demo && destination == null && !_googleGuidance && !_sdkTrip && !working
      ? places.unfinishedDestination
      : null;
  bool get fuelWarning =>
      progress?.offRoute == false &&
      !demo &&
      !reversing &&
      _canMatch &&
      (route?.stationMeters == null ||
          route!.totalMeters - progress!.meters >
              route!.stationMeters! + 100) &&
      needsFuelStop(vehicleRangeMeters, progress!.meters);
  bool? vehicleNight;
  ({double kmh, DateTime at})? _vehicleReading;
  ({int mask, DateTime at})? _lamps;
  Timer? _vehicleDeadline, _lampDeadline;
  static const _vehicleLifetime = Duration(milliseconds: 2200);

  // Vehicle speed cannot advance the route cursor or prolong a GPS fix.
  // A separate short-lived marker can be drawn during a verified GPS gap.
  double? get _vehicleKmh {
    final reading = _vehicleReading;
    if (reading == null || demo || !_active || _fix == null) return null;
    final at = now;
    final age = at.difference(reading.at);
    if (age.isNegative || age >= _vehicleLifetime || !_freshFix(at)) {
      return null;
    }
    return reading.kmh;
  }

  double get kmh => _vehicleKmh ?? _locationKmh;
  set kmh(double value) => _locationKmh = value;
  bool get usingVehicleSpeed => _vehicleKmh != null;
  bool get speedKnown => _speedKnown;
  bool get _speedKnown =>
      usingVehicleSpeed ||
      (_locationSpeedKnown && !demo && _fix != null && _freshFix(now));
  // A stuck zero from a vehicle adapter must not open the parked UI or
  // authorize a green reminder while accurate GPS shows clear movement.
  bool get _unsafeStop =>
      !demo &&
      (_reverse || (_locationSpeedKnown && _locationKmh >= 6 && kmh < 4));

  void _clearVehicleSpeed() {
    _vehicleDeadline?.cancel();
    _vehicleDeadline = null;
    _vehicleReading = null;
  }

  void _clearVehicleFeed() {
    _brakeLights.reset();
    _clearVehicleSpeed();
    _lampDeadline?.cancel();
    _lampDeadline = null;
    _lamps = null;
  }

  late final _brakeLights = _BrakeLights(() {
    if (!_disposed && garage.car) notifyListeners();
  });

  void _sampleBrakeLights({double gpsError = 0}) {
    if (!garage._reliable || _unsafeStop) {
      _brakeLights.reset();
      return;
    }
    final vehicle = usingVehicleSpeed;
    _brakeLights.sample(
      vehicle ? _vehicleReading!.at : _fix!,
      kmh / 3.6,
      vehicle ? 0 : gpsError,
      vehicle,
      now,
    );
  }

  /// Visual only. Low bits are left, right, brake and dipped headlights.
  /// Bit 16 distinguishes a measured switch-off from no vehicle signal.
  /// Indicators do not choose a lane or arm a reminder.
  int get vehicleLights {
    final lamps = _lamps;
    final at = now;
    if (demo || !_active || _googleGuidance || !_freshFix(at)) return 0;
    var mask = 0;
    if (lamps != null) {
      final age = at.difference(lamps.at);
      if (!age.isNegative && age < _vehicleLifetime) mask = lamps.mask;
    }
    // A real brake switch is authoritative, including a reported off.
    // Without one, leave bit 16 clear to preserve automatic night lighting.
    if (mask & 16 != 0 || !garage._reliable || _unsafeStop) return mask;
    return _brakeLights.lit(at, usingVehicleSpeed) ? mask | 4 : mask;
  }

  void _receiveVehicleLights(Object? raw) {
    if (demo || !_active) return;
    final previous = _lamps;
    final at = now;
    _lampDeadline?.cancel();
    if (raw is int && raw > 0 && raw <= 31) {
      _lamps = (mask: raw, at: at);
      _lampDeadline = Timer(
        _vehicleLifetime,
        () => _receiveVehicleLights(null),
      );
      if (previous != null &&
          previous.mask == raw &&
          !at.isBefore(previous.at) &&
          at.difference(previous.at) < _vehicleLifetime) {
        return;
      }
    } else {
      _lamps = null;
      _lampDeadline = null;
      if (previous == null) return;
    }
    if (garage.car && _fix != null) notifyListeners();
  }

  void _receiveVehicleSpeed(Object? raw) {
    if (demo || !_active) return;
    final previous = _vehicleReading;
    final at = now;
    _clearVehicleSpeed();
    if (raw is num && raw.isFinite && raw >= 0 && raw * 3.6 <= 350) {
      final speed = raw.toDouble() * 3.6;
      _vehicleReading = (kmh: speed, at: at);
      _sampleBrakeLights();
      _vehicleDeadline = Timer(
        _vehicleLifetime,
        () => _receiveVehicleSpeed(null),
      );
      if (previous != null &&
          previous.kmh == speed &&
          !at.isBefore(previous.at) &&
          at.difference(previous.at) < _vehicleLifetime) {
        return;
      }
    } else if (previous == null) {
      return;
    } else {
      _brakeLights.reset();
    }
    if (_fix == null || !_freshFix(at)) return;
    // Speed changes can interrupt a stop or steady approach between fixes.
    // Only the GPS listener may accumulate new motion or report samples.
    motion.checkSpeed(_speedKnown && !_unsafeStop ? kmh : null);
    _emit();
  }

  Future<void> _vehicleReady() async {
    try {
      await _device.invokeMethod<void>('vehicleReady');
    } on MissingPluginException {
      // Older hosts have location only.
    } on PlatformException {
      // Optional host telemetry may be unavailable.
    }
  }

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
    _brakeLights.reset();
    if (active) garage.dismiss();
    if (!active) sdkEnded();
    if (!active && _guidance != null) guidancePath(null);
    _projection.refresh();
  }

  void guidancePath(Float64List? coords) {
    if (_disposed || !_googleGuidance && coords != null) return;
    if (_sdkTrip && _guidance != null && coords == null) {
      reports.start(now, live: live, reroute: true);
    }
    _guidance = googleMap ? DriveRoute.fromGuidance(coords) : null;
    if (_guidance == null && route == null) progress = null;
    _match();
  }

  RouteProgress? progress;
  RouteEta? get eta {
    final active = route;
    if (!_canMatch || active == null) return null;
    final trip = reports.current;
    final at = now;
    final factors =
        trip == null || !identical(trip.route, active) || demo || trip.detour
        ? null
        : reports.etaRange(active, trip.departure ?? trip.started);
    final lane = approach?.lane;
    final normal =
        factors != null && lane != null && current != null && !_unstable
        ? reports.usualWait(lane, at)
        : null;
    double? wait;
    if (normal != null) {
      final state = approachState;
      final arrival = state.arrival;
      if (arrival?.status == ArrivalStatus.fits) {
        wait = 0;
      } else if (arrival?.status == ArrivalStatus.stop) {
        wait = arrival?.waitSeconds?.toDouble();
      } else if (!state.queued &&
          state.stoppedSince != null &&
          (approach?.meters ?? 250) <= 40 &&
          current?.last.phase == Phase.red) {
        final h = current;
        if (h != null) {
          final change = forecast(h, at, correction: _correction)?.transition;
          wait = change?.difference(at).inMilliseconds.toDouble();
          if (wait != null) wait /= 1000;
        }
      }
    }
    return RouteEta.estimate(
      progress,
      factors: factors,
      normalWait: normal,
      expectedWait: wait,
      lineMeters: approach?.meters,
    );
  }

  Approach? approach;
  History? history;
  List<Camera> nearby = const [];
  CameraHit? warning;

  DateTime get now => DateTime.now().toUtc();
  bool get located {
    if (demo) return true;
    if (here == null || _fix == null || accuracy > 35) return false;
    final age = now.difference(_fix!);
    return age >= const Duration(seconds: -1) &&
        age < const Duration(seconds: 7);
  }

  bool get parked => demo || (!_unsafeStop && (!located || kmh < 4));
  bool get stoppedForComparison => visible && _stationaryFix;
  bool get readyForComparison =>
      visible && readyForRoute && accuracy > 0 && accuracy <= 12;
  bool get _stationaryFix =>
      !demo &&
      located &&
      _freshFix(now) &&
      !_unsafeStop &&
      _speedKnown &&
      kmh >= 0 &&
      kmh <= 1.5 &&
      accuracy > 0 &&
      accuracy <= 12;
  String get street {
    final cam = warning?.camera;
    if (cam == null) return '';
    if (cam.street.trim().isNotEmpty) return cam.street;
    return _streets[cam.point] ?? 'Straße unbekannt';
  }

  History? get current =>
      live && _canMatch && history?.fresh(now) == true ? history : null;

  // The phone can still show the last position and measured speed while
  // waiting for GPS. Don't refresh live services against that old position.
  bool get _canMatch => located && (_fix == null || _freshFix(now));

  bool _freshFix(DateTime at) =>
      demo ||
      (_fix != null &&
          at.difference(_fix!) >= const Duration(seconds: -1) &&
          at.difference(_fix!) <= const Duration(milliseconds: 2200));

  late final _wave = WaveMonitor(
    (stream) => hamburgHistory(_client, stream),
    _emit,
  );
  void _updateWave() {
    final path = progress;
    final primary = approach;
    final standard = route;
    final catalog = _catalog;
    if (!_visible ||
        !live ||
        standard == null ||
        path == null ||
        path.offRoute ||
        catalog == null ||
        primary == null ||
        primary.meters < 50 ||
        kmh < 15 ||
        kmh > cap ||
        !approachState.steady ||
        _correction != null ||
        _unstable ||
        current?.estimate(now) == null) {
      _wave.reset();
      return;
    }
    _wave.update(
      now,
      standard,
      primary,
      catalog.alongRoute(path.remaining, limit: 500),
    );
  }

  Duration? get _correction {
    final lane = approach?.lane;
    if (demo || lane == null) return null;
    return reports.correction(lane, current, now);
  }

  bool get _unstable {
    final lane = approach?.lane;
    return !demo && lane != null && reports.unstable(lane, current, now);
  }

  final motion = ApproachMotion();
  ApproachState get approachState => motion.read(
    approach: approach,
    now: now,
    history: current,
    correction: _correction,
    unstable: _unstable,
  );

  PhoneEstimate get phoneEstimate {
    final at = now;
    final band = speed;
    final state = approachState;
    final wave =
        band != null &&
            state.steady &&
            _visible &&
            route != null &&
            !_unstable &&
            _correction == null
        ? _wave.band(
            at,
            band,
            accuracy,
            kmh,
            cap,
            exclude: (lane, sample) =>
                reports.unstable(lane, sample, at) ||
                reports.correction(lane, sample, at) != null,
          )
        : null;
    return estimateForPhone(
      history: current,
      now: at,
      meters: approach?.meters ?? 0,
      accuracy: accuracy,
      kmh: kmh,
      cap: cap,
      freshFix: located && _freshFix(at),
      band: wave?.band ?? band,
      lightCount: wave?.count ?? 1,
      correction: _correction,
      unstable: _unstable,
      motion: state,
      unavailable: signalError
          ? 'Keine Live-Daten'
          : history == null
          ? 'Abruf läuft'
          : 'Daten zu alt',
    );
  }

  SpeedBand? get speed {
    if (approachState.queued || _unstable || _correction != null) return null;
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
    if (_disposed) return;
    _vehicle.checkPrompt();
    garage._sync();
    _chime.update(
      enabled:
          greenChime &&
          _active &&
          live &&
          _stationaryFix &&
          approach?.usesIndicator != true,
      motion: greenChime ? approachState : const ApproachState(),
      history: current,
      now: now,
    );
    notifyListeners();
  }

  Future<void> start() async {
    if (_disposed || _timer != null) return;
    _projection.start();
    _device.setMethodCallHandler((call) async {
      if (_disposed) return;
      switch (call.method) {
        case 'tripStopped':
          stopTrip(native: true);
        case 'vehicleIndicators':
        case 'vehicleYaw':
        case 'vehicleLinked':
        case 'vehicleRange':
        case 'vehicleElectric':
        case 'vehicleDoors':
          _vehicle.receive(call.method, call.arguments);
        case 'vehicleSpeedHandoff':
          _brakeLights.reset();
          _clearVehicleSpeed();
          _receiveVehicleSpeed(call.arguments);
        case 'vehicleSpeed':
          _receiveVehicleSpeed(call.arguments);
        case 'vehicleLampState':
          final mask = call.arguments;
          _receiveVehicleLights(
            mask is int && mask >= 0 && mask <= 15 ? mask | 16 : null,
          );
        case 'vehicleLights':
          final mask = call.arguments;
          _receiveVehicleLights(mask is int && mask <= 15 ? mask : null);
        case 'vehicleNight':
          final night = call.arguments;
          if (night != null && night is! bool) return;
          if (night == vehicleNight) return;
          vehicleNight = night as bool?;
          notifyListeners();
        case 'vehicleReverse':
          final reverse = call.arguments;
          if (reverse is! bool) return;
          if (reverse == _reverse) return;
          _reverse = reverse;
          _brakeLights.reset();
          if (demo || !_active) return;
          _vehicle.interruption();
          approach = null;
          _resetHistory();
          _clearWarnings(suspend: true);
          if (!reverse && _canMatch) {
            _match();
          } else {
            _emit();
          }
      }
    });
    unawaited(_vehicleReady());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_active) return;
      if (!located) {
        if (_fix != null) _loseFix('GPS-Signal fehlt');
        return;
      }
      _refresh();
      _reportFix();
      _emit();
    });
    final local = services.offline;
    if (local is OfflineAccess) {
      local.watch((active) {
        if (!_disposed && offlineMode != active) {
          offlineMode = active;
          _emit();
        }
      });
    }
    unawaited(configureGoogle('status'));
    unawaited(_loadLights());
    try {
      _prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      garage._restore(_prefs!);
      if (_changedRouting) {
        _prefs!.setInt('routeOptions.v1', routePreferences.bits);
      } else {
        services.preferences = RoutePreferences.restore(
          _prefs!.get('routeOptions.v1'),
        );
      }
      // The settings screen can already be visible during cold startup.
      // A late preference read must never undo a fresh opt-out.
      if (_sourceChosen) {
        _persistSource();
      } else {
        final stored = _prefs!.get('cameraMode');
        final enabled = _prefs!.get('warnings') == true;
        final mode = switch (stored) {
          'offline' => CameraMode.offline,
          'direct' => CameraMode.direct,
          _ => null,
        };
        _selectSource(enabled, mode);
        // A retired source or a legacy toggle alone grants no permission.
        if ((stored != null && mode == null) || (enabled && !warnings)) {
          _persistSource();
        }
      }
      if (_chimeChosen) {
        _prefs!.setBool('greenChime', greenChime);
      } else {
        greenChime = _prefs!.getBool('greenChime') ?? false;
      }
      if (_liveChosen) {
        _prefs!.setBool('lights', live);
      } else {
        live = _prefs!.getBool('lights') ?? true;
      }
      if (_capChosen) {
        _prefs!.setInt('cap', cap);
      } else {
        cap = _prefs!.getInt('cap') ?? 30;
      }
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
    _liveChosen = true;
    live = enabled;
    _prefs?.setBool('lights', enabled);
    if (!enabled) {
      reports.interrupt();
      approach = null;
      hasLocalSignal = false;
      _resetHistory();
    }
    _match();
  }

  void setCap(int value) {
    _capChosen = true;
    cap = value;
    _prefs?.setInt('cap', value);
    _emit();
  }

  void _persistSource() {
    // Clear consent before replacing an invalid source with the default.
    if (!warnings) _prefs?.setBool('warnings', false);
    _prefs?.setString('cameraMode', cameraMode.name);
    if (warnings) _prefs?.setBool('warnings', true);
  }

  void setWarnings(bool enabled, {CameraMode mode = CameraMode.offline}) {
    _sourceChosen = true;
    _selectSource(enabled, mode);
    _persistSource();
    _clearWarnings();
    if (warnings && !_useOriginal && _index == null) unawaited(_loadCameras());
    _match();
  }

  void _clearWarnings({bool suspend = false}) {
    _warnings++;
    _gettingStreet = false;
    if (suspend) {
      _feed.suspend();
    } else {
      _feed.clear();
    }
    nearby = const [];
    warning = null;
    _streets.clear();
  }

  void _resetHistory() {
    _wave.reset();
    motion.reset();
    _signals++;
    _pollFailures = 0;
    _checked = null;
    _polling = false;
    history = null;
    signalError = false;
  }

  void _loseFix(String reason) {
    _brakeLights.reset();
    _vehicle.interruption();
    reports.interrupt();
    _fix = null;
    heading = null;
    _lastMoving = null;
    _lastHeadingAt = null;
    location = reason;
    approach = null;
    hasLocalSignal = false;
    progress = null;
    _clearWarnings(suspend: true);
    _resetHistory();
    _emit();
  }

  void _stopGps() {
    motion.reset();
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
    final valid = !demo && !reversing && located && _freshFix(time);
    final data = autoPanel(
      live ? current : null,
      time,
      meters: approach?.meters,
      accuracy: accuracy,
      kmh: kmh,
      cap: cap,
      freshFix: valid,
      motion: approachState,
      correction: _correction,
      unstable: _unstable,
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
    final request = ++_tripRequest;
    bool cancelled() =>
        _disposed || !_visible || demo || request != _tripRequest;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return false;
      var permission = await Geolocator.checkPermission();
      if (cancelled()) return false;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (cancelled() ||
          (permission != LocationPermission.always &&
              permission != LocationPermission.whileInUse)) {
        return false;
      }
      final accuracy = await Geolocator.getLocationAccuracy();
      if (cancelled()) return false;
      if (accuracy == LocationAccuracyStatus.reduced) {
        needsSettings = true;
        _loseFix('Genauen Standort in Einstellungen erlauben');
        return false;
      }
      if (await _device.invokeMethod<bool>('startTrip') != true) return false;
      if (cancelled()) {
        await _stopNativeTrip();
        return false;
      }
      _panelTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => unawaited(_publish()),
      );
      unawaited(_publish());
      if (route == null) garage._trip(firstFix: true);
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
    _tripRequest++;
    if (!tripActive) return;
    _panelTimer?.cancel();
    _panelTimer = null;
    if (!native) unawaited(_stopNativeTrip());
    if (!_disposed && route == null && !_sdkTrip) {
      reports.finish(now);
      garage._trip();
    }
    if (!_visible) active(false);
    _emit();
  }

  Future<void> _stopNativeTrip() async {
    try {
      await _device.invokeMethod<void>('stopTrip');
    } on PlatformException {
      // The service can already have been stopped by the notification.
    } on MissingPluginException {
      // The activity detached first.
    }
  }

  Future<bool> playCard(bool play) async {
    if (!tripActive) return false;
    try {
      return await _device.invokeMethod<bool>('playPanel', play) == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  void active(bool active) {
    final changed = _visible != active;
    _visible = active;
    if (!active) _wave.reset();
    _syncActivity(retry: active);
    // Suspend just the phone map while projection continues. On return
    // clear any pins left behind if GPS was lost in the background.
    if (changed && _active) _emit();
  }

  /// Unlike a pause, removing the Activity stops Geolocator's native location
  /// client and destroys Google's view. The cached engine can outlive both.
  void phoneDetached() {
    if (_disposed) return;
    // The old activity's permission/terms dialog may never reply.
    _googleRequest++;
    googleBusy = false;
    googleEnabled = false;
    sdkEnded();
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
      _vehicle.disconnectMotion();
      _clearVehicleFeed();
      _stopGps();
      _loseFix('Standort wird ermittelt');
    } else if (demo) {
      heading = 104.28;
      _match();
    } else {
      unawaited(_vehicleReady());
      startGps();
    }
  }

  void example() {
    _vehicle.disconnectMotion();
    reports.finish(now);
    stopTrip();
    _clearVehicleFeed();
    _stopGps();
    _loseFix('Beispiel in Hamburg');
    stopRoute();
    demo = true;
    _projection.refresh();
    here = hamburg;
    heading = 104.28;
    accuracy = 3;
    kmh = 30;
    garage._trip();
    _match();
  }

  Future<void> startGps({bool ask = false}) async {
    if (_disposed) return;
    if (_requesting) {
      _retryGps = true;
      return;
    }
    if (demo) {
      demo = false;
      here = null;
      stopRoute();
      _loseFix('Standort aktivieren');
    }
    _stopGps();
    final epoch = _epoch;
    bool cancelled() => _disposed || demo || !_active || epoch != _epoch;
    _requesting = true;
    needsService = false;
    needsSettings = false;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (cancelled()) return;
        needsService = true;
        _loseFix('Standortdienst ausgeschaltet');
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (cancelled()) return;
      if (ask && permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (cancelled()) return;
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
      final precision = await Geolocator.getLocationAccuracy();
      if (cancelled()) return;
      if (precision == LocationAccuracyStatus.reduced) {
        needsSettings = true;
        _loseFix('Genauen Standort in Einstellungen erlauben');
        return;
      }
      _loseFix('GPS-Signal wird gesucht');
      unawaited(_awake(true));
      DateTime? latest;
      void lost() {
        if (cancelled()) return;
        _stopGps();
        _loseFix('GPS nicht verfügbar');
      }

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
              if (cancelled()) return;
              final time = now;
              final age = time.difference(p.timestamp);
              final previous = latest;
              if (age > const Duration(seconds: 6) ||
                  age < const Duration(seconds: -1) ||
                  previous != null &&
                      p.timestamp.isBefore(previous) &&
                      !previous.isAfter(time.add(const Duration(seconds: 1)))) {
                return;
              }
              latest = p.timestamp;
              if (!p.latitude.isFinite ||
                  !p.longitude.isFinite ||
                  p.latitude.abs() > 90 ||
                  p.longitude.abs() > 180 ||
                  p.latitude == 0 && p.longitude == 0 ||
                  !p.accuracy.isFinite ||
                  p.accuracy > 35 ||
                  p.accuracy <= 0) {
                _loseFix('Genauer Standort erforderlich');
                needsSettings = true;
                return;
              }
              needsSettings = false;
              _fix = p.timestamp;
              here = LatLng(p.latitude, p.longitude);
              final speed = p.speed * 3.6;
              _locationSpeedKnown =
                  p.hasSpeed &&
                  speed.isFinite &&
                  speed >= 0 &&
                  p.speedAccuracy.isFinite &&
                  p.speedAccuracy >= 0 &&
                  p.speedAccuracy <= 2;
              kmh = p.hasSpeed && speed.isFinite && speed > 0 ? speed : 0;
              final measured =
                  _vehicleKmh != null ||
                  (p.hasSpeed && speed.isFinite && speed >= 0);
              heading =
                  p.hasHeading &&
                      measured &&
                      kmh >= 6 &&
                      p.heading >= 0 &&
                      p.heading <= 360 &&
                      p.headingAccuracy >= 0 &&
                      p.headingAccuracy <= 35
                  ? p.heading % 360
                  : null;
              accuracy = p.accuracy;
              _sampleBrakeLights(gpsError: p.speedAccuracy);
              // A stationary GPS fix has no new bearing. Reuse an approach
              // only near the last matched point, on the same route.
              if (heading != null) {
                _lastMoving = here;
                _lastHeadingAt = _fix;
                _lastMovingRoute = route;
                _lastHeading = heading;
              } else if (live &&
                  approach != null &&
                  measured &&
                  kmh < 6 &&
                  accuracy <= 12 &&
                  _lastHeadingAt != null &&
                  identical(route, _lastMovingRoute) &&
                  _lastMoving != null &&
                  !now.isBefore(_lastHeadingAt!) &&
                  now.difference(_lastHeadingAt!).inSeconds < 100 &&
                  CameraIndex.distance(_lastMoving!, here!) < 7) {
                heading = _lastHeading;
              }
              location = 'GPS';
              _match(fix: p);
              _reportFix();
            },
            onError: (_) => lost(),
            onDone: lost,
          );
    } catch (_) {
      if (!cancelled()) _loseFix('Standort nicht verfügbar');
    } finally {
      _requesting = false;
      final retry = _retryGps && !_disposed && _active && !demo && _gps == null;
      _retryGps = false;
      if (retry) unawaited(startGps());
      _emit();
    }
  }

  void _match({Position? fix}) {
    if (_canMatch && _active && !reversing) {
      progress = (route ?? (googleMap ? _guidance : null))?.progress(here!);
      final path = progress?.offRoute == false ? progress!.remaining : null;
      final next =
          live &&
              heading != null &&
              accuracy <= 18 &&
              progress?.offRoute != true
          ? _catalog?.match(
              here!,
              heading!,
              route: path,
              indicators: _vehicle.indicator,
            )
          : null;
      if (approach?.lane.stream != next?.lane.stream) _resetHistory();
      approach = next;
      // Commit motion and the lane together before either UI sees this fix.
      if (fix != null) {
        _vehicle.fix(fix);
        motion.update(
          approach: next,
          fix: fix.timestamp,
          now: now,
          kmh: kmh,
          accuracy: accuracy,
          hasSpeed: _speedKnown && !_unsafeStop,
          vehicleSpeed: _vehicleKmh != null,
          speedAccuracy: fix.speedAccuracy,
          history: current,
          correction: _correction,
          unstable: _unstable,
        );
      }
      hasLocalSignal =
          live && (next != null || _catalog?.hasLocalSignal(here!) == true);
      _updateWave();
      if (warnings) {
        _updateNearby();
      }
      _refresh();
    }
    _emit();
  }

  void _refresh() {
    if (!located || !_active || reversing) return;
    if (!_canMatch && (approach != null || history != null)) {
      approach = null;
      _resetHistory();
    }
    if (!_canMatch) {
      if (warning != null ||
          nearby.isNotEmpty ||
          _useOriginal && (_feed.busy || _feed.fresh(here!, now))) {
        _clearWarnings(suspend: true);
      }
      return;
    }
    if (live &&
        approach != null &&
        !_polling &&
        (_checked == null ||
            now.isBefore(_checked!) ||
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
      _updateWave();
      _reportFix();
    } catch (_) {
      if (token != _signals) return;
      _pollFailures++;
      _wave.reset();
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
    // Keep host telemetry local. This opt-in request has always carried the
    // speed reported with the location fix.
    await _feed.poll(
      here!,
      now,
      kmh: _locationKmh,
      heading: heading,
      clock: () => now,
    );
    if (_disposed ||
        !_active ||
        !_canMatch ||
        token != _warnings ||
        !_useOriginal) {
      return;
    }
    _updateNearby();
    _emit();
  }

  void _matchWarnings() {
    final path = progress?.offRoute == false ? progress!.remaining : null;
    warning = CameraIndex.ahead(nearby, here!, heading, route: path);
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
    if (_disposed || token != _warnings) return;
    _gettingStreet = false;
    if (_streets.length >= 100) _streets.clear();
    _streets[point] = name == null || name.isEmpty ? 'Straße unbekannt' : name;
    _emit();
  }

  /// Only accepted routes count. A failed storage write must not interrupt GPS.
  void remember(Place goal) {
    if (!_disposed && !demo) unawaited(places.record(goal));
  }

  Future<String?> reviewRange(
    Place goal, {
    required bool countStart,
    required Future<DriveRoute?> Function(LatLng, DriveRoute) review,
  }) => _navigate(goal, fromCar: false, countStart: countStart, review: review);

  Future<String?> navigate(Place goal) => _navigate(goal, fromCar: false);

  /// Switching providers for an already counted journey.
  Future<String?> continueRoute(Place goal) =>
      _navigate(goal, fromCar: false, countStart: false);

  /// Discard just a pending handset selection. A committed route and any
  /// replacement currently being calculated by the car remain untouched.
  void cancelPhoneRequest() {
    if (_disposed || !working || _routingFromCar) return;
    _cancelRequest();
    _emit();
  }

  void _cancelRequest() {
    _routes++;
    _routingFromCar = false;
    working = false;
  }

  bool get readyForRoute => _active && !_disposed && !reversing && _canMatch;

  bool get canCompare =>
      readyForRoute && visible && !_googleGuidance && !googleMap && !working;

  Future<History> comparisonSignal(int stream) {
    if (!live || !canCompare) throw const RouteException('Abfrage beendet.');
    final sample = current;
    if (sample != null && approach?.lane.stream == stream) {
      return Future.value(sample);
    }
    return hamburgHistory(_client, stream);
  }

  /// Use exactly the geometry the user inspected. Never replace their
  /// selection with the router's first result by requesting it a second time.
  Future<String?> takeAlternative(
    Place goal,
    DriveRoute choice,
    LatLng origin, {
    required bool countStart,
  }) async {
    if (!canCompare || CameraIndex.distance(origin, here!) > 35) {
      return 'Standort oder Navigation geändert. Routen erneut vergleichen.';
    }
    return _navigate(
      goal,
      fromCar: false,
      countStart: countStart,
      chosen: choice,
    );
  }

  Future<String?> _navigate(
    Place goal, {
    required bool fromCar,
    bool countStart = true,
    DriveRoute? chosen,
    Future<DriveRoute?> Function(LatLng, DriveRoute)? review,
  }) async {
    if (!readyForRoute) {
      return 'Zuerst Standort aktivieren';
    }
    if (_googleGuidance) return 'Google-Navigation zuerst beenden.';
    final token = ++_routes;
    _routingFromCar = fromCar;
    working = true;
    _emit();
    try {
      final origin = here!;
      var result = chosen ?? await services.directions(origin, goal.point);
      if (token != _routes || _disposed) return null;
      if (reversing) return 'Navigation beim Rückwärtsfahren pausiert.';
      if (chosen == null &&
          !demo &&
          (destination == null || !PlaceLibrary.same(goal, destination!)) &&
          needsFuelStop(vehicleRangeMeters, result.totalMeters) &&
          (fromCar || review != null && visible)) {
        final reviewed = fromCar
            ? await _projection.lowRange(origin, goal, result, token)
            : await review!(origin, result);
        if (token != _routes || _disposed || reviewed == null) return null;
        if (!readyForRoute || CameraIndex.distance(origin, here!) > 35) {
          return 'Standort geändert. Route erneut berechnen.';
        }
        result = reviewed;
      }
      // Commit the new geometry and its destination together. Never pair an
      // old progress cursor with the new route after a GPS interruption.
      progress = null;
      final previous = destination;
      destination = goal;
      route = result;
      _vehicle.interruption();
      _vehicle.started(goal);
      reports.start(
        now,
        route: result,
        live: live,
        demo: demo,
        reroute: previous != null && PlaceLibrary.same(previous, goal),
      );
      _routeId++;
      if (previous == null || !PlaceLibrary.same(previous, goal)) {
        garage._trip();
      }
      _match();
      if (countStart &&
          (previous == null || !PlaceLibrary.same(previous, goal))) {
        remember(goal);
      }
      return null;
    } on RouteException catch (e) {
      return token == _routes && !_disposed ? e.message : null;
    } catch (_) {
      return token == _routes && !_disposed ? 'Route nicht verfügbar' : null;
    } finally {
      if (token == _routes) {
        _routingFromCar = false;
        working = false;
        _emit();
      }
    }
  }

  /// An external navigator chooses its own path. Drop stale directions even
  /// when that app has taken the foreground before the intent returned.
  void externalTripStarted() {
    if (_disposed || demo || !tripActive) return;
    if (destination != null || working) stopRoute();
    reports.start(now, live: live);
  }

  void stopRoute() {
    _vehicle.interruption();
    if (!_disposed && route != null && !demo) _vehicle.arrived();
    if (!_disposed && route != null) {
      if (!(reports.last?.arrived == true &&
          identical(reports.last?.route, route))) {
        garage._trip();
      }
      reports.finish(now);
    }
    _cancelRequest();
    destination = null;
    progress = null;
    if (route != null) _routeId++;
    route = null;
    _match();
  }

  @override
  void dispose() {
    _disposed = true;
    _vehicle.dispose();
    _clearVehicleFeed();
    garage._cancel();
    _wave.reset();
    _projection.dispose();
    _device.setMethodCallHandler(null);
    stopTrip();
    _timer?.cancel();
    _stopGps();
    _status?.cancel();
    final local = services.offline;
    if (local is OfflineAccess) local.close();
    services.dispose();
    reports.dispose();
    places.dispose();
    _feed.clear();
    _client.close();
    super.dispose();
  }
}
