import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'camera_feed.dart';
import 'cameras.dart';
import 'drive.dart';
import 'route.dart';

typedef _Selection = (List<Camera>, List<List<LatLng>>);

List<Camera> _select(_Selection input) {
  final result = <LatLng, Camera>{};
  for (final path in input.$2) {
    for (final camera in CameraIndex.alongRoute(input.$1, path)) {
      if (camera.mobile || !result.containsKey(camera.point)) {
        result[camera.point] = camera;
      }
    }
  }
  return result.values.toList(growable: false);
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
  String? _status;
  List<Camera> _items = const [];
  DateTime? _next, _expires;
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
    if (mode != _source || index != _index) {
      _source = mode;
      _index = index;
      _revision++;
      _next = _expires = null;
      _retryLocal = false;
      _items = const [];
      _busy = false;
      _status = null;
      _notify();
    }
    if (mode == null || _paths.isEmpty) return;
    final at = d.now;
    if (_expires != null && !at.isBefore(_expires!)) {
      _items = _items.where((camera) => !camera.mobile).toList(growable: false);
      _expires = null;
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
    } else {
      if (!d.located || d.demo || d.reversing) {
        if (_status == null) {
          _status = d.demo
              ? 'Direktabruf im Beispiel pausiert'
              : 'Warte auf GPS für Kameras';
          _notify();
        }
        return;
      }
      if (_next?.isAfter(at) == true) return;
    }
    _busy = true;
    unawaited(_load(_revision, index));
  }

  Future<void> _load(int revision, CameraIndex? index) async {
    try {
      RouteCameraData? data;
      if (index == null) {
        data = await _drive.routeCameraLookup(_bounds, refresh: !_retryLocal);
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
      if (_closed || revision != _revision) return;
      final at = _drive.now;
      final stamp = data?.mobile;
      final expires = stamp?.add(const Duration(minutes: 10));
      final live =
          expires != null && !stamp!.isAfter(at) && expires.isAfter(at);
      _expires = live ? expires : null;
      _items = live
          ? result
          : result.where((c) => !c.mobile).toList(growable: false);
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
