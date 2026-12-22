import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

/// One motor-vehicle movement through a junction. Several connections may
/// share a signal group, but the same group name recurs at other junctions.
class Lane {
  final int stream;
  final String junction, connection, ingress, egress, group, name;
  final LatLng stop, approach, departure, exit;

  Lane._(List<dynamic> row, Map<String, dynamic> names)
    : stream = row[0] as int,
      junction = row[1] as String,
      connection = row[2] as String,
      ingress = row[3] as String,
      egress = row[4] as String,
      group = row[5] as String,
      name = names[row[1]] as String? ?? 'LSA ${row[1]}',
      stop = _coordinate(row, 6),
      approach = _coordinate(row, 8),
      departure = _coordinate(row, 10),
      exit = _coordinate(row, 12);

  // The city publishes GeoJSON in longitude, latitude order.
  static LatLng _coordinate(List<dynamic> row, int i) =>
      LatLng((row[i + 1] as num).toDouble(), (row[i] as num).toDouble());

  bool _sameSignal(Lane other) =>
      junction == other.junction && group == other.group;
}

class Approach {
  final Lane lane;
  final double meters;

  /// A tie broken with the driver's current intent is for display only.
  final bool usesIndicator;
  const Approach(this.lane, this.meters, {this.usesIndicator = false});
}

class LaneCatalog {
  final List<Lane> lanes;
  final String area;
  final Map<String, String> borderAreas;
  LaneCatalog._(this.lanes, this.area, this.borderAreas);

  String areaOf(Lane lane) => borderAreas[lane.junction] ?? area;

  // A city boundary or rectangular region says nothing about whether a
  // monitored motor-vehicle signal is actually in range of the car.
  bool hasLocalSignal(LatLng here) {
    if (!_valid(here)) return false;
    final scale = math.cos(here.latitude * math.pi / 180);
    for (final lane in lanes) {
      final dy = (lane.stop.latitude - here.latitude) * 111195;
      if (dy.abs() > 250) continue;
      final dx = (lane.stop.longitude - here.longitude) * 111195 * scale;
      if (dx * dx + dy * dy <= 250 * 250) return true;
    }
    return false;
  }

  factory LaneCatalog.fromJson(Map<String, dynamic> json) {
    if ((json['version'] ?? 1) != 1) {
      throw const FormatException('Unknown lane catalogue version');
    }
    final names = json['names'] as Map<String, dynamic>? ?? const {};
    final rows = json['lanes'] as List<dynamic>;
    return LaneCatalog._(
      List.unmodifiable(rows.map((row) => Lane._(row as List<dynamic>, names))),
      json['area'] as String? ?? 'Hamburg',
      Map<String, String>.unmodifiable(
        (json['borderAreas'] as Map? ?? const {}).cast<String, String>(),
      ),
    );
  }

  static double? _matchMovement(
    Lane lane,
    _Path path,
    _XY Function(LatLng) local,
    ({double offset, double miss}) hit,
  ) {
    final stop = local(lane.stop);
    final incoming = stop - local(lane.approach);
    if (incoming.magnitude < 2) return null;
    final onLine = path.at(hit.offset);
    final before = path.at(hit.offset - 15);
    if (!_aligned(onLine - before, incoming, 0.84)) return null;

    // A road may approach the stop, then turn away. Require evidence
    // that the route actually continues through this movement.
    final departure = local(lane.departure);
    final after = path.at(hit.offset + stop.distanceTo(departure));
    if (!_aligned(after - onLine, departure - stop, 0.68) ||
        after.distanceTo(departure) > 11 ||
        (after - onLine).magnitude <
            math.min(8, stop.distanceTo(departure) * 0.8)) {
      return null;
    }
    // Some turns only diverge midway through a junction. Check where
    // the route exits as well, without matching a much later revisit.
    final exit = local(lane.exit);
    final span = exit.distanceTo(stop);
    final outgoing = path.nearest(
      exit,
      from: hit.offset,
      until: hit.offset + span * 2 + 12,
    );
    if (outgoing.miss > 12 || outgoing.offset - hit.offset < span * 0.5) {
      return null;
    }

    return hit.miss + after.distanceTo(departure) + outgoing.miss;
  }

  late final _byLatitude = [...lanes]
    ..sort((a, b) => a.stop.latitude.compareTo(b.stop.latitude));

  /// Survey the actual polyline. A null lane is a known stop line whose
  /// signal group could not be resolved. Do not silently skip over one in
  /// order to produce a more attractive green wave or route comparison.
  List<RouteLight> alongRoute(List<LatLng> route, {double limit = 60000}) {
    if (route.length < 2 ||
        !_valid(route.first) ||
        !limit.isFinite ||
        limit <= 0 ||
        limit > 60000) {
      return const [];
    }
    final origin = route.first;
    const north = 111195.0;
    final east = north * math.cos(origin.latitude * math.pi / 180);
    _XY local(LatLng p) => _XY(
      (p.longitude - origin.longitude) * east,
      (p.latitude - origin.latitude) * north,
    );
    final path = _Path.from(route, local, limit: limit + 300);
    if (path == null) return const [];
    final hits = <({Lane lane, double offset, double? error})>[];
    // Each window uses the latitude index and a small range of route
    // segments. This also keeps two passes through a junction distinct.
    final end = math.min(limit, path.offsets.last);
    for (double start = 0; start < end; start += 300) {
      final until = math.min(start + 300, end);
      final center = path.at((start + until) * .5);
      final radius = (until - start) * .5 + 14;
      final south = origin.latitude + (center.y - radius) / north;
      final top = origin.latitude + (center.y + radius) / north;
      int low = 0, high = _byLatitude.length;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (_byLatitude[mid].stop.latitude < south) {
          low = mid + 1;
        } else {
          high = mid;
        }
      }
      for (int i = low; i < _byLatitude.length; i++) {
        final lane = _byLatitude[i];
        if (lane.stop.latitude > top) break;
        final stop = local(lane.stop);
        if ((stop.x - center.x).abs() > radius) continue;
        final hit = path.nearest(
          stop,
          from: math.max(0, start - 15),
          until: until + 15,
        );
        if (hit.offset < .5 ||
            hit.offset < start ||
            hit.offset >= until ||
            hit.miss > 11) {
          continue;
        }
        final before = path.at(hit.offset) - path.at(hit.offset - 15);
        if (!_aligned(before, stop - local(lane.approach), .84)) continue;
        hits.add((
          lane: lane,
          offset: hit.offset,
          error: _matchMovement(lane, path, local, hit),
        ));
      }
    }
    hits.sort((a, b) => a.offset.compareTo(b.offset));
    final result = <RouteLight>[];
    for (int i = 0; i < hits.length;) {
      final at = hits[i].offset;
      Lane? best;
      double error = double.infinity;
      double offset = at;
      var ambiguous = false;
      while (i < hits.length && hits[i].offset <= at + 20) {
        final h = hits[i++];
        final score = h.error;
        if (score == null) continue;
        if (best != null && !best._sameSignal(h.lane)) ambiguous = true;
        if (score < error || (score == error && h.lane.stream < best!.stream)) {
          best = h.lane;
          error = score;
          offset = h.offset;
        }
      }
      final previous = result.lastOrNull;
      if (best != null &&
          !ambiguous &&
          previous != null &&
          previous.lane?._sameSignal(best) == true &&
          offset - previous.meters < 65) {
        continue;
      }
      result.add((meters: offset, lane: ambiguous ? null : best));
    }
    return result;
  }

  /// Pick the first unambiguous approach ahead. [heading] is degrees
  /// clockwise from true north. A supplied [route] starts at the current
  /// position and contains only future geometry. An unusable route never
  /// silently falls back to a guess based on heading alone. [indicators]
  /// must be the current reading (1 left, 2 right) or zero when expired.
  /// The catalogue never retains a hint between fixes.
  Approach? match(
    LatLng here,
    double heading, {
    List<LatLng>? route,
    int indicators = 0,
  }) {
    if (!_valid(here) || !heading.isFinite || heading < 0 || heading > 360) {
      return null;
    }
    final radians = heading * math.pi / 180;
    final forward = _XY(math.sin(radians), math.cos(radians));
    // Local east/north metres. Only the next few hundred metres are relevant.
    const metresPerDegree = 111195.0;
    final scale = metresPerDegree * math.cos(here.latitude * math.pi / 180);
    _XY local(LatLng p) => _XY(
      (p.longitude - here.longitude) * scale,
      (p.latitude - here.latitude) * metresPerDegree,
    );

    final path = route == null ? null : _Path.from(route, local);
    if (route != null &&
        (path == null ||
            !_aligned(path.at(12) - path.points.first, forward, 0.70))) {
      return null;
    }

    final candidates = <_Candidate>[];
    for (final lane in lanes) {
      if ((lane.stop.latitude - here.latitude).abs() > 0.003) continue;
      final stop = local(lane.stop);
      final distance = stop.magnitude;
      if (distance > 250 || distance < 0.5 || _dot(forward, stop) <= 0) {
        continue;
      }
      final incoming = stop - local(lane.approach);
      if (incoming.magnitude < 2) continue;
      if (path == null) {
        // Require the car to lie near the extended lane centreline AND
        // the stop to be on the vehicle's forward course.
        if (!_aligned(incoming, forward, 0.92) || _dot(stop, incoming) <= 0) {
          continue;
        }
        final lateral = _cross(stop, incoming).abs() / incoming.magnitude;
        final miss = _cross(stop, forward).abs();
        if (lateral > 11 || miss > 9 + distance * 0.06) continue;
        candidates.add((
          approach: Approach(lane, distance),
          error: lateral + miss,
        ));
      } else {
        final hit = path.nearest(stop);
        if (hit.offset < 0.5 || hit.offset > 250 || hit.miss > 11) continue;
        final error = _matchMovement(lane, path, local, hit);
        if (error == null) continue;
        candidates.add((approach: Approach(lane, hit.offset), error: error));
      }
    }
    if (candidates.isEmpty) return null;

    // Lane-level GPS precision is not assumed. Different movements at
    // nearly the same stop are interchangeable only under the same signal.
    candidates.sort((a, b) => a.approach.meters.compareTo(b.approach.meters));
    var best = candidates.first;
    final near = best.approach.meters + 20;
    for (final next in candidates.skip(1)) {
      if (next.approach.meters > near) break;
      if (!best.approach.lane._sameSignal(next.approach.lane)) {
        if (route != null || (indicators != 1 && indicators != 2)) return null;
        return _indicated(
          candidates.takeWhile((c) => c.approach.meters <= near),
          indicators,
          forward,
          local,
        );
      }
      if (next.error < best.error ||
          (next.error == best.error &&
              next.approach.lane.stream < best.approach.lane.stream)) {
        best = next;
      }
    }
    return best.approach;
  }

  // Only break a tie at one stop line. A second junction, an offset fork,
  // or multiple signal groups serving the same turn remain unresolved.
  static Approach? _indicated(
    Iterable<_Candidate> nearby,
    int indicators,
    _XY forward,
    _XY Function(LatLng) local,
  ) {
    final first = nearby.first.approach.lane;
    final line = local(first.stop);
    final axis = line - local(first.approach);
    final groups = <String>{};
    _Candidate? selected;
    double bestLateral = double.infinity, selectedLateral = double.infinity;
    for (final candidate in nearby) {
      final lane = candidate.approach.lane;
      final stop = local(lane.stop);
      final incoming = stop - local(lane.approach);
      groups.add(lane.group);
      if (lane.junction != first.junction ||
          lane.group.isEmpty ||
          groups.length > 2 ||
          candidate.approach.meters > 100 ||
          line.distanceTo(stop) > 10 ||
          !_aligned(axis, incoming, .97) ||
          !_aligned(incoming, forward, .97)) {
        return null;
      }
      final lateral = _cross(stop, incoming).abs() / incoming.magnitude;
      bestLateral = math.min(bestLateral, lateral);
      final turn = _movement(
        incoming,
        stop,
        local(lane.departure),
        local(lane.exit),
      );
      if (turn == null) return null;
      if (turn != indicators) continue;
      if (selected != null) {
        if (!selected.approach.lane._sameSignal(lane)) return null;
        if (candidate.error > selected.error ||
            (candidate.error == selected.error &&
                lane.stream >= selected.approach.lane.stream)) {
          continue;
        }
      }
      selected = candidate;
      selectedLateral = lateral;
    }
    // The chosen ingress must fit the measured position independently.
    // Do not jump across a whole lane just because a blinker is on.
    if (selected == null ||
        selectedLateral > 4 ||
        selectedLateral > bestLateral + 2.5) {
      return null;
    }
    final approach = selected.approach;
    return Approach(approach.lane, approach.meters, usesIndicator: true);
  }

  // Signed angles in local east/north metres. A turn must be apparent
  // both in the exit's position and in the outgoing direction. Shallow
  // forks, reversals and contradictory geometry cannot disambiguate a light.
  static int? _movement(_XY incoming, _XY stop, _XY departure, _XY exit) {
    final crossing = exit - stop;
    final leaving = exit - departure;
    if (incoming.magnitude < 5 ||
        (departure - stop).magnitude < 5 ||
        crossing.magnitude < 10 ||
        leaving.magnitude < 5) {
      return null;
    }
    double angle(_XY v) =>
        math.atan2(_cross(incoming, v), _dot(incoming, v)) * 180 / math.pi;
    final net = angle(crossing);
    final end = angle(leaving);
    final start = angle(departure - stop);
    if (net.abs() <= 20 && end.abs() <= 20 && start.abs() <= 20) return 0;
    if (net.abs() < 25 ||
        net.abs() > 125 ||
        end.abs() < 45 ||
        end.abs() > 135 ||
        net.sign != end.sign ||
        start * net.sign < -10 ||
        start.abs() > 120) {
      return null;
    }
    return net > 0 ? 1 : 2;
  }
}

typedef RouteLight = ({double meters, Lane? lane});

typedef _Candidate = ({Approach approach, double error});
typedef _XY = math.Point<double>;

bool _valid(LatLng p) => p.longitude.abs() <= 180 && p.latitude.abs() <= 90;

double _dot(_XY a, _XY b) => a.x * b.x + a.y * b.y;
double _cross(_XY a, _XY b) => a.x * b.y - a.y * b.x;
bool _aligned(_XY a, _XY b, double cosine) =>
    _dot(a, b) > cosine * a.magnitude * b.magnitude;

class _Path {
  _Path(_XY start) : points = [start];

  final List<_XY> points;
  final List<double> offsets = [0];

  static _Path? from(
    List<LatLng> route,
    _XY Function(LatLng) local, {
    double limit = 730,
  }) {
    if (route.length < 2 ||
        !_valid(route.first) ||
        local(route.first).magnitude > 15) {
      return null;
    }
    // Start at the projection on the road. Connecting the raw GPS fix to
    // the next vertex can invent a diagonal segment across a parallel lane.
    final path = _Path(local(route.first));
    for (final coord in route.skip(1)) {
      if (!_valid(coord)) return null;
      final next = local(coord);
      final gap = next.distanceTo(path.points.last);
      if (gap < 0.1) continue;
      path.points.add(next);
      path.offsets.add(path.offsets.last + gap);
      if (path.offsets.last > limit) break;
    }
    return path.points.length > 1 ? path : null;
  }

  int _segment(double from) {
    if (from <= 0) return 1;
    int a = 1, b = offsets.length;
    while (a < b) {
      final mid = (a + b) ~/ 2;
      if (offsets[mid] < from) {
        a = mid + 1;
      } else {
        b = mid;
      }
    }
    return a;
  }

  _XY at(double offset) {
    if (offset <= 0) return points.first;
    final i = _segment(offset);
    if (i < points.length) {
      final fraction =
          (offset - offsets[i - 1]) / (offsets[i] - offsets[i - 1]);
      return points[i - 1] + (points[i] - points[i - 1]) * fraction;
    }
    return points.last;
  }

  ({double offset, double miss}) nearest(
    _XY point, {
    double from = 0,
    double until = 260,
  }) {
    double offset = 0, miss = double.infinity;
    for (int i = _segment(from); i < points.length; i++) {
      final start = offsets[i - 1];
      if (start >= until) break;
      if (offsets[i] <= from) continue;
      final length = offsets[i] - start;
      final a = points[i - 1], segment = points[i] - a;
      final along = (start + _dot(point - a, segment) / length).clamp(
        math.max(from, start),
        math.min(until, offsets[i]),
      );
      final distance = point.distanceTo(
        a + segment * ((along - start) / length),
      );
      if (distance < miss) {
        offset = along.toDouble();
        miss = distance;
      }
    }
    return (offset: offset, miss: miss);
  }
}
