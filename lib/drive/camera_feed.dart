import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:latlong2/latlong.dart' show LatLng;

import 'cameras.dart';

const cameraEndpoint = bool.fromEnvironment('PRIOCAR_ORIGINAL') ? 'native' : '';
const _device = MethodChannel('priocar/device');
const _mobileLifetime = Duration(minutes: 10);

enum CameraMode { offline, direct }

bool _validPoint(LatLng point) =>
    point.latitude.isFinite &&
    point.longitude.isFinite &&
    point.latitude.abs() <= 90 &&
    point.longitude.abs() <= 180 &&
    (point.latitude != 0 || point.longitude != 0);

bool _recent(DateTime? stamp, DateTime now, Duration lifetime) =>
    stamp != null && !now.isBefore(stamp) && now.difference(stamp) < lifetime;

DateTime? _timestamp(int millis, DateTime now) =>
    millis > 0 && millis <= now.millisecondsSinceEpoch
    ? DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true)
    : null;

class RouteCameraData {
  const RouteCameraData(this.rows, {this.busy = false, this.mobile});
  final List<Camera> rows;
  final DateTime? mobile;
  final bool busy;

  static bool fresh(DateTime? stamp, DateTime now) =>
      _recent(stamp, now, _mobileLifetime);
  DateTime? get expires => mobile?.add(_mobileLifetime);
}

/// Latitude/longitude pairs from the optional, in-process map catalogue.
/// A separate read-only channel method cannot start a location update.
class CameraMapData {
  const CameraMapData(this.fixed, {this.reports, this.mobile});
  final Float64List fixed;
  final Float64List? reports;
  final DateTime? mobile;
  DateTime? get expires => mobile?.add(_mobileLifetime);
}

RouteCameraData _decodeRoute((String, DateTime) data) {
  final snapshot = _Snapshot.decode(data.$1, data.$2);
  return RouteCameraData(
    snapshot.rows,
    busy: snapshot.updating,
    mobile: snapshot.mobile,
  );
}

class _Snapshot {
  final List<Camera> rows;
  final DateTime? mobile;
  final bool updating;
  _Snapshot(this.rows, this.mobile, this.updating);

  factory _Snapshot.decode(String data, DateTime now) {
    final json = jsonDecode(data);
    if (json case {
      'rows': List rows,
      'fixed': int fixedTime,
      'mobile': int mobileTime,
      'busy': bool updating,
    }) {
      // A zero fixed timestamp denotes the bundled database. Only the mobile
      // database needs a recent update, even after a fresh local query.
      final fixed = _timestamp(fixedTime, now);
      final mobile = _timestamp(mobileTime, now);
      final mobileValid = _recent(mobile, now, _mobileLifetime);
      final points = <(bool, int), Camera>{};
      for (final row in rows) {
        if (row case {
          'id': int id,
          'type': int type,
          'lat': num lat,
          'lon': num lon,
          'mobile': bool isMobile,
        }) {
          final point = LatLng(lat.toDouble(), lon.toDouble());
          if (!_validPoint(point)) continue;
          final transient = isMobile || type == 8;
          if (transient && !mobileValid) continue;
          final kind = switch (type) {
            7 || 8 => transient ? 'Mobil' : 'Fest',
            10 => 'Rotlicht & Tempo',
            11 => 'Rotlicht',
            12 => 'Abschnittskontrolle',
            13 => 'Abschnittsende',
            _ => null,
          };
          if (kind == null) continue;
          final label = transient && type > 8 ? '$kind mobil' : kind;
          final speed = row['speed'];
          final street = row['street'];
          final direction = row['direction'];
          points[(transient, id)] = Camera(
            point,
            speed is int && speed > 0 && speed <= 200
                ? '$label · $speed km/h'
                : label,
            street: street is String && street.length <= 160
                ? street.replaceAll(RegExp(r'\s+'), ' ').trim()
                : '',
            updated: transient ? mobile : fixed,
            mobile: transient,
            direction: direction is num && direction >= 0 && direction < 360
                ? direction.toDouble()
                : null,
            origin: CameraOrigin.direct,
          );
        }
      }
      return _Snapshot(points.values.toList(growable: false), mobile, updating);
    }
    throw const FormatException('Invalid camera database snapshot');
  }
}

/// Reads the local Android databases while the direct source is enabled.
/// Android owns the updater. GPS events drive these reads without a timer.
class CameraFeed {
  CameraFeed({this.endpoint = cameraEndpoint});
  final String endpoint;

  _Snapshot? _snapshot;
  LatLng? _position;
  DateTime? _received, _lastAttempt;
  DateTime Function()? _clock;
  bool _started = false, _pending = false;
  int _session = 0;

  bool failed = false;
  bool get busy => _pending || _snapshot?.updating == true;

  Future<CameraMapData?> mapSnapshot(
    List<double> bounds, {
    required bool includeMobile,
    required DateTime Function() clock,
  }) async {
    if (endpoint != 'native' ||
        bounds.length != 4 ||
        bounds.any((v) => !v.isFinite) ||
        bounds[0] < -90 ||
        bounds[2] > 90 ||
        bounds[0] > bounds[2]) {
      return null;
    }
    double wrap(double x) => x.abs() <= 180 ? x : (x + 180) % 360 - 180;
    final [south, west, north, east] = bounds;
    final world = (east - west).abs() >= 360;
    final session = _session;
    try {
      final result = await _device
          .invokeMethod<Object?>('mapCameras', {
            'bounds': [
              south,
              world ? -180.0 : wrap(west),
              north,
              world ? 180.0 : wrap(east),
            ],
            'includeMobile': includeMobile,
          })
          .timeout(const Duration(seconds: 10));
      if (session != _session) return null;
      if (result case {
        'fixed': Float64List fixed,
        'reports': Float64List reports,
        'mobile': int stamp,
      } when fixed.length.isEven) {
        final now = clock();
        final mobile = _timestamp(stamp, now);
        if (includeMobile &&
            reports.length.isEven &&
            RouteCameraData.fresh(mobile, now)) {
          return CameraMapData(fixed, reports: reports, mobile: mobile);
        }
        return CameraMapData(fixed);
      }
    } on Exception {
      // Public builds, interrupted reads and older providers retain OSM.
    }
    return null;
  }

  String get status {
    final snapshot = _snapshot;
    if (snapshot == null) {
      if (_pending) return 'Standorte werden geladen …';
      if (failed) return 'Blitzer.de nicht verfügbar';
      return 'Warte auf Aktualisierung';
    }
    final now = _clock?.call() ?? _received!;
    if (_recent(snapshot.mobile, now, _mobileLifetime)) {
      final minutes = now.difference(snapshot.mobile!).inMinutes;
      return minutes == 0
          ? 'Fest + mobil · gerade eben'
          : 'Fest + mobil · vor $minutes min';
    }
    return snapshot.updating
        ? 'Feste Standorte · Mobilabruf …'
        : 'Nur feste Standorte · Mobil offline';
  }

  bool fresh(LatLng here, DateTime now) =>
      _snapshot != null &&
      _validPoint(here) &&
      _recent(_received, now, const Duration(seconds: 45)) &&
      CameraIndex.distance(here, _position!) <= 1800;

  List<Camera> nearby(LatLng here, DateTime now) {
    if (!fresh(here, now)) return const [];
    final snapshot = _snapshot!;
    final mobileValid = _recent(snapshot.mobile, now, _mobileLifetime);
    return [
      for (final camera in snapshot.rows)
        if ((!camera.mobile || mobileValid) &&
            CameraIndex.distance(here, camera.point) <= 1800)
          camera,
    ];
  }

  bool shouldPoll(LatLng here, DateTime now) {
    if (endpoint != 'native' || _pending || !_validPoint(here)) return false;
    final last = _lastAttempt;
    if (last == null || now.isBefore(last)) return true;
    final waiting =
        _snapshot?.updating == true ||
        !_recent(_snapshot?.mobile, now, _mobileLifetime);
    return now.difference(last) >= Duration(seconds: waiting ? 4 : 15) ||
        CameraIndex.distance(here, _position!) > 100;
  }

  Future<void> poll(
    LatLng here,
    DateTime now, {
    double kmh = 0,
    double? heading,
    DateTime Function()? clock,
  }) async {
    if (!shouldPoll(here, now)) return;
    final session = _session;
    _pending = true;
    _started = true;
    _lastAttempt = now;
    _clock = clock;
    try {
      final data = await _device
          .invokeMethod<String>('nearby', {
            'lat': here.latitude,
            'lon': here.longitude,
            'speed': kmh.isFinite && kmh > 0 ? kmh / 3.6 : 0.0,
            if (heading != null &&
                heading.isFinite &&
                heading >= 0 &&
                heading < 360)
              'heading': heading,
          })
          .timeout(const Duration(seconds: 8));
      if (session != _session) return;
      final received = clock?.call() ?? now;
      if (received.isBefore(now)) {
        throw const FormatException('Clock changed during camera query');
      }
      _snapshot = _Snapshot.decode(data ?? '', received);
      _received = received;
      failed = false;
    } catch (_) {
      if (session != _session) return;
      _snapshot = null;
      _received = null;
      failed = true;
    } finally {
      if (session == _session) {
        // Keep the previous rows tied to their own position until the
        // replacement query finishes, even after a jump in the GPS fix.
        _position = here;
        _pending = false;
      }
    }
  }

  /// Only the current, measured position may start the original updater.
  /// Route bounds select rows in the local database and never simulate
  /// driving along the route. Preview reads must not replace the live fix.
  Future<RouteCameraData?> routeSnapshot(
    List<double> bounds, {
    required LatLng here,
    required bool refresh,
    required double kmh,
    required double? heading,
    required DateTime Function() clock,
  }) async {
    if (endpoint != 'native' ||
        !_validPoint(here) ||
        bounds.length != 4 ||
        bounds.any((v) => !v.isFinite)) {
      return null;
    }
    final session = _session;
    _started = true;
    try {
      final text = await _device
          .invokeMethod<String>('routeCameras', {
            'bounds': bounds,
            'refresh': refresh,
            'lat': here.latitude,
            'lon': here.longitude,
            'speed': kmh.isFinite && kmh > 0 ? kmh / 3.6 : 0.0,
            if (heading != null && heading >= 0 && heading < 360)
              'heading': heading,
          })
          .timeout(const Duration(seconds: 15));
      if (text == null || session != _session) return null;
      final input = (text, clock());
      final snapshot = text.length > 32768
          ? await compute(_decodeRoute, input)
          : _decodeRoute(input);
      return session == _session ? snapshot : null;
    } catch (_) {
      return null;
    }
  }

  void suspend() {
    if (!_started) return;
    _session++;
    _started = false;
    _pending = false;
    _snapshot = null;
    _position = null;
    _received = null;
    _lastAttempt = null;
    _clock = null;
    failed = false;
    unawaited(_stop());
  }

  void clear() => suspend();

  Future<void> _stop() async {
    try {
      await _device.invokeMethod<void>('stopCameras');
    } on PlatformException {
      // The activity may have already stopped the updater.
    } on MissingPluginException {
      // No native updater in this build.
    }
  }
}
