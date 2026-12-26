part of 'route.dart';

// A longer gap needs an explicit road match from the router. This applies
// only at the two ends of the trip, never between two driving legs.
const _maxRoadAccess = 2000.0;

bool _trustedEnd(
  LatLng? matched,
  LatLng vertex,
  double distance,
  double usual,
) =>
    distance.isFinite &&
    (distance <= usual ||
        distance <= _maxRoadAccess &&
            matched != null &&
            _roadDistance(matched, vertex) <= 1.5);

LatLng? _roadPoint(Map<String, dynamic> response, {required bool last}) {
  final points = response['waypoints'];
  if (points is! List || points.length < 2) return null;
  final point = last ? points.last : points.first;
  return point is Map ? _point(point['location']) : null;
}

class _RoutingChanged extends RouteException {
  const _RoutingChanged() : super('Routenoptionen geändert. Bitte neu planen.');
}

// A courtyard can have just one road entrance. Both the GPS origin and
// the chosen road point then snap to it. Only a successful, zero-length
// driving response with both matches confirmed can omit the driving leg.
bool _alreadyAtEntrance(
  Map<String, dynamic> data,
  LatLng here,
  LatLng entrance,
) {
  if (_roadDistance(here, entrance) > _maxRoadAccess) return false;
  if (data case {
    'code': 'Ok',
    'routes': [
      {'distance': 0, 'geometry': {'coordinates': [final a, final b]}},
    ],
    'waypoints': [{'location': final first}, {'location': final last}],
  }) {
    for (final raw in [a, b, first, last]) {
      final p = _point(raw);
      if (p == null || _roadDistance(p, entrance) > .5) return false;
    }
    return true;
  }
  return false;
}

extension PlannedRoadEntrance on RouteService {
  /// Null is a verified zero-distance lead. Failures still throw.
  Future<DriveRoute?> roadApproach(
    LatLng here,
    LatLng entrance, {
    required LatLng firstStop,
    required bool Function() active,
  }) async => (await _directions(
    here,
    entrance,
    active: active,
    firstStop: firstStop,
  )).firstOrNull;

  // BRouter refuses zero-length legs, even between two identical matches.
  // Ask the *local* router for a real first leg and retain the original
  // planned geometry only if its verified entrance is the same.
  Future<bool> _sameLocalEntrance(
    LocalDirections store,
    LatLng here,
    LatLng entrance,
    LatLng firstStop,
    RoutePreferences options,
    bool Function() current,
  ) async {
    if (!current() ||
        !_valid(firstStop) ||
        _roadDistance(here, entrance) > _maxRoadAccess) {
      return false;
    }
    try {
      final data = await _localRoute(store, here, firstStop, options);
      if (!current()) return false;
      final matched = _roadPoint(data, last: false);
      if (matched == null || _roadDistance(matched, entrance) > .5) {
        return false;
      }
      final route = DriveRoute.fromOsrm({...data, 'offline': true});
      _checkEndpoints(route, here, firstStop);
      return _roadDistance(route.points.first, entrance) <= .5;
    } on RouteException {
      return false;
    }
  }
}

extension _FindRoad on RouteService {
  /// Only retry a road matching failure. Keep the same host, car profile,
  /// request pacing, privacy controls and offline fallback time budget.
  Future<Map<String, dynamic>> _roadRequest(
    Uri original,
    List<LatLng> points,
    Stopwatch? budget,
    RoutePreferences options, {
    bool alternatives = false,
    bool Function()? active,
  }) async {
    bool current() =>
        !_closed && preferences.bits == options.bits && active?.call() != false;
    Future<Map<String, dynamic>> request(Uri uri) async {
      try {
        final response = await _get(
          uri,
          RouteService._routing,
          budget,
          active: current,
        );
        if (!current()) throw const _RoutingChanged();
        return response;
      } on _Superseded {
        throw const _RoutingChanged();
      }
    }

    final raw = await request(original);
    if (raw['code'] == 'Ok') return raw;
    final error = _text(raw['message']);
    final noSegment = raw['code'] == 'NoSegment';
    // A generic HTTP 200 without routing diagnostics can be a malformed
    // envelope. Let the usual validation and local fallback handle it.
    final noRoute =
        raw['code'] == 'NoRoute' &&
        (raw['rejected'] == true || error.isNotEmpty);
    if (options.bits != 0) {
      if (!noSegment &&
          !noRoute &&
          !const {170, 171, 442}.contains(raw['error_code'])) {
        return raw;
      }
      return request(options.directions(points, alternatives, widen: true));
    }
    if (!noSegment && !noRoute) return raw;
    int? missingIndex(String message) => int.tryParse(
      RegExp(r'coordinate (\d+)').firstMatch(message)?.group(1) ?? '',
    );
    final failure = missingIndex(error);
    if (failure != null && failure != 0 && failure != points.length - 1) {
      return raw;
    }

    Future<List<LatLng>> nearby(LatLng p) async {
      final coords =
          '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';
      final reply = await request(
        Uri.https(original.host, '/routed-car/nearest/v1/driving/$coords', {
          'number': '4',
        }),
      );
      final result = <LatLng>[];
      if (reply case {'code': 'Ok', 'waypoints': List hits}) {
        for (final hit in hits.whereType<Map>().take(4)) {
          final q = _point(hit['location']);
          if (q == null) continue;
          final gap = _roadDistance(p, q);
          if (!gap.isFinite ||
              gap > _maxRoadAccess ||
              gap < 1 ||
              result.any((v) => _roadDistance(q, v) < 1)) {
            continue;
          }
          result.add(q);
        }
      }
      result.sort((a, b) => _roadDistance(p, a).compareTo(_roadDistance(p, b)));
      return result;
    }

    // Only a complete driving route can promote a candidate. Do not retry
    // every combination of nearby roads when a destination is unreachable.
    final starts = failure == null || failure == 0
        ? await nearby(points.first)
        : <LatLng>[];
    final ends = failure == null || failure == points.length - 1
        ? await nearby(points.last)
        : <LatLng>[];
    for (
      var i = 0;
      i < math.min(2, math.max(starts.length, ends.length));
      i++
    ) {
      if (!current()) throw const _RoutingChanged();
      final via = List<LatLng>.of(points);
      if (starts.isNotEmpty) via[0] = starts[math.min(starts.length - 1, i)];
      if (ends.isNotEmpty) {
        via[via.length - 1] = ends[math.min(ends.length - 1, i)];
      }
      final attempt = await request(_roadUri(via, alternatives: alternatives));
      if (attempt['code'] == 'Ok') return attempt;
      if (!const {'NoRoute', 'NoSegment'}.contains(attempt['code'])) break;
      // OSRM reports one unmatched coordinate at a time. When the first
      // retry uncovers the other end, keep the already accepted match.
      // Use the second and last retry only, never relocate a via point.
      if (attempt['code'] == 'NoSegment') {
        final index = missingIndex(_text(attempt['message']));
        if (index != null && index != 0 && index != points.length - 1) break;
        if (i == 0 && failure != null && index != null && index != failure) {
          final options = await nearby(points[index]);
          if (options.isEmpty) break;
          via[index] = options.first;
          return request(_roadUri(via, alternatives: alternatives));
        }
      }
    }
    return raw;
  }
}

extension RouteApproach on DriveRoute {
  /// Preserve the user's exact selected geometry after reaching its start.
  /// A router may snap to a different carriageway. In that case the caller
  /// must request a continuous route instead of inventing a connecting line.
  DriveRoute? withApproach(DriveRoute lead, Place start, Place goal) {
    if (lead.offline != offline ||
        _roadDistance(lead.points.last, points.first) > .5 ||
        _roadDistance(lead.points.last, points[1]) < .01) {
      return null;
    }
    return _joinItinerary([lead, this], [start, goal]).route;
  }
}

/// Access connectors are display-only. The GPS point and the route polyline
/// remain independent, including their times and road distances.
typedef RoadAccess = ({LatLng point, LatLng road});

extension RouteEnds on DriveRoute {
  RoadAccess? _access(LatLng? original, LatLng road) {
    if (original == null || !_valid(original)) return null;
    final distance = _roadDistance(original, road);
    return distance >= 10 && distance <= _maxRoadAccess
        ? (point: original, road: road)
        : null;
  }

  ({RoadAccess? start, RoadAccess? end}) access(LatLng? origin, LatLng? goal) =>
      (start: _access(origin, points.first), end: _access(goal, points.last));
}

extension RoadAccessWire on ({RoadAccess? start, RoadAccess? end}) {
  List<Float64List> get wire => [
    for (final arc in [start, end].nonNulls)
      Float64List.fromList([
        arc.point.latitude,
        arc.point.longitude,
        arc.road.latitude,
        arc.road.longitude,
      ]),
  ];
}
