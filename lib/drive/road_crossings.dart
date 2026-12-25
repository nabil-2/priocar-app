import 'dart:math' as math;

import 'hamburg_crossings.dart';
import 'route.dart';

// Local tangent plane at Hamburg. The short matching distances below are
// independent of the router's distance scale and the live progress cursor.
const _east = 66100.0, _north = 111195.0;
const _tolerance = 3.5;
const _cell = 120.0;

class _Edge {
  _Edge(this.kind, this.name, this.oneWay, this.x, this.y, this.u, this.v);

  final String kind, name;
  final bool oneWay;
  final double x, y, u, v;
  late final dx = u - x, dy = v - y;
  late final length = math.sqrt(dx * dx + dy * dy);
  late final first = ((math.min(y, v) - _tolerance) / _cell).floor();
  late final last = ((math.max(y, v) + _tolerance) / _cell).floor();
}

// Most road segments intersect just one latitude band. Each contains only
// a few crossing edges, so distant trips need no geometry comparisons.
final _bands = () {
  final bands = <int, List<_Edge>>{};
  for (final (_, kind, name, oneWay, vertices) in hamburgCrossings) {
    for (var i = 1; i < vertices.length; i++) {
      final a = vertices[i - 1], b = vertices[i];
      if (a == b) continue;
      final edge = _Edge(
        kind,
        name,
        oneWay,
        a.$2 * _east / 1e6,
        a.$1 * _north / 1e6,
        b.$2 * _east / 1e6,
        b.$1 * _north / 1e6,
      );
      for (var row = edge.first; row <= edge.last; row++) {
        (bands[row] ??= []).add(edge);
      }
    }
  }
  return bands;
}();

List<RoadCrossing> _local(DriveRoute route) {
  final hits = <RoadCrossing>[];
  for (var i = 1; i < route.points.length; i++) {
    final a = route.points[i - 1], b = route.points[i];
    if (math.max(a.latitude, b.latitude) < 53.3 ||
        math.min(a.latitude, b.latitude) > 53.8 ||
        math.max(a.longitude, b.longitude) < 9.6 ||
        math.min(a.longitude, b.longitude) > 10.4 ||
        (a.longitude - b.longitude).abs() > 180) {
      continue;
    }
    final x = a.longitude * _east, y = a.latitude * _north;
    final u = b.longitude * _east, v = b.latitude * _north;
    final left = math.min(x, u) - _tolerance;
    final right = math.max(x, u) + _tolerance;
    final first = (math.max(math.min(y, v), 53.3 * _north) / _cell).floor();
    final last = (math.min(math.max(y, v), 53.8 * _north) / _cell).floor();
    final dx = u - x, dy = v - y;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length == 0) continue;
    for (var row = first; row <= last; row++) {
      final candidates = _bands[row];
      if (candidates == null) continue;
      for (final edge in candidates) {
        if (row != math.max(first, edge.first) ||
            math.max(edge.x, edge.u) < left ||
            math.min(edge.x, edge.u) > right) {
          continue;
        }
        // A street passing across a tunnel mouth or over the tunnel is
        // insufficient. Require matching direction and both ends of the
        // overlap to lie beside the mapped centreline.
        final cosine = (dx * edge.dx + dy * edge.dy) / (length * edge.length);
        if ((edge.oneWay ? cosine : cosine.abs()) < .98) continue;
        final p = ((edge.x - x) * dx + (edge.y - y) * dy) / (length * length);
        final q = ((edge.u - x) * dx + (edge.v - y) * dy) / (length * length);
        final from = math.max(0.0, math.min(p, q));
        final to = math.min(1.0, math.max(p, q));
        if (to <= from) continue;
        double error(double t) =>
            ((x + t * dx - edge.x) * edge.dy - (y + t * dy - edge.y) * edge.dx)
                .abs() /
            edge.length;
        if (error(from) > _tolerance || error(to) > _tolerance) continue;
        final base = route.offsetAtVertex(i - 1);
        final span = route.offsetAtVertex(i) - base;
        hits.add((
          start: base + span * from,
          end: base + span * to,
          kind: edge.kind,
          name: edge.name,
        ));
      }
    }
  }
  return _merge(hits).where((hit) => hit.end - hit.start >= 12).toList();
}

List<RoadCrossing> _merge(List<RoadCrossing> hits) {
  final result = <RoadCrossing>[];
  hits.sort((a, b) => a.start.compareTo(b.start));
  final latest = <(String, String), int>{};
  for (final hit in hits) {
    final key = (hit.kind, hit.name);
    final index = latest[key];
    if (index != null && hit.start <= result[index].end + 1) {
      final old = result[index];
      result[index] = (
        start: old.start,
        end: math.max(old.end, hit.end),
        kind: hit.kind,
        name: hit.name,
      );
    } else {
      latest[key] = result.length;
      result.add(hit);
    }
  }
  return result;
}

/// Confirmed stretches along the original line in travel order. Prefer the
/// local structure name over a duplicate provider road class. Missing data
/// does not establish that a route is free of tunnels or tolls.
List<RoadCrossing> roadCrossings(DriveRoute route) {
  final local = _local(route);
  if (route.classCrossings.isEmpty) return local;
  return _merge([
    ...local,
    for (final mark in route.classCrossings)
      if (!local.any(
        (hit) =>
            hit.kind == mark.kind &&
            hit.start < mark.end &&
            hit.end > mark.start,
      ))
        mark,
  ]);
}
