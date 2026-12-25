import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:isolate';

import 'package:latlong2/latlong.dart' show LatLng;
import 'route.dart';
import 'traffic_match.dart';

typedef _Edge = ({
  double x,
  double y,
  double dx,
  double dy,
  double norm,
  int level,
  bool directed,
  int stamp,
  int expires,
});

Future<List<RouteTraffic?>> computeCity(
  ({
    LatLng origin,
    List<Object?> lines,
    DateTime at,
    List<DriveRoute> routes,
    DriveRoute partial,
    double start,
  })
  job,
) => Isolate.run(() {
  final flow = CityTraffic(job.origin, job.lines, job.at);
  return [
    for (final route in job.routes)
      flow.match(route, job.at, start: route == job.partial ? job.start : 0),
  ];
});

/// Local interpretation of the same observations as the municipal map layer.
/// Providers supply flow classes, not an ETA. Do not assign a speed at a
/// crossing, across lanes with conflicting measurements or to unmapped roads.
class CityTraffic {
  CityTraffic(this.center, List<Object?> lines, DateTime now) {
    final ms = now.millisecondsSinceEpoch;
    var inserted = 0;
    for (final row in lines.take(6000)) {
      if (row case {
        'source': final String city,
        'level': final int level,
        'noticedAt': final int stamp,
        'expiresAt': final int expires,
        'points': final Float64List line,
        'directed': final bool directed,
      }) {
        if (city.isEmpty ||
            city.length > 32 ||
            level < 0 ||
            level > 2 ||
            stamp > ms + 30000 ||
            stamp < ms - 1200000 ||
            expires <= ms ||
            line.length < 4 ||
            line.length.isOdd) {
          continue;
        }
        source ??= city;
        if (city != source) continue;
        for (var i = 2; i < line.length; i += 2) {
          final x = (line[i - 1] - center.longitude) * _width;
          final y = (line[i - 2] - center.latitude) * 111320;
          final dx = (line[i + 1] - line[i - 1]) * _width;
          final dy = (line[i] - line[i - 2]) * 111320;
          final norm = dx * dx + dy * dy;
          if (!(norm >= .01 &&
              norm < 25000000 &&
              x.abs() < 30000 &&
              y.abs() < 30000)) {
            continue;
          }
          final edge = (
            x: x,
            y: y,
            dx: dx,
            dy: dy,
            norm: norm,
            level: level,
            directed: directed,
            stamp: stamp,
            expires: expires,
          );
          final count = (math.sqrt(norm) / 30).ceil();
          for (var j = 0; j <= count; j++) {
            final key = (_cell(x + dx * j / count), _cell(y + dy * j / count));
            final bucket = _grid.putIfAbsent(key, () => []);
            if (bucket.isNotEmpty && bucket.last == edge) continue;
            bucket.add(edge);
            if (++inserted >= 160000) return;
          }
        }
      }
    }
  }

  final LatLng center;
  late final double _width = 111320 * math.cos(center.latitudeInRad);
  final _grid = <(int, int), List<_Edge>>{};
  String? source;
  int _cell(double value) => (value / 45).floor();

  _Edge? _lookup(LatLng a, LatLng b) {
    final vx = (b.longitude - a.longitude) * _width,
        vy = (b.latitude - a.latitude) * 111320;
    final x = (a.longitude - center.longitude) * _width + vx / 2;
    final y = (a.latitude - center.latitude) * 111320 + vy / 2;
    final norm = vx * vx + vy * vy;
    if (norm < 1) return null;
    final ix = _cell(x), iy = _cell(y);
    _Edge? match;
    var best = 64.0, conflict = double.infinity;
    for (var i = ix - 1; i <= ix + 1; i++) {
      for (var j = iy - 1; j <= iy + 1; j++) {
        final edges = _grid[(i, j)];
        if (edges == null) continue;
        for (final e in edges) {
          final dot = vx * e.dx + vy * e.dy;
          if (dot * dot < norm * e.norm * .86 || e.directed && dot < 0) {
            continue;
          }
          final sx = x - e.x, sy = y - e.y;
          final t = ((sx * e.dx + sy * e.dy) / e.norm).clamp(0, 1);
          final dx = sx - t * e.dx, dy = sy - t * e.dy;
          final distance = dx * dx + dy * dy;
          if (match != null && match.level != e.level) {
            conflict = math.min(conflict, math.max(best, distance));
          }
          if (distance < best) {
            best = distance;
            match = e;
          }
        }
      }
    }
    return conflict <= best + 16 ? null : match;
  }

  RouteTraffic? match(DriveRoute route, DateTime at, {double start = 0}) {
    if (source == null ||
        _grid.isEmpty ||
        route.seconds == null ||
        start >= route.totalMeters) {
      return null;
    }
    final sections = <RoadSection>[];
    var expires = at.millisecondsSinceEpoch + 120000;
    var stamp = at.millisecondsSinceEpoch;
    final until = math.min(start + 16000, route.totalMeters);
    var a = route.positionAt(start);
    for (var from = start; from < until; from += 15) {
      final to = math.min(until, from + 15), b = route.positionAt(to);
      final match = _lookup(a, b);
      a = b;
      if (match == null) continue;
      stamp = math.min(stamp, match.stamp);
      expires = math.min(expires, match.expires);
      final old = sections.lastOrNull;
      if (old != null && old.end == from && old.level == match.level) {
        sections.last = RoadSection(old.start, to, old.level);
      } else {
        sections.add(RoadSection(from, to, match.level));
      }
    }
    sections.removeWhere((s) => s.end - s.start < 30);
    if (sections.isEmpty) return null;
    final base = route.seconds! - (route.secondsAt(start) ?? 0);
    if (base <= 0) return null;
    final delay = cityDelay(route, sections, start);
    return RouteTraffic(
      route: route,
      at: at,
      start: start,
      seconds: base + delay,
      reference: base,
      sections: sections,
      source: '$source · Schätzung',
      observed: DateTime.fromMillisecondsSinceEpoch(stamp, isUtc: true),
      expires: DateTime.fromMillisecondsSinceEpoch(expires, isUtc: true),
    );
  }
}
