import 'dart:convert';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

enum CameraOrigin { offline, direct, dash }

class Camera {
  final LatLng point;
  final String label, street;
  final DateTime? updated;
  final CameraOrigin origin;
  final bool mobile;

  /// Monitored vehicle travel, clockwise degrees from north, if reported.
  final double? direction;

  const Camera(
    this.point,
    this.label, {
    this.street = '',
    this.updated,
    this.origin = CameraOrigin.offline,
    this.mobile = false,
    this.direction,
  });

  static Camera? fromDash(Map<Object?, Object?>? data, DateTime now) {
    if (data == null ||
        data['lat'] is! double ||
        data['lon'] is! double ||
        data['updated'] is! int) {
      return null;
    }
    final lat = data['lat'] as double, lon = data['lon'] as double;
    if (!lat.isFinite ||
        lat.abs() > 90 ||
        !lon.isFinite ||
        lon.abs() > 180 ||
        lat == 0 && lon == 0) {
      return null;
    }
    final epoch = data['updated'] as int;
    if (epoch < 0 ||
        epoch > now.millisecondsSinceEpoch ||
        data['street'] != null && data['street'] is! String ||
        data['label'] != null && data['label'] is! String) {
      return null;
    }
    final stamp = DateTime.fromMillisecondsSinceEpoch(epoch);
    if (now.isBefore(stamp) || now.difference(stamp).inSeconds >= 15) {
      return null;
    }
    final speed = data['speed'];
    final label = data['label'] == '' ? 'Blitzer' : data['label'] ?? 'Blitzer';
    return Camera(
      LatLng(lat, lon),
      speed is int && speed > 0 ? '$label · $speed' : '$label',
      street: data['street'] as String? ?? '',
      updated: stamp,
      origin: CameraOrigin.dash,
    );
  }
}

class CameraHit {
  final Camera camera;
  final double meters;
  const CameraHit(this.camera, this.meters);
}

class CameraIndex {
  final List<Camera> items;
  CameraIndex(this.items);

  static CameraIndex decode(List<String> input) {
    final streets = jsonDecode(input[1]) as Map<String, dynamic>;
    final rows = jsonDecode(input[0]) as List;
    return CameraIndex([
      for (final row in rows)
        Camera(
          LatLng(row[0] / 1e6, row[1] / 1e6),
          row[2] == 1 ? 'Rotlicht' : 'Blitzer',
          street: streets['${row[0]},${row[1]}'] ?? '',
        ),
    ]);
  }

  List<Camera> nearby(LatLng origin) {
    // Sorted on latitude in tools/cameras.py. Do not scan the world each fix.
    var lo = 0, hi = items.length;
    final plane = _Plane(origin);
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (items[mid].point.latitude < origin.latitude - .018) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final result = <Camera>[];
    for (
      var i = lo;
      i < items.length && items[i].point.latitude <= origin.latitude + .018;
      i++
    ) {
      if (plane.xy(items[i].point).magnitude <= 1800) result.add(items[i]);
    }
    return result;
  }

  static double distance(LatLng from, LatLng to) =>
      _Plane(from).xy(to).magnitude;

  static CameraHit? ahead(
    List<Camera> cameras,
    LatLng from,
    double? heading, {
    List<LatLng>? route,
    Camera? dash,
  }) {
    final plane = _Plane(from);
    if (dash != null) {
      final d = plane.xy(dash.point).magnitude;
      if (d < 5000) return CameraHit(dash, d);
    }
    if (heading == null && route == null) return null;
    final angle = (heading ?? 0) * math.pi / 180;
    CameraHit? best;
    for (final camera in cameras) {
      final p = plane.xy(camera.point);
      var meters = double.infinity;
      if (route == null) {
        final forward = p.x * math.sin(angle) + p.y * math.cos(angle);
        final offset = (p.x * math.cos(angle) - p.y * math.sin(angle)).abs();
        if (forward > 0 && offset < 14 + forward * .035) meters = p.magnitude;
      } else if (route.isNotEmpty) {
        var travelled = 0.0;
        var a = plane.xy(route.first);
        for (final waypoint in route.skip(1)) {
          final b = plane.xy(waypoint);
          final ab = b - a;
          final len = ab.magnitude;
          if (len > 0) {
            final ap = p - a;
            final t = (ap.x * ab.x + ap.y * ab.y) / (len * len);
            if (t >= 0 && t <= 1 && (ap - ab * t).magnitude <= 18) {
              meters = travelled + t * len;
              break;
            }
            travelled += len;
            if (travelled > 1000) break;
          }
          a = b;
        }
      }
      if (meters > 0 &&
          meters <= 1000 &&
          (best == null || meters < best.meters)) {
        best = CameraHit(camera, meters);
      }
    }
    return best;
  }
}

class _Plane {
  final LatLng origin;
  final double scale;
  _Plane(this.origin)
    : scale = 111320 * math.cos(origin.latitude * math.pi / 180);
  math.Point<double> xy(LatLng p) => math.Point(
    ((p.longitude - origin.longitude + 540) % 360 - 180) * scale,
    (p.latitude - origin.latitude) * 111320,
  );
}
