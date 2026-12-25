import 'dart:convert';
import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

enum CameraOrigin { offline, direct }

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

  int _latitudeIndex(double south) {
    // Sorted on latitude in tools/cameras.py. Do not scan the world each fix.
    var lo = 0, hi = items.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (items[mid].point.latitude < south) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// The map SDK may report longitudes beyond ±180 for a wrapped viewport.
  /// All camera positions are real points, including overview representatives.
  Iterable<Camera> inBounds(
    double south,
    double west,
    double north,
    double east,
  ) sync* {
    final width = (east - west).abs() >= 360 ? 360.0 : (east - west) % 360;
    for (var i = _latitudeIndex(south); i < items.length; i++) {
      final point = items[i].point;
      if (point.latitude > north) break;
      if ((point.longitude - west) % 360 <= width) yield items[i];
    }
  }

  List<Camera> nearby(LatLng origin) {
    final plane = _Plane(origin);
    final lo = _latitudeIndex(origin.latitude - .018);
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

  /// Map pins for the entire route, including neighbouring streets and both
  /// directions. The narrower, direction-aware warning stays in [ahead].
  static List<Camera> alongRoute(List<Camera> items, List<LatLng> route) {
    if (items.isEmpty || route.length < 2) return const [];
    // Index the route, not the global camera database. Each candidate visits
    // one cell and is tested against its actual segments, never just vertices.
    final strips = <int, _RouteStrip>{};
    for (var i = 1; i < route.length; i++) {
      final a = route[i - 1], b = route[i];
      if (!_valid(a) || !_valid(b) || a == b) continue;
      final segment = a.latitude <= b.latitude
          ? _RoadSegment(a, b)
          : _RoadSegment(b, a);
      final first = _strip(segment.start.latitude - _margin);
      final last = _strip(segment.start.latitude + segment.dy + _margin);
      for (var row = first; row <= last; row++) {
        (strips[row] ??= _RouteStrip(row)).add(segment);
      }
    }
    if (strips.isEmpty) return const [];
    final hits = <(double, double), Camera>{};
    for (final camera in items) {
      final p = camera.point;
      if (!_valid(p)) continue;
      final strip = strips[_strip(p.latitude)];
      if (strip == null || !strip.contains(p)) continue;
      final key = (p.latitude, p.longitude == 180 ? -180.0 : p.longitude);
      final prior = hits[key];
      if (prior == null || camera.mobile && !prior.mobile) hits[key] = camera;
    }
    return hits.values.toList(growable: false);
  }

  static bool _valid(LatLng p) =>
      p.latitude.abs() <= 90 && p.longitude.abs() <= 180;

  static CameraHit? ahead(
    List<Camera> cameras,
    LatLng from,
    double? heading, {
    List<LatLng>? route,
  }) {
    final plane = _Plane(from);
    if (heading == null && route == null) return null;
    final angle = (heading ?? 0) * math.pi / 180;
    CameraHit? best;
    for (final camera in cameras) {
      final p = plane.xy(camera.point);
      final direction = camera.direction;
      // Only exclude an explicitly opposing direction. Without a direction
      // the site remains eligible. Both stay visible on the map.
      bool opposite(double travel) =>
          direction != null &&
          direction.isFinite &&
          direction >= 0 &&
          direction < 360 &&
          ((direction - travel + 540) % 360 - 180).abs() >= 135;
      var meters = double.infinity;
      if (route == null) {
        if (opposite(heading!)) continue;
        final forward = p.x * math.sin(angle) + p.y * math.cos(angle);
        final offset = (p.x * math.cos(angle) - p.y * math.sin(angle)).abs();
        if (forward > 0 && offset < 14 + forward * .035) meters = p.magnitude;
      } else if (route.isNotEmpty) {
        var travelled = 0.0;
        var beyondIncoming = false;
        var a = plane.xy(route.first);
        for (final waypoint in route.skip(1)) {
          final b = plane.xy(waypoint);
          final ab = b - a;
          final len = ab.magnitude;
          if (len > 0) {
            final ap = p - a;
            final t = (ap.x * ab.x + ap.y * ab.y) / (len * len);
            // The outside of a bend can project beyond the incoming
            // segment and before the outgoing one. Its closest road point
            // is then the shared vertex. Never extend the route endpoints.
            if (beyondIncoming && t < 0 && ap.magnitude <= 18) {
              meters = travelled;
              break;
            }
            beyondIncoming =
                t > 1 &&
                (p - b).magnitude <= 18 &&
                !opposite(math.atan2(ab.x, ab.y) * 180 / math.pi);
            if (t >= 0 &&
                t <= 1 &&
                travelled + t * len > 0 &&
                (ap - ab * t).magnitude <= 18 &&
                !opposite(math.atan2(ab.x, ab.y) * 180 / math.pi)) {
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

// Use the same metres per degree as _Plane. The tiny numerical allowance
// keeps a point exactly on the 350 m boundary inside the closed corridor.
const _margin = 350.000001 / 111320;
int _strip(double latitude) => (latitude * 100).floor();

class _RoadSegment {
  _RoadSegment(this.start, LatLng end)
    : dx = (end.longitude - start.longitude + 540) % 360 - 180,
      dy = end.latitude - start.latitude;

  final LatLng start;
  final double dx, dy;

  bool near(LatLng p, double scale) {
    // Unwrap around the midpoint so a segment across the dateline cannot
    // also appear to cross Greenwich. Clamp to include both endpoint caps.
    final mid = start.longitude + dx / 2;
    final x = ((p.longitude - mid + 540) % 360 - 180 + dx / 2) * scale;
    final y = p.latitude - start.latitude;
    final east = dx * scale;
    final squared = east * east + dy * dy;
    final t = squared == 0
        ? 0.0
        : ((x * east + y * dy) / squared).clamp(0.0, 1.0);
    final ex = x - t * east, ey = y - t * dy;
    return ex * ex + ey * ey <= _margin * _margin;
  }
}

class _RouteStrip {
  _RouteStrip(int row) : south = row / 100 {
    // Longitude cells widen towards the poles. Use the smallest scale in
    // the strip when padding it, so even the polar edge has full coverage.
    final latitude = math.min(90.0, math.max(south.abs(), (south + .01).abs()));
    final scale = math.cos(latitude * math.pi / 180);
    columns = math.max(1, (36000 * scale).floor());
    padding = math.min(180.0, _margin / scale);
  }

  final double south;
  late final int columns;
  late final double padding;
  final cells = <int, List<_RoadSegment>>{};

  int _column(double lon) => ((lon + 180) * columns / 360).floor();

  void add(_RoadSegment s) {
    // Clip before indexing longitude. A long diagonal crosses a narrow
    // strip of cells, not every cell in its rectangular bounding box.
    double longitude(double lat, double flat) {
      final t = s.dy == 0
          ? flat
          : ((lat - s.start.latitude) / s.dy).clamp(0.0, 1.0);
      return s.start.longitude + t * s.dx;
    }

    final a = longitude(south - _margin, 0);
    final b = longitude(south + .01 + _margin, 1);
    final west = _column(math.min(a, b) - padding);
    final east = _column(math.max(a, b) + padding);
    final stop = math.min(east + 1, west + columns);
    for (var col = west; col < stop; col++) {
      (cells[col % columns] ??= []).add(s);
    }
  }

  bool contains(LatLng point) {
    final segments = cells[_column(point.longitude) % columns];
    if (segments == null) return false;
    final scale = math.cos(point.latitudeInRad);
    return segments.any((s) => s.near(point, scale));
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
