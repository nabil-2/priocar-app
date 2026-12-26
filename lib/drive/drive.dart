import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:shared_preferences/shared_preferences.dart';

import 'approach_motion.dart';
import 'auto_panel.dart';
import 'cameras.dart';
import 'city_traffic.dart';
import 'bus_lanes.dart';
import 'branch_estimate.dart';
import 'camera_feed.dart';
import 'lanes.dart';
import 'motion_samples.dart';
import 'network_gaps.dart';
import 'thermal_budget.dart';
import 'offline_access.dart';
import 'forecast.dart';
import 'green_chime.dart';
import 'green_wave.dart';
import 'phone_estimate.dart';
import 'paint_catalog.dart';
import 'places.dart';
import 'reports.dart';
import 'road_scene.dart';
import 'road_crossings.dart';
import 'roadwork_feed.dart';
import 'roadwork_match.dart';
import 'route_weather.dart';
import 'live_weather.dart';
import 'odim_radar.dart' show radarCell;
import 'route.dart';
import 'route_coast.dart';
import 'route_cameras.dart';
import 'fuel.dart';
import 'route_eta.dart';
import 'routes_api.dart';
import 'traffic_match.dart';
import 'signal_monitor.dart';
import 'street_evidence.dart';
import 'signal_push.dart';
import 'signals.dart';

export 'paint_catalog.dart';

part 'garage.dart';
part 'itinerary.dart';
part 'traffic_routing.dart';
part 'traffic_status.dart';
part 'brake_lights.dart';
part 'vehicle_paints.dart';
part 'projection.dart';
part 'vehicle_assist.dart';

enum BaseMap { standard, satellite, terrain }

// Simulated stop on the eastbound carriageway of Willy-Brandt-Straße.
const hamburg = LatLng(53.547504, 9.987369);
const _device = MethodChannel('priocar/device');
LaneCatalog _decodeLanes(String text) => LaneCatalog.fromJson(jsonDecode(text));

class Drive extends ChangeNotifier with DriveWeather {
  Drive({
    CameraFeed? feed,
    RouteService? services,
    PlaceLibrary? places,
    RoutesApi routesApi = const RoutesApi(),
    RoadworkLoader? roadworkLoader,
  }) : places = places ?? PlaceLibrary(),
       _feed = feed ?? CameraFeed(),
       services = services ?? RouteService(offline: OfflineAccess()) {
    routing = TrafficRouting(this, routesApi, roadworkLoader: roadworkLoader);
    this.places.addListener(_emit);
    reports = TripReports(
      followUp: (stream) => hamburgHistory(_client, stream),
      clock: () => now,
    );
    reports.addListener(_syncMotionSamples);
    this.services.networkAttempt = networkDiary.beginRoute;
  }

  bool get weatherOnline {
    final local = services.offline;
    return !offlineMode && (local is! OfflineAccess || local.weatherOnline);
  }

  late final atmosphere = LiveWeather(
    clock: () => now,
    allowed: () {
      return !_disposed &&
          (visible || projecting) &&
          routing.useCity &&
          weatherOnline &&
          located &&
          here != null &&
          radarCell(here!) != null;
    },
    changed: _emit,
    publish: (field) {
      if (_disposed) return;
      if (field == null) {
        clearWeather();
      } else {
        useWeather(field.at, field.received.add(const Duration(minutes: 90)));
      }
    },
  );

  late final _motionFeed = MotionFeed(
    () => now,
    () {
      if (reversing || _unsafeStop) return null;
      final v = currentSpeedKmh;
      return v == null ? null : v / 3.6;
    },
    () {
      final start = reports.current?.departure;
      return start == null ? null : now.difference(start).inSeconds.toDouble();
    },
  );

  void _syncMotionSamples() {
    final trip = reports.current;
    _motionFeed.sync(
      !_disposed &&
              visible &&
              !demo &&
              reports.motionEnabled &&
              trip != null &&
              trip.departure != null
          ? trip.motion.comfort
          : null,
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
      : streetUncertain
      ? 'Fahrbahn nicht eindeutig'
      : !hasLocalSignal
      ? 'Keine Live-Ampeln in der Nähe'
      : heading == null
      ? 'Warte auf Fahrtrichtung'
      : 'Keine eindeutige Ampel voraus';

  String get sourceStatus {
    if (_useOriginal) {
      if (demo) return 'Direktabruf im Beispiel pausiert';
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
  late final TrafficRouting routing;
  bool _changedRouting = false;
  RoutePreferences get routePreferences => services.preferences;

  void setRoutePreferences(RoutePreferences next) {
    if (working || _disposed) return;
    _changedRouting = true;
    if (routePreferences.bits != next.bits) routing.reset();
    services.preferences = next;
    _prefs?.setInt('routeOptions.v1', next.bits);
    _emit();
  }

  final PlaceLibrary places;
  late final Garage garage = Garage._(this);
  late final TripReports reports;
  final thermal = ThermalBudget();
  final networkDiary = NetworkDiary();

  void _reportFix() {
    if (_disposed || !_active || demo) return;
    if (networkDiary.enabled) {
      if (_canMatch &&
          accuracy > 0 &&
          accuracy <= 18 &&
          (route != null || reports.current?.departure != null)) {
        unawaited(networkDiary.observe(here!, now));
      } else {
        networkDiary.pause();
      }
    }
    if (approachingRoad) {
      // The dotted connector has no car travel time. A replan can retain
      // an existing trip, so never integrate motion across this gap.
      reports.current?.motion.breakSeries();
      reports.interrupt();
      return;
    }
    if (!_canMatch || !_speedKnown || _unsafeStop) {
      reports.interrupt();
      return;
    }
    final at = now;
    final motion = approachState;
    final arrival = kmh <= effectiveCap ? motion.arrival : null;
    final phone = visible && approach != null && current != null;
    final previous = reports.current;
    reports.observe(
      at,
      fix: _fix,
      approach: approach,
      history: current,
      kmh: kmh,
      accuracy: accuracy,
      cap: effectiveCap,
      live: live,
      progress: progress,
      here: here,
      phone: phone,
      auto: (tripActive || projecting) && !motion.queued,
      stopGo: motion.queued,
      congested: routing.queueNearSignal,
      downstream: routing.blockageBeyondSignal,
      referenceKmh: routing.referenceKmh,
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

  late final _projection = _Projection(this);
  final _client = http.Client();
  SharedPreferences? _prefs;
  final _chime = GreenChime();
  bool _mapChosen = false;
  BaseMap _baseMap = BaseMap.standard;
  BaseMap get baseMap => _baseMap;
  bool get satellite => _baseMap == BaseMap.satellite;
  bool get terrain => _baseMap == BaseMap.terrain;
  bool get showSatellite => satellite && !offlineMode;
  bool get showTerrain => terrain && !offlineMode;
  void setBaseMap(BaseMap mode) {
    if (_disposed) return;
    _mapChosen = true;
    _baseMap = mode;
    _prefs?.setString('baseMap', mode.name);
    _emit();
  }

  static const _trafficChannel = MethodChannel('priocar/traffic');
  bool _tomTom = false;
  bool get tomTom => _tomTom;
  int _trafficRequest = 0;
  // Only the presence of the credential crosses back from the Android store.
  Future<void> trafficKey(String action, [String? value]) async {
    final request = ++_trafficRequest;
    try {
      final stored = await _trafficChannel.invokeMethod<bool>(action, value);
      if (_disposed || request != _trafficRequest || stored == null) return;
      if (_tomTom != stored) {
        _tomTom = stored;
        _trafficStatus = null;
        _emit();
      }
    } on Exception {
      if (action != 'status') rethrow;
    }
  }

  Future<String?> trafficIssue() async {
    try {
      return await _trafficChannel.invokeMethod<String>('issue');
    } on Exception {
      return null;
    }
  }

  TrafficStatus? _trafficStatus;
  TrafficStatus? get trafficStatus =>
      !showTraffic || tomTom ? null : _trafficStatus;

  String get trafficDetail => trafficDetailFor(trafficStatus);

  String trafficDetailFor(TrafficStatus? status) {
    if (offlineMode) return 'Nur online verfügbar';
    if (tomTom) return 'TomTom · je nach Abdeckung';
    if (!traffic) return 'Offene Daten · je nach Gebiet und Straße';
    return status?.detail ?? 'Verkehrsdaten werden geladen …';
  }

  void updateTrafficStatus(TrafficStatus next) {
    if (_disposed || !showTraffic || tomTom) return;
    if (next.detail == _trafficStatus?.detail &&
        next.state == _trafficStatus?.state) {
      return;
    }
    _trafficStatus = next;
    notifyListeners();
  }

  bool _trafficChosen = false;
  bool _traffic = false;
  bool get traffic => _traffic;
  bool get showTraffic => _traffic && !offlineMode;
  void setTraffic(bool enabled) {
    if (_disposed) return;
    _trafficChosen = true;
    if (_traffic != enabled) _trafficStatus = null;
    _traffic = enabled;
    _prefs?.setBool('traffic', enabled);
    _emit();
  }

  String? get layerCredit => creditsFor(null, status: trafficStatus);
  String? creditsFor(String? source, {required TrafficStatus? status}) {
    if (!showSatellite && !showTraffic && !showTerrain && source == null) {
      return null;
    }
    return [
      ?source,
      if (showSatellite) 'EOX · Copernicus · LGV HH',
      if (showTerrain) 'Mapzen',
      if (showTraffic) tomTom ? '© TomTom' : status?.key ?? 'Verkehr',
      '© OSM',
    ].join(' · ');
  }

  bool _buildingsChosen = false;
  bool _buildings3d = true;
  bool get buildings3d => _buildings3d;
  void setBuildings3d(bool enabled) {
    if (_disposed) return;
    _buildingsChosen = true;
    _buildings3d = enabled;
    _prefs?.setBool('buildings3d', enabled);
    _emit();
  }

  bool _performanceChosen = false;
  bool _performanceMode = true;
  bool get performanceMode => _performanceMode;

  void setPerformanceMode(bool enabled) {
    if (_disposed) return;
    _performanceChosen = true;
    _prefs?.setBool('performanceMode', enabled);
    if (_performanceMode == enabled) return;
    _performanceMode = enabled;
    // The location plugin applies a new interval only on subscription.
    // Leave the active route, panel and vehicle service intact.
    if (_active && !demo && _gps != null) unawaited(startGps());
    _emit();
  }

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
  int _tripRequest = 0;
  bool get projecting => _projection.attached;
  bool get tripActive => _panelTimer != null;
  bool get visible => _visible;
  @override
  bool offlineMode = false;
  Future<void> protectKey(bool visible) async {
    try {
      await _device.invokeMethod<void>('secure', visible);
    } on PlatformException {
      // The input itself is always obscured.
    } on MissingPluginException {
      // No native window in widget tests.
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
  CameraIndex? get cameraIndex => _index;
  RouteCameras? _routeCameras;
  List<Camera> get routeCameraPins => _routeCameras?.items ?? const [];

  String? get directCameraPause => demo
      ? 'Direktabruf im Beispiel pausiert'
      : reversing
      ? 'Direktabruf beim Rückwärtsfahren pausiert'
      : !readyForRoute
      ? 'Warte auf GPS für Kameras'
      : null;

  Future<RouteCameraData?> routeCameraLookup(
    List<double> bounds, {
    required bool refresh,
  }) async {
    if (_disposed ||
        !_active ||
        !_useOriginal ||
        !_canMatch ||
        demo ||
        reversing) {
      return null;
    }
    final revision = _warnings;
    final result = await _feed.routeSnapshot(
      bounds,
      here: here!,
      refresh: refresh,
      kmh: _locationKmh,
      heading: heading,
      clock: () => now,
    );
    if (_disposed || revision != _warnings || !_useOriginal || !_active) {
      return null;
    }
    return result;
  }

  final _streets = <LatLng, String>{};
  final _streetMisses = <LatLng, DateTime>{};
  DateTime? _fix;
  double? _routeCourse;
  int _epoch = 0, _routes = 0, _warnings = 0;
  final _choices = Expando<PlannedTrip>();
  int _routeId = 0;
  bool _routingFromCar = false;
  bool _active = true, _disposed = false, _requesting = false;
  bool _retryGps = false, _promptGps = false;
  Timer? _gpsRetry;
  int _gpsFailures = 0;
  bool _gettingStreet = false;

  @override
  bool demo = false;
  bool working = false, live = true;
  bool signalError = false, catalogFailed = false, camerasFailed = false;
  static const minCap = 20, maxCap = maxEstimateKmh, _defaultCap = 30;
  int cap = _defaultCap;

  late final _limits = RoadLimits(services);
  bool _onlineLimits = true, _limitsChosen = false;
  bool get onlineLimits => _onlineLimits;
  int? _limitKmh;
  int? get roadLimitKmh => _canReadLimit ? _limitKmh : null;
  int get effectiveCap => (roadLimitKmh ?? cap).clamp(1, cap);
  bool get _canReadLimit =>
      !_disposed &&
      _active &&
      !demo &&
      !reversing &&
      located &&
      _freshFix(now) &&
      estimatedPosition == null &&
      accuracy > 0 &&
      accuracy <= 16 &&
      _onlineLimits;

  void setOnlineLimits(bool enabled) {
    if (_disposed) return;
    _limitsChosen = true;
    _onlineLimits = enabled;
    _prefs?.setBool('roadLimits.v1', enabled);
    _limits.reset();
    _limitKmh = null;
    if (enabled) _updateLimits();
    _emit();
  }

  void _updateLimits() {
    if (!_canReadLimit) {
      _limitKmh = null;
      return;
    }
    final path = _matchedPath;
    final at = now;
    _limitKmh = _limits.match(here!, accuracy, heading, at);
    if (offlineMode || _prefs == null) return;
    unawaited(
      _limits.refresh(here!, path, heading, at).then((changed) {
        if (!changed || !_canReadLimit) return;
        // The receiver may have moved during a lookup. Match again at the
        // current fix and leave the old response off unrelated roads.
        _limitKmh = _limits.match(here!, accuracy, heading, now);
        _emit();
      }),
    );
  }

  @override
  LatLng? here;
  double? heading;
  double _locationKmh = 0, accuracy = 0;
  bool _locationSpeedKnown = false;
  bool _reverse = false;
  // Activating a source is a parked operation. Losing the measurement
  // after movement does not count as a stop. Turning off is always available.
  bool _cameraSetupNeedsStop = false;
  bool get canConfigureCameras => parked && !_cameraSetupNeedsStop;

  // Local lookups follow the map, never the other way round. No GPS fix
  // or request to a remote service is required to show fixed sites.
  bool get showCameraSites =>
      warnings && visible && !reversing && estimatedPosition == null;
  bool get browseMobile =>
      cameraMode == CameraMode.direct && !demo && !reversing;

  Future<CameraMapData?> cameraMapLookup(List<double> bounds) async {
    if (!supportsDirect || _disposed || !showCameraSites) {
      return null;
    }
    final mobile = browseMobile;
    final result = await _feed.mapSnapshot(
      bounds,
      includeMobile: mobile,
      clock: () => now,
    );
    if (_disposed || !showCameraSites || mobile != browseMobile) {
      return null;
    }
    return result;
  }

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
  String? get estimateStatus {
    if (demo || reversing || route == null) return null;
    final estimate = estimatedPosition;
    if (estimate != null) {
      return 'Position geschätzt · etwa ${estimate.error.ceil()} m unsicher';
    }
    if (_vehicle.portal.waiting) return 'GPS am Ausgang prüfen';
    if (!_freshFix(now) && _vehicle.portalActive) {
      return 'Ausgang unklar · GPS abwarten';
    }
    return null;
  }

  Place? get resumeGoal => !demo && destination == null && !working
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

  // Keep the last location speed for map interpolation. Live labels and
  // predictions use currentSpeedKmh, where a missing speed differs from zero.
  double get kmh => currentSpeedKmh ?? _locationKmh;
  set kmh(double value) => _locationKmh = value;
  double? get currentSpeedKmh {
    if (demo) return _locationKmh;
    if (!_locationSpeedKnown) return _vehicleKmh;
    return _active && _freshFix(now) ? _locationKmh : null;
  }

  bool get usingVehicleSpeed => !_locationSpeedKnown && _vehicleKmh != null;
  bool get speedKnown => _speedKnown;
  bool get _speedKnown => !demo && currentSpeedKmh != null;
  // Neither source's zero proves a stop when the other shows clear motion.
  // GPS movement wins over a stuck vehicle zero through the selection above.
  bool get _unsafeStop =>
      !demo &&
      (_reverse ||
          (_locationSpeedKnown && _locationKmh < 4 && (_vehicleKmh ?? 0) >= 6));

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
    if (demo || !_active || !_freshFix(at)) return 0;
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
    if (previous != null &&
        (at.isBefore(previous.at) ||
            at.difference(previous.at) >= const Duration(milliseconds: 500))) {
      _vehicle.stopEstimate();
    }
    final blocked = _cameraSetupNeedsStop;
    _clearVehicleSpeed();
    if (raw is num && raw.isFinite && raw >= 0 && raw * 3.6 <= 350) {
      final speed = raw.toDouble() * 3.6;
      if (speed >= 4) {
        _cameraSetupNeedsStop = true;
      } else if (speed <= 1.5 && !reversing && !_locationSpeedKnown) {
        _cameraSetupNeedsStop = false;
      }
      _vehicleReading = (kmh: speed, at: at);
      if (!_locationSpeedKnown) _sampleBrakeLights();
      _vehicleDeadline = Timer(
        _vehicleLifetime,
        () => _receiveVehicleSpeed(null),
      );
      if (blocked == _cameraSetupNeedsStop &&
          previous != null &&
          previous.kmh == speed &&
          !at.isBefore(previous.at) &&
          at.difference(previous.at) < _vehicleLifetime) {
        return;
      }
    } else {
      _vehicle.stopEstimate();
      if (previous == null) return;
      if (!_locationSpeedKnown) _brakeLights.reset();
    }
    if (_fix == null || !_freshFix(at)) {
      if (blocked != _cameraSetupNeedsStop) notifyListeners();
      return;
    }
    // A backup stream cannot advance, interrupt or resample good moving GPS.
    if (_locationSpeedKnown && _locationKmh >= 4) return;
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
  _StopProgress? _stops;

  Future<({DriveRoute route, List<double> arrivals})> _preferredTrip(
    LatLng from,
    List<Place> stops,
    bool traffic,
    bool Function() current,
  ) async {
    final choices = await compareRoutes(
      from,
      stops,
      current: current,
      traffic: traffic,
    );
    if (choices.isEmpty) throw const RouteException('Keine passende Route.');
    final plan = planForChoice(choices.first)!;
    return (route: plan.route, arrivals: plan.arrivals);
  }

  Future<PlannedTrip> planTrip(
    List<Place> stops, {
    LatLng? from,
    bool traffic = true,
    bool Function()? current,
  }) async {
    if ((from == null && !readyForRoute) || working) {
      throw const RouteException('Zuerst Standort aktivieren.');
    }
    final start = from ?? here!, options = routePreferences, simulated = demo;
    final points = List<Place>.unmodifiable(stops);
    final revision = routing._revision;
    bool valid() =>
        !_disposed && revision == routing._revision && current?.call() != false;
    final rank =
        routing.preferAlternatives ||
        (traffic && routing.available && points.length == 1);
    final result = rank
        ? await _preferredTrip(start, points, traffic, valid)
        : await services.itinerary(start, points, active: valid);
    if (!rank &&
        !_disposed &&
        options.bits == routePreferences.bits &&
        simulated == demo) {
      await routing.check(
        start,
        points,
        [result.route],
        traffic: traffic,
        current: valid,
      );
    }
    if (!valid() ||
        simulated != demo ||
        options.bits != routePreferences.bits) {
      throw const RouteException('Routenoptionen geändert. Bitte neu planen.');
    }
    return PlannedTrip(
      route: result.route,
      arrivals: List.unmodifiable(result.arrivals),
      stops: points,
      origin: start,
      customOrigin: from != null,
      preferences: options,
      demo: simulated,
    );
  }

  DriveRoute? route;
  RouteProgress? progress;
  LatLng? _entryOrigin;
  LatLng? get entryOrigin => _entryOrigin;
  bool get approachingRoad => _entryOrigin != null && route != null;

  // Distances on the driving line start at its first usable road. Until
  // we get there, use the same local observations as in free driving.
  List<LatLng>? get _matchedPath =>
      !approachingRoad && progress?.offRoute == false
      ? progress!.remaining
      : null;

  // The actual car route begins at the first road coordinate. Do not feed
  // a walk across a courtyard into normal navigation, match a later segment,
  // or ask for a new route every few seconds while approaching the road.
  RouteProgress? _matchRoad(LatLng actual) {
    final path = route;
    if (path == null) return null;
    final start = _entryOrigin;
    if (start != null) {
      final gap = CameraIndex.distance(path.points.first, actual);
      final original = CameraIndex.distance(path.points.first, start);
      if (gap > 12 &&
          gap <= original + 45 &&
          CameraIndex.distance(start, actual) <= original + 55 &&
          !path.passes(actual)) {
        return RouteProgress(
          remaining: path.points,
          offRoute: false,
          meters: path.totalMeters,
          remainingSeconds: path.seconds,
          instruction: 'Zum Routenstart',
          type: 'approach',
          turnMeters: gap,
          street: '',
        );
      }
      _entryOrigin = null;
    }
    return path.progress(actual, course: demo ? null : _routeCourse);
  }

  RouteEta? get eta {
    final active = route;
    if (!_canMatch || active == null) return null;
    if (routing.active case final data?) {
      final path = progress!;
      final here = active.totalMeters - path.meters;
      final seconds = data.remaining(here);
      return RouteEta.traffic(
        path,
        seconds,
        untilTurn: data.google != null || path.turnSeconds == null
            ? null
            : (seconds - data.remaining(here + path.turnMeters))
                  .clamp(0, seconds)
                  .toDouble(),
      );
    }
    final trip = reports.current;
    final at = now;
    final factors =
        trip == null || !identical(trip.route, active) || demo || trip.detour
        ? null
        : reports.etaRange(active, trip.departure ?? trip.started);
    final lane = approach?.lane, h = current;
    double? normal, wait, release;
    if (!demo &&
        reports.learning.enabled &&
        lane != null &&
        h != null &&
        !_unstable) {
      if (factors != null) normal = reports.usualWait(lane, at);
      final state = approachState;
      final arrival = state.arrival;
      if (normal != null && arrival?.status == ArrivalStatus.fits) {
        wait = 0;
      } else if (normal != null && arrival?.status == ArrivalStatus.stop) {
        wait = arrival?.waitSeconds?.toDouble();
      } else if (!state.queued &&
          state.stoppedSince != null &&
          state.fix != null &&
          h.last.phase == Phase.red) {
        final stopped = state.fix!.difference(state.stoppedSince!);
        final delay = accuracy <= 10 && stopped >= const Duration(seconds: 2)
            ? _extraWait(stopped: true)
            : null;
        final fit = forecast(h, at, correction: _correction);
        final change = fit?.transition;
        if (change != null && change.isAfter(at)) {
          final red = change.difference(at).inMilliseconds / 1000;
          if (normal != null &&
              ((approach?.meters ?? 250) <= 40 || delay != null)) {
            wait = red + (delay ?? 0);
          } else if (delay != null &&
              fit?.window != null &&
              h.estimate(at) != null) {
            // A stable clock and a measured standstill suffice even before
            // this driver has any comparable route or junction history.
            release = red + delay;
          }
        }
      }
    }
    return RouteEta.estimate(
      progress,
      factors: factors,
      normalWait: normal,
      expectedWait: wait,
      lineMeters: approach?.meters,
      stopped: release == null ? null : (route: active, seconds: release),
    );
  }

  Approach? approach;
  History? history;
  List<Camera> nearby = const [];
  CameraHit? warning;

  @override
  DateTime get now => DateTime.now().toUtc();
  @override
  bool get located {
    if (demo) return true;
    if (here == null || _fix == null || accuracy > 35) return false;
    final age = now.difference(_fix!);
    return age >= const Duration(seconds: -1) &&
        age < const Duration(seconds: 7);
  }

  bool get parked =>
      demo ||
      (!_unsafeStop &&
          (!located ||
              ((_fix == null || _locationSpeedKnown || usingVehicleSpeed) &&
                  kmh < 4)));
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

  // The phone can still show the last position while waiting for GPS.
  // Don't refresh live services against that old position.
  bool get _canMatch => located && (_fix == null || _freshFix(now));

  bool _freshFix(DateTime at) =>
      demo ||
      (_fix != null &&
          at.difference(_fix!) >= const Duration(seconds: -1) &&
          at.difference(_fix!) <= const Duration(milliseconds: 2200));

  late final _signalMonitor = SignalMonitor(
    clock: () => now,
    load: (stream) => hamburgHistory(_client, stream),
    subscribe: hamburgSignalChanges,
    onChange: _signalChanged,
    onTick: () {
      if (_acceptSignal() && performanceMode) _emit();
    },
  );

  // A fix can expire between GPS updates, including while a request is
  // in flight. The demo has a matched lane without a GPS subscription.
  bool _acceptSignal() {
    if (_disposed) return false;
    if (_active &&
        live &&
        !reversing &&
        approach != null &&
        (demo || _gps != null) &&
        _canMatch) {
      return true;
    }
    approach = null;
    _resetHistory();
    return false;
  }

  void _signalChanged(History? sample) {
    if (!_acceptSignal()) return;
    final previous = history;
    history = sample;
    signalError = sample == null;
    // A lower-end unit still processes every phase change and keeps the
    // display current on its existing GPS, one-second and panel ticks.
    // Avoid rebuilding the whole phone view for an unchanged heartbeat.
    if (!performanceMode &&
        previous != null &&
        sample != null &&
        previous.fresh(now) &&
        previous.last.when == sample.last.when &&
        previous.last.phase == sample.last.phase &&
        previous.events.length == sample.events.length) {
      return;
    }
    if (sample == null) {
      _wave.reset();
    } else {
      _updateWave();
      _reportFix();
    }
    _emit();
  }

  late final _wave = WaveMonitor(
    (stream) => hamburgHistory(_client, stream),
    _emit,
    subscribe: hamburgSignalChanges,
    clock: () => now,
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
        kmh > effectiveCap ||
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

  double? _extraWait({bool stopped = false}) {
    final a = approach;
    if (demo ||
        a == null ||
        !_speedKnown ||
        _unsafeStop ||
        current?.last.phase != Phase.red ||
        (!stopped && kmh < 12)) {
      return null;
    }
    return reports.queueEstimate(a, now, kmh: kmh, stopped: stopped)?.extra;
  }

  final motion = ApproachMotion();
  final _evidence = StreetEvidence();
  bool get streetUncertain => !demo && !_evidence.clear;
  void _confirmStreet(Position fix) {
    final currentRoute = route, point = here!, path = progress;
    final planned = path != null && !path.offRoute && !approachingRoad
        ? path.remaining.firstOrNull
        : null;
    unawaited(
      _evidence.fix(
        point: point,
        at: fix.timestamp,
        accuracy: accuracy,
        speed: (currentSpeedKmh ?? 0) / 3.6,
        heading: heading,
        planned: planned,
        lanes: live ? _catalog?.lanes ?? const [] : const [],
        changed: () {
          if (_disposed ||
              !_active ||
              !identical(currentRoute, route) ||
              demo ||
              _fix != fix.timestamp ||
              !_freshFix(now)) {
            return;
          }
          currentRoute?.setLaneUncertainty(streetUncertain);
          _match(reusePosition: true);
        },
      ),
    );
  }

  ApproachState get approachState => approach != null && routing.queueNearSignal
      ? const ApproachState(queued: true)
      : motion.read(
          approach: approach,
          now: now,
          history: current,
          correction: _correction,
          extraWait: _extraWait(),
          unstable: _unstable,
        );

  PhoneEstimate get phoneEstimate {
    final at = now;
    final band = speed;
    final state = approachState;
    final wave =
        band != null &&
            !routing.queueNearWave &&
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
            effectiveCap,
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
      kmh: _unsafeStop ? null : currentSpeedKmh,
      cap: effectiveCap,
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
    if (currentSpeedKmh == null || _unsafeStop) return null;
    if (approachState.queued ||
        routing.queueNearSignal ||
        _unstable ||
        _correction != null) {
      return null;
    }
    final window = current?.estimate(now);
    if (window == null || approach == null || !_freshFix(now)) {
      return null;
    }
    return window.band(
      now,
      meters: approach!.meters,
      accuracy: accuracy + 3,
      kmh: kmh,
      cap: effectiveCap,
    );
  }

  void _emit() {
    if (_disposed) return;
    if (offlineMode || demo || !routing.municipal) {
      atmosphere.clear();
      clearWeather();
    }
    atmosphere.tick();
    if (demo || !_active || !located) networkDiary.pause();
    _syncMotionSamples();
    _vehicle.checkPrompt();
    garage._sync();
    _chime.update(
      enabled:
          greenChime &&
          !routing.queueNearSignal &&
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
    thermal.activate(visible || projecting);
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
          if (!_locationSpeedKnown) _brakeLights.reset();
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
          if (reverse) _cameraSetupNeedsStop = true;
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
      if (!demo && !_freshFix(now)) {
        _evidence.gap();
        route?.setLaneUncertainty(true);
      }
      _refresh();
      reports.expireIdle(at: now);
      _reportFix();
      routing.tick();
      _emit();
    });
    final local = services.offline;
    if (local is OfflineAccess) {
      local.watch((active) {
        if (!_disposed && offlineMode != active) {
          offlineMode = active;
          _trafficStatus = null;
          routing.reset();
          _emit();
        } else if (!_disposed && !weatherOnline && atmosphere.loading) {
          atmosphere.tick();
        }
      });
    }
    unawaited(trafficKey('status'));
    unawaited(_loadLights());
    try {
      _prefs = await SharedPreferences.getInstance();
      if (_disposed) return;
      networkDiary.restore(_prefs!, now);
      atmosphere.restore(_prefs!);
      if (_mapChosen) {
        _prefs!.setString('baseMap', _baseMap.name);
      } else {
        final saved = _prefs!.get('baseMap');
        _baseMap = BaseMap.values.firstWhere(
          (mode) => mode.name == saved,
          orElse: () => _prefs!.get('satellite') == true
              ? BaseMap.satellite
              : BaseMap.standard,
        );
      }
      if (_trafficChosen) {
        _prefs!.setBool('traffic', _traffic);
      } else {
        _traffic = _prefs!.get('traffic') == true;
      }
      if (_buildingsChosen) {
        _prefs!.setBool('buildings3d', _buildings3d);
      } else {
        _buildings3d = _prefs!.get('buildings3d') != false;
      }
      if (_performanceChosen) {
        _prefs!.setBool('performanceMode', _performanceMode);
      } else {
        _performanceMode = _prefs!.get('performanceMode') != false;
      }
      if (_limitsChosen) {
        _prefs!.setBool('roadLimits.v1', _onlineLimits);
      } else {
        _onlineLimits = _prefs!.get('roadLimits.v1') != false;
      }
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
        final choice = _prefs!.get('warnings');
        // Only a missing pair gets the bundled default. Partial, retired
        // or unsupported selections must never start a different source.
        final fresh = choice == null && stored == null;
        final enabled = fresh || choice == true;
        final mode = switch (stored) {
          null when fresh => CameraMode.offline,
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
        final saved = _prefs!.get('cap');
        cap = saved is int && saved >= minCap && saved <= maxCap
            ? saved
            : _defaultCap;
      }
    } catch (_) {
      /* Preferences are optional. */
    }
    if (_disposed) return;
    if (_prefs != null) unawaited(routing.restore(_prefs!));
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

  // Read only the bundled points. Browsing them must never enable alerts,
  // change the selected provider or start a location/service request.
  Future<CameraIndex> fixedCameraCatalog() async {
    final existing = cameraIndex;
    if (existing != null) return existing;
    final data = await Future.wait(
      [
        'cameras',
        'streets',
      ].map((name) => rootBundle.loadString('assets/drive/$name.json')),
    );
    return compute(CameraIndex.decode, data);
  }

  Future<void> _loadCameras() async {
    if (_index == null) {
      try {
        _index = await fixedCameraCatalog();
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
    if (value < minCap || value > maxCap) return;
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
    _streetMisses.clear();
  }

  void _resetHistory() {
    _signalMonitor.reset();
    _wave.reset();
    motion.reset();
    history = null;
    signalError = false;
  }

  void _loseFix(String reason) {
    if (_fix != null) _evidence.gap();
    route?.setLaneUncertainty(streetUncertain);
    routing.lostFix();
    _brakeLights.reset();
    _vehicle.interruption();
    reports.interrupt();
    _fix = null;
    _locationSpeedKnown = false;
    _routeCourse = null;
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
    _gpsRetry?.cancel();
    _gpsRetry = null;
    _requesting = _retryGps = _promptGps = false;
    _signalMonitor.reset();
    _wave.reset();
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
      cap: effectiveCap,
      freshFix: valid,
      motion: approachState,
      correction: _correction,
      unstable: _unstable,
    );
    if (!_speedKnown || _unsafeStop) {
      data.remove('kmh');
      data.remove('bound');
      data.remove('arrival');
    }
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
    if (!_disposed && route == null) {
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
    if (!active && _visible) reports.checkpoint(force: true);
    final changed = _visible != active;
    _visible = active;
    _syncMotionSamples();
    if (!active) _wave.reset();
    _syncActivity(retry: active);
    // Suspend just the phone map while projection continues. On return
    // clear any pins left behind if GPS was lost in the background.
    if (changed && _active) _emit();
  }

  /// The cached engine can outlive Geolocator's native location client.
  void phoneDetached() {
    if (_disposed) return;
    active(false);
    if (!_active || demo || _gps == null) return;
    _loseFix('Standort wird ermittelt');
    _projection.refresh();
    unawaited(startGps());
  }

  void _syncActivity({bool retry = false}) {
    if (_disposed) return;
    thermal.activate(visible || projecting);
    atmosphere.tick();
    final active = _visible || tripActive || _projection.attached;
    if (_active == active) {
      if (retry && active && !demo && _gps == null && _status != null) {
        unawaited(startGps());
      }
      return;
    }
    _active = active;
    if (!active) {
      reports.checkpoint(force: true);
      _limits.reset();
      _limitKmh = null;
    }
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

  // A location provider may end its stream without sending a service
  // change (e.g. after a receiver restart). Wait for a real fix before
  // resetting backoff. A retry must never open a permission prompt.
  void _recoverGps() {
    if (_disposed || !_active || demo || needsService) return;
    _gpsRetry?.cancel();
    final delay = 1 << _gpsFailures;
    if (_gpsFailures < 5) _gpsFailures++;
    _gpsRetry = Timer(Duration(seconds: delay), () {
      _gpsRetry = null;
      if (_active && !_disposed && !demo && _gps == null && !_requesting) {
        unawaited(startGps());
      }
    });
  }

  Future<void> startGps({bool ask = false}) async {
    if (_disposed) return;
    if (_requesting) {
      _retryGps = true;
      _promptGps = _promptGps || ask;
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
      if ((ask || _promptGps) && permission == LocationPermission.denied) {
        _promptGps = false;
        permission = await Geolocator.requestPermission();
        // Another tap during the system dialog belongs to the same request.
        if (!cancelled()) _promptGps = false;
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
        _recoverGps();
      }

      _gps =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              forceLocationManager: true,
              accuracy: LocationAccuracy.bestForNavigation,
              intervalDuration: Duration(
                milliseconds: performanceMode ? 250 : 500,
              ),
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
              if (!_vehicle.acceptPortal(p)) {
                reports.interrupt();
                _emit();
                return;
              }
              needsSettings = false;
              _gpsFailures = 0;
              _fix = p.timestamp;
              here = LatLng(p.latitude, p.longitude);
              final speed = p.speed * 3.6;
              _locationSpeedKnown =
                  p.hasSpeed &&
                  speed.isFinite &&
                  speed >= 0 &&
                  speed <= 350 &&
                  p.speedAccuracy.isFinite &&
                  p.speedAccuracy >= 0 &&
                  p.speedAccuracy <= 2;
              kmh = _locationSpeedKnown ? speed : 0;
              final measured = _speedKnown;
              if (reversing || kmh >= 4 || (_vehicleKmh ?? 0) >= 4) {
                _cameraSetupNeedsStop = true;
              } else if (measured && kmh <= 1.5 && (_vehicleKmh ?? 0) <= 1.5) {
                _cameraSetupNeedsStop = false;
              }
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
              // Only measured course can disambiguate close parallel legs.
              // Never use a stationary bearing kept for the camera.
              _routeCourse =
                  kmh >= 10 &&
                      _locationSpeedKnown &&
                      p.headingAccuracy <= 20 &&
                      p.accuracy <= 15
                  ? heading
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
      if (!cancelled()) {
        _loseFix('Standort nicht verfügbar');
        _recoverGps();
      }
    } finally {
      // A detached activity can leave a platform permission request pending.
      // Its late reply must not clear the new subscription's ownership.
      if (_epoch == epoch) {
        _requesting = false;
        final retry =
            _retryGps && !_disposed && _active && !demo && _gps == null;
        final prompt = _promptGps;
        _retryGps = _promptGps = false;
        if (retry) unawaited(startGps(ask: prompt));
        _emit();
      }
    }
  }

  void _match({Position? fix, bool reusePosition = false}) {
    if (_canMatch && _active && !reversing) {
      if (!reusePosition) progress = _matchRoad(here!);
      if (fix != null && !demo) _confirmStreet(fix);
      route?.setLaneUncertainty(streetUncertain);
      if (!reusePosition && !approachingRoad) _advanceStops();
      if (fix != null) _updateLimits();
      final path = _matchedPath;
      final next =
          live &&
              !streetUncertain &&
              heading != null &&
              accuracy <= 18 &&
              !approachingRoad &&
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
          vehicleSpeed: usingVehicleSpeed,
          speedAccuracy: fix.speedAccuracy,
          history: current,
          correction: _correction,
          extraWait: _extraWait(),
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
      // Only a matched lane starts a subscription. The monitor owns its
      // refresh cadence and keeps the same connection across repeated fixes.
      final stream = approach?.lane.stream;
      if (stream != null && (demo || _gps != null)) {
        _signalMonitor.watch(stream);
      }
    } else if (approach != null) {
      approach = null;
      _resetHistory();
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
    if (_useOriginal && !demo) {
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
    final path = _matchedPath;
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
      final last = _streetMisses[camera.point];
      if (last == null ||
          now.isBefore(last) ||
          now.difference(last) >= const Duration(seconds: 30)) {
        unawaited(_street(camera.point));
      }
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
    final street = name?.trim() ?? '';
    if (street.isEmpty) {
      if (_streetMisses.length >= 100) _streetMisses.clear();
      _streetMisses[point] = now;
    } else {
      _streetMisses.remove(point);
      if (_streets.length >= 100) _streets.remove(_streets.keys.first);
      _streets[point] = street;
    }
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

  bool get canCompare => readyForRoute && visible && !working;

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
    final offer = planForChoice(choice);
    final start = offer?.origin ?? origin;
    if (!canCompare ||
        (CameraIndex.distance(start, here!) > 35 &&
            (route == null || !choice.passes(here!))) ||
        (offer != null && !canStartPlan(offer))) {
      return 'Standort oder Navigation geändert. Routen erneut vergleichen.';
    }
    return _navigate(
      goal,
      fromCar: false,
      countStart: countStart,
      chosen: choice,
      plan: offer,
    );
  }

  Future<String?> _navigate(
    Place goal, {
    required bool fromCar,
    bool countStart = true,
    DriveRoute? chosen,
    PlannedTrip? plan,
    List<Place>? via,
    bool followOnRoad = false,
    Future<DriveRoute?> Function(LatLng, DriveRoute)? review,
  }) async {
    if (!readyForRoute) {
      return 'Zuerst Standort aktivieren';
    }
    final token = ++_routes;
    _routingFromCar = fromCar;
    working = true;
    _emit();
    try {
      final origin = here!;
      final settings = routePreferences.bits;
      final simulation = demo;
      final startStop = visitedStops;
      bool current() =>
          token == _routes &&
          !_disposed &&
          readyForRoute &&
          simulation == demo &&
          settings == routePreferences.bits &&
          startStop == visitedStops &&
          (fromCar ? _projection.attached : _active);
      if (plan != null && needsApproach(plan)) {
        final selected = plan;
        final stop = Place('Geplanter Start', selected.route.points.first);
        final lead = await services.roadApproach(
          origin,
          stop.point,
          firstStop: selected.stops.first.point,
          active: current,
        );
        if (token != _routes || _disposed) return null;
        if (!readyForRoute ||
            settings != routePreferences.bits ||
            simulation != demo ||
            visitedStops != startStop ||
            CameraIndex.distance(origin, here!) > 50 &&
                lead?.passes(here!) != true) {
          return 'Standort oder Navigation geändert. Route erneut berechnen.';
        }
        if (lead != null) {
          final combined = selected.route.withApproach(lead, stop, goal);
          final visits = List<Place>.unmodifiable([stop, ...selected.stops]);
          if (combined == null) {
            via = visits;
          } else {
            plan = PlannedTrip(
              route: combined,
              arrivals: List.unmodifiable([
                lead.totalMeters,
                for (final at in selected.arrivals) lead.totalMeters + at,
              ]),
              stops: visits,
              origin: origin,
              preferences: selected.preferences,
              demo: demo,
            );
          }
        }
      }
      if (via != null) {
        final options = routePreferences;
        final result = routing.preferAlternatives
            ? await _preferredTrip(origin, via, true, current)
            : await services.itinerary(origin, via, active: current);
        if (token != _routes || _disposed) return null;
        if (!readyForRoute ||
            CameraIndex.distance(origin, here!) > 50 &&
                (!followOnRoad || !result.route.passes(here!))) {
          return 'Standort geändert. Route erneut berechnen.';
        }
        plan = PlannedTrip(
          route: result.route,
          arrivals: result.arrivals,
          stops: via,
          origin: origin,
          preferences: options,
          demo: demo,
        );
      }
      final directRequest = plan == null && chosen == null;
      final compare =
          directRequest && !simulation && await routing.compareOnStart(origin);
      if (token != _routes || _disposed) return null;
      if (compare) {
        try {
          final options = await compareRoutes(origin, [goal], current: current);
          if (token != _routes || _disposed) return null;
          if (options.isNotEmpty) chosen = options.first;
        } on RouteException {
          // A router may support directions but no alternatives.
          if (token != _routes ||
              !readyForRoute ||
              _disposed ||
              demo != simulation ||
              settings != routePreferences.bits) {
            return null;
          }
        }
      }
      var result =
          plan?.route ??
          chosen ??
          await services.directions(origin, goal.point, active: current);
      if (token != _routes || _disposed) return null;
      if (reversing) return 'Navigation beim Rückwärtsfahren pausiert.';
      // A reply may arrive after a turn, GPS loss, or a switch to an
      // external navigator. Preserve the active route on a stale reply.
      bool validRoute() =>
          readyForRoute &&
          settings == routePreferences.bits &&
          simulation == demo &&
          (via == null || visitedStops == startStop) &&
          (CameraIndex.distance(origin, here!) <= 50 || result.passes(here!));
      if (!validRoute()) {
        return 'Standort oder Navigation geändert. Route erneut berechnen.';
      }
      if (directRequest &&
          !demo &&
          (destination == null || !PlaceLibrary.same(goal, destination!)) &&
          needsFuelStop(vehicleRangeMeters, result.totalMeters) &&
          (fromCar || review != null && visible)) {
        final reviewed = fromCar
            ? await _projection.lowRange(origin, goal, result, token)
            : await review!(origin, result);
        if (token != _routes || _disposed || reviewed == null) return null;
        result = reviewed;
        if (!validRoute() || CameraIndex.distance(origin, here!) > 35) {
          return 'Standort geändert. Route erneut berechnen.';
        }
      }
      // Commit the new geometry and its destination together. Never pair an
      // old progress cursor with the new route after a GPS interruption.
      progress = null;
      final previous = destination;
      destination = goal;
      route = result;
      _entryOrigin =
          !demo &&
              result.access(origin, null).start != null &&
              !result.passes(origin)
          ? origin
          : null;
      _routeCameras?.dispose();
      _routeCameras = RouteCameras(this, [result])..addListener(_emit);
      if (result.station != null && result.stationMeters != null) {
        plan = PlannedTrip(
          route: result,
          arrivals: [result.stationMeters!, result.totalMeters],
          stops: [result.station!, goal],
          origin: origin,
          preferences: routePreferences,
          demo: demo,
        );
      }
      _stops = plan == null ? null : _StopProgress(plan);
      _vehicle.interruption();
      _vehicle.started(goal);
      final continuing =
          previous != null &&
          PlaceLibrary.same(previous, goal) &&
          reports.current?.departure != null;
      reports.start(
        now,
        route: result,
        live: live,
        demo: demo,
        reroute: continuing,
      );
      _routeId++;
      routing.started(continuing);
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
    _routeCameras?.dispose();
    _routeCameras = null;
    _stops = null;
    progress = null;
    if (route != null) _routeId++;
    route = null;
    _entryOrigin = null;
    _match();
  }

  @override
  void dispose() {
    _disposed = true;
    atmosphere.dispose();
    services.networkAttempt = null;
    thermal.dispose();
    networkDiary.dispose();
    _evidence.reset();
    reports.removeListener(_syncMotionSamples);
    _motionFeed.sync(null);
    routing.reset();
    _routeCameras?.dispose();
    _vehicle.dispose();
    _clearVehicleFeed();
    garage._cancel();
    _wave.reset();
    _projection.dispose();
    _device.setMethodCallHandler(null);
    stopTrip();
    _timer?.cancel();
    _stopGps();
    _signalMonitor.dispose();
    _limits.reset();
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
