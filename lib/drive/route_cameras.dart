import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'camera_feed.dart';
import 'cameras.dart';
import 'drive.dart';
import 'route.dart';

typedef _Selection = (List<Camera>, List<List<LatLng>>);

typedef _Matches = ({List<Camera> live, List<Camera> fixed});

_Matches _select(_Selection input) {
  LatLng key(Camera camera) {
    final point = camera.point;
    return point.longitude == 180 ? LatLng(point.latitude, -180) : point;
  }

  final result = <LatLng, Camera>{};
  for (final path in input.$2) {
    for (final camera in CameraIndex.alongRoute(input.$1, path)) {
      final point = key(camera);
      if (camera.mobile || !result.containsKey(point)) {
        result[point] = camera;
      }
    }
  }
  final live = result.values.toList(growable: false);
  if (!live.any((camera) => camera.mobile)) return (live: live, fixed: live);
  // A mobile report wins the pin at a shared site only until its expiry.
  // Keep the underlying fixed pins even if the next refresh fails.
  final fixed = <LatLng, Camera>{};
  for (final camera in input.$1) {
    if (camera.mobile) continue;
    final point = key(camera);
    if (result.containsKey(point)) fixed.putIfAbsent(point, () => camera);
  }
  return (live: live, fixed: fixed.values.toList(growable: false));
}

/// One subscription per preview or active trip. Bounds are for local
/// filtering. Never request a sequence of invented GPS fixes along a road.
class RouteCameras extends ChangeNotifier {
  RouteCameras(this._drive, List<DriveRoute> routes)
    : _paths = [for (final route in routes) route.points] {
    _drive.addListener(_check);
    _check();
  }

  final Drive _drive;
  final List<List<LatLng>> _paths;
  late final _bounds = cameraBounds(_paths.expand((path) => path));
  CameraMode? _source;
  CameraIndex? _index;
  bool _closed = false;
  int _revision = 0;
  bool _busy = false;
  String? _status, _paused;
  List<Camera> _items = const [], _fixed = const [];
  DateTime? _next, _mobile;
  static const _lifetime = Duration(minutes: 10);
  static bool _fresh(DateTime? stamp, DateTime now) =>
      stamp != null && !stamp.isAfter(now) && now.difference(stamp) < _lifetime;
  bool _retryLocal = false;
  bool get busy => _busy;
  String? get status => _status;
  List<Camera> get items => _items;

  static List<double> cameraBounds(Iterable<LatLng> points) {
    double south = 90, north = -90, west = 180, east = -180, lo = 360, hi = 0;
    for (final p in points) {
      south = math.min(south, p.latitude);
      north = math.max(north, p.latitude);
      west = math.min(west, p.longitude);
      east = math.max(east, p.longitude);
      lo = math.min(lo, p.longitude % 360);
      hi = math.max(hi, p.longitude % 360);
    }
    if (south > north) return const [];
    south = math.max(-90.0, south - .004);
    north = math.min(90.0, north + .004);
    final lat = math.max(south.abs(), north.abs());
    final extra = .004 / math.cos(lat * math.pi / 180);
    if (hi - lo < east - west) {
      west = lo;
      east = hi;
    }
    if (east - west + extra * 2 >= 360) return [south, -180, north, 180];
    double wrap(double x) => (x + 180) % 360 - 180;
    return [south, wrap(west - extra), north, wrap(east + extra)];
  }

  void _notify() {
    // A drive listener can run while Flutter is building another surface.
    scheduleMicrotask(() {
      if (!_closed) notifyListeners();
    });
  }

  void _check() {
    if (_closed) return;
    final d = _drive;
    final mode = d.warnings ? d.cameraMode : null;
    final offline = mode == CameraMode.offline;
    final index = offline ? d.cameraIndex : null;
    // Loss of the measured fix invalidates a direct request even if it
    // completes after GPS recovers. Offline pins are independent of GPS.
    final paused = mode != CameraMode.direct
        ? null
        : d.demo
        ? 'Direktabruf im Beispiel pausiert'
        : d.reversing
        ? 'Direktabruf beim Rückwärtsfahren pausiert'
        : !d.readyForRoute
        ? 'Warte auf GPS für Kameras'
        : null;
    if (mode != _source || index != _index || _paused != paused) {
      _paused = paused;
      _source = mode;
      _index = index;
      _revision++;
      _next = _mobile = null;
      _retryLocal = false;
      _items = _fixed = const [];
      _busy = false;
      _status = paused;
      _notify();
    }
    if (mode == null || paused != null || _paths.isEmpty) return;
    final at = d.now;
    if (_mobile != null && !_fresh(_mobile, at)) {
      _items = _fixed;
      _mobile = null;
      _status = 'Keine aktuellen mobilen Meldungen';
      _next = null;
      _notify();
    }
    if (_busy) return;
    if (offline) {
      if (index == null) {
        if (d.camerasFailed && _status == null) {
          _status = 'Offline-Kameras nicht verfügbar';
          _notify();
        }
        return;
      }
      if (_next != null) return;
    } else if (_next?.isAfter(at) == true) {
      return;
    }
    _busy = true;
    unawaited(_load(_revision, index));
  }

  Future<void> _load(int revision, CameraIndex? index) async {
    try {
      RouteCameraData? data;
      if (index == null) {
        data = await _drive.routeCameraLookup(_bounds, refresh: !_retryLocal);
        _check();
        if (_closed || revision != _revision) return;
        if (data == null) {
          _next = _drive.now.add(const Duration(seconds: 15));
          _retryLocal = false;
          _status = 'Kameradaten nicht aktualisiert';
          return;
        }
      }
      final input = (index?.items ?? data!.rows, _paths);
      final result = input.$1.length > 2000 || _paths.any((p) => p.length > 500)
          ? await compute(_select, input)
          : _select(input);
      _check();
      if (_closed || revision != _revision) return;
      final at = _drive.now;
      final stamp = data?.mobile;
      final live = _fresh(stamp, at);
      _mobile = live ? stamp : null;
      _fixed = result.fixed;
      _items = live ? result.live : _fixed;
      _retryLocal = data?.busy == true;
      _status = _retryLocal
          ? 'Mobile Meldungen werden aktualisiert …'
          : index == null && !live
          ? 'Keine aktuellen mobilen Meldungen'
          : null;
      _next = at.add(Duration(seconds: _retryLocal ? 3 : 60));
    } catch (_) {
      if (!_closed && revision == _revision) {
        _status = 'Kameradaten nicht verfügbar';
        _next = _drive.now.add(const Duration(seconds: 15));
      }
    } finally {
      if (!_closed && revision == _revision) {
        _busy = false;
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _drive.removeListener(_check);
    super.dispose();
  }
}
