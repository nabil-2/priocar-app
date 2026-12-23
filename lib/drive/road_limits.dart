part of 'route.dart';

/// Only OSM posted limits are eligible. Valhalla's default, predicted and
/// live speeds describe traffic, not a sign. An unknown edge participates
/// in ambiguity checks so we cannot borrow the limit from the next street.
class _LimitEdge {
  const _LimitEdge(this.points, this.limit);
  final List<LatLng> points;
  final int? limit;
}

List<LatLng> _polyline6(String shape) {
  var offset = 0, lat = 0, lon = 0;
  int delta() {
    var value = 0;
    for (var shift = 0; shift <= 30 && offset < shape.length; shift += 5) {
      final code = shape.codeUnitAt(offset++) - 63;
      if (code < 0 || code > 63) throw const FormatException();
      value |= (code & 31) << shift;
      if (code < 32) return value.isOdd ? ~(value >> 1) : value >> 1;
    }
    throw const FormatException();
  }

  final points = <LatLng>[];
  while (offset < shape.length) {
    lat += delta();
    lon += delta();
    final p = LatLng(lat / 1e6, lon / 1e6);
    if (!_valid(p)) throw const FormatException();
    points.add(p);
  }
  return points;
}

class SpeedRoads {
  SpeedRoads._(this._edges);
  final List<_LimitEdge> _edges;

  factory SpeedRoads.fromLocate(List<dynamic> data) {
    final edges = <_LimitEdge>[];
    final seen = <(String, bool, int?)>{};
    for (final location in data.whereType<Map>()) {
      if (location['edges'] case final List matches) {
        for (final match in matches.whereType<Map>()) {
          if (match case {
            'edge': {'forward': bool forward, 'access': {'car': true}},
            'edge_info': {'shape': String encoded},
            'distance': num distance,
          }) {
            if (!(distance >= 0 && distance <= 105) ||
                encoded.length > 24000 ||
                encoded.isEmpty) {
              continue;
            }
            final info = match['edge_info'] as Map;
            final raw = info['speed_limit'];
            final limit =
                raw is int &&
                    raw > 0 &&
                    raw < 255 &&
                    info['conditional_speed_limits'] == null &&
                    info['conditional_speed_limit'] == null
                ? raw
                : null;
            if (!seen.add((encoded, forward, limit))) continue;
            try {
              final line = _polyline6(encoded);
              if (line.length >= 2) {
                edges.add(
                  _LimitEdge(forward ? line : line.reversed.toList(), limit),
                );
              }
            } on FormatException {
              continue;
            }
          }
        }
      }
    }
    return SpeedRoads._(edges);
  }

  /// Reject a plausible parallel road with a different value. At a junction
  /// a reliable bearing can rule out cross traffic or opposite carriageways.
  int? match(LatLng here, double accuracy, double? course) {
    if (!_valid(here) || !(accuracy > 0 && accuracy <= 16)) return null;
    final scale = 111320 * math.cos(here.latitudeInRad);
    final angle = course != null && course >= 0 && course < 360
        ? course * math.pi / 180
        : null;
    final east = angle == null ? 0.0 : math.sin(angle);
    final north = angle == null ? 0.0 : math.cos(angle);
    final maxGap = (accuracy + 3).clamp(7.0, 14.0);
    var best = double.infinity, conflict = double.infinity;
    int? chosen;
    for (final edge in _edges) {
      final line = edge.points;
      for (var i = 1; i < line.length; i++) {
        final a = line[i - 1], b = line[i];
        final x = _wrap(here.longitude - a.longitude) * scale;
        final y = (here.latitude - a.latitude) * 111320;
        final dx = _wrap(b.longitude - a.longitude) * scale;
        final dy = (b.latitude - a.latitude) * 111320;
        final squared = dx * dx + dy * dy;
        if (squared < .01) continue;
        final t = (x * dx + y * dy) / squared;
        final f = t.clamp(0.0, 1.0);
        final ex = x - f * dx, ey = y - f * dy;
        final gap = math.sqrt(ex * ex + ey * ey);
        if (gap > maxGap + 7) continue;
        if (angle != null &&
            (dx * east + dy * north) / math.sqrt(squared) < .64) {
          continue;
        }
        // Don't extend a limit past the end of the mapped road.
        if (t < 0 || t > 1) {
          if ((t - f).abs() * math.sqrt(squared) > 2.5) continue;
        }
        if (gap < best) {
          if (chosen != edge.limit) conflict = best;
          best = gap;
          chosen = edge.limit;
        } else if (chosen != edge.limit && gap < conflict) {
          conflict = gap;
        }
      }
    }
    if (best > maxGap || conflict <= best + (accuracy * .7).clamp(3, 7)) {
      return null;
    }
    return chosen;
  }
}

Future<SpeedRoads> _decodeRoads(Uint8List bytes, int count) => Isolate.run(() {
  final data = jsonDecode(utf8.decode(bytes));
  if (data is! List || data.length != count) throw const FormatException();
  return SpeedRoads.fromLocate(data);
});

/// One bounded in-memory patch of directed edges. Query rounded grid points,
/// never speed, heading, destination labels or a recorded location history.
/// All measurements and final road matching stay on the device.
class RoadLimits {
  RoadLimits(this._service);
  final RouteService _service;
  SpeedRoads? _roads;
  DateTime? _loaded, _attempt, _retry;
  LatLng? _center;
  bool _busy = false;
  int _revision = 0;
  bool _fresh(DateTime now) {
    final loaded = _loaded;
    return loaded != null &&
        !now.isBefore(loaded) &&
        now.difference(loaded) < const Duration(minutes: 15);
  }

  int? match(LatLng p, double accuracy, double? heading, DateTime now) =>
      _fresh(now) ? _roads?.match(p, accuracy, heading) : null;

  void reset() {
    _revision++;
    _center = null;
    _loaded = null;
    _attempt = null;
    _roads = null;
    _retry = null;
    _busy = false;
  }

  static List<LatLng> grid(LatLng p, List<LatLng>? route, double? course) {
    if (!_valid(p)) return const [];
    final points = <LatLng>{};
    void add(LatLng p) {
      if (_valid(p)) {
        points.add(
          LatLng(
            (p.latitude * 1000).round() / 1000,
            (p.longitude * 1000).round() / 1000,
          ),
        );
      }
    }

    add(p);
    const geo = DistanceHaversine(roundResult: false);
    if (route != null && route.length >= 2) {
      double seen = 0, next = 80;
      for (var i = 1; i < route.length && next <= 800 && i < 250; i++) {
        final a = route[i - 1], b = route[i], length = geo(a, b);
        while (next <= seen + length && next <= 800 && length > 0) {
          final t = (next - seen) / length;
          add(
            LatLng(
              a.latitude + t * (b.latitude - a.latitude),
              _wrap(a.longitude + t * _wrap(b.longitude - a.longitude)),
            ),
          );
          next += 95;
        }
        seen += length;
      }
    } else if (course != null && course >= 0 && course < 360) {
      for (final m in [90, 180, 270, 360]) {
        add(geo.offset(p, m.toDouble(), course > 180 ? course - 360 : course));
      }
    }
    final c = points.first;
    for (final bearing in [0, 90, 180, -90]) {
      add(geo.offset(c, 110, bearing.toDouble()));
    }
    return points.toList();
  }

  Future<bool> refresh(
    LatLng p,
    List<LatLng>? route,
    double? course,
    DateTime now,
  ) async {
    if (!_valid(p)) return false;
    // A wall-clock correction must not extend an old limit or freeze
    // refreshes until the previous time is reached again.
    if (_attempt?.isAfter(now) == true) reset();
    if (_busy || _retry?.isAfter(now) == true) return false;
    final old = _center;
    final onRoute = route != null && route.length >= 2;
    if (old != null && _fresh(now)) {
      final moved = _roadDistance(old, p);
      if (moved < 65 ||
          (moved < (onRoute ? 420 : 165) && match(p, 8, course, now) != null)) {
        return false;
      }
    }
    final revision = _revision;
    _busy = true;
    _attempt = now;
    try {
      final locations = grid(p, route, course);
      await RouteService._routing.wait(() => revision == _revision);
      if (_service.offline case final store?) {
        if (await store.policy() == LocalPolicy.local) return false;
      }
      if (_service._closed || revision != _revision) return false;
      final uri = Uri.https('valhalla1.openstreetmap.de', '/locate', {
        'json': jsonEncode({
          'locations': [
            for (final q in locations)
              {'lat': q.latitude, 'lon': q.longitude, 'radius': 90},
          ],
          'costing': 'auto',
          'verbose': true,
        }),
      });
      _retry = now.add(const Duration(seconds: 9));
      final response = await _service._client
          .get(
            uri,
            headers: {
              ...RouteService._headers,
              'X-Client-Id': 'de.nabil.priocar',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (_service._closed || revision != _revision) return false;
      if (response.statusCode != 200 || response.bodyBytes.length > 4000000) {
        throw const FormatException();
      }
      final roads = await _decodeRoads(response.bodyBytes, locations.length);
      if (_service._closed || revision != _revision) return false;
      _roads = roads;
      _center = p;
      _loaded = now;
      return true;
    } catch (_) {
      if (revision == _revision) _retry = now.add(const Duration(minutes: 1));
      return false;
    } finally {
      if (revision == _revision) _busy = false;
    }
  }
}
