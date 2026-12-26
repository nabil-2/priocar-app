part of 'route.dart';

typedef _Itinerary = ({DriveRoute route, List<double> arrivals});

const _roadDistance = DistanceHaversine(roundResult: false);
const _disconnected = RouteException(
  'Keine durchgehende Autoroute über alle Stopps gefunden.',
);

void _checkEndpoints(
  DriveRoute route,
  LatLng from,
  LatLng to, {
  bool first = true,
  bool last = true,
}) {
  final start = _roadDistance(route.points.first, from);
  final end = _roadDistance(route.points.last, to);
  // Only allow rounding noise at a join. Never invent a connecting segment
  // between parallel roads, opposite carriageways or disjoint offline areas.
  if (!start.isFinite ||
      (first
          ? !_trustedEnd(route._matchedStart, route.points.first, start, 120)
          : start > .5) ||
      !end.isFinite ||
      (last
          ? !_trustedEnd(route._matchedEnd, route.points.last, end, 150)
          : end > 100) ||
      !first && _roadDistance(from, route.points[1]) < .01) {
    throw _disconnected;
  }
}

_Step _stopNotice(double at, Place stop, String street) {
  final name = stop.name.split(',').first.trim();
  return (
    at: at,
    street: street,
    instruction: name.isEmpty ? 'Zwischenstopp' : 'Zwischenstopp · $name',
    type: 'notification',
    modifier: '',
  );
}

_Itinerary _onlineItinerary(
  Map<String, dynamic> response,
  LatLng here,
  List<Place> stops,
  RoutePreferences options,
) {
  if (response case {'code': 'Ok', 'routes': List routes}) {
    _Itinerary? best;
    for (final row in routes.whereType<Map>().take(3)) {
      try {
        final candidate = _parseItinerary(
          row,
          here,
          stops,
          response['waypoints'],
        );
        if (!options.shortest) return candidate;
        if (best == null ||
            candidate.route.totalMeters < best.route.totalMeters) {
          best = candidate;
        }
      } on RouteException {
        // A broken candidate cannot provide a partial itinerary.
      }
    }
    if (best != null) return best;
  }
  throw _disconnected;
}

_Itinerary _parseItinerary(
  Map row,
  LatLng here,
  List<Place> stops,
  Object? waypoints,
) {
  final legs = row['legs'];
  if (legs is! List || legs.length != stops.length) throw _disconnected;
  final route = DriveRoute.fromOsrm({
    'code': 'Ok',
    'routes': [row],
    'waypoints': waypoints,
  });
  _checkEndpoints(route, here, stops.last.point);

  // The decoder anchors each departure in travel order. Searching for the
  // nearest point to a POI would conflate two visits on a return journey.
  final steps = route._steps;
  final starts = [
    for (var i = 0; i < steps.length; i++)
      if (steps[i].type == 'depart') i,
  ];
  if (starts.length != stops.length ||
      starts.first != 0 ||
      steps.first.at != 0) {
    throw _disconnected;
  }
  final arrivals = <double>[];
  var vertex = 0;
  for (final (i, leg) in legs.indexed) {
    if (leg case {
      'steps': [
        {'maneuver': {'type': 'depart', 'location': final start}},
        ...,
        {'maneuver': {'type': 'arrive', 'location': final end}},
      ],
    }) {
      final last = i + 1 == stops.length;
      final at = last ? route.totalMeters : steps[starts[i + 1]].at;
      final endVertex = route._offsets.indexOf(at, vertex + 1);
      if (endVertex < 0 ||
          _point(start) != route.points[vertex] ||
          _point(end) != route.points[endVertex]) {
        throw _disconnected;
      }
      final length = at - route._offsets[vertex];
      final declared = leg['distance'];
      if (declared != null &&
          (declared is! num ||
              !declared.isFinite ||
              declared <= 0 ||
              (declared - length).abs() > math.max(25, length * .05))) {
        throw _disconnected;
      }
      if (!last) {
        final miss = _roadDistance(route.points[endVertex], stops[i].point);
        if (!miss.isFinite || miss > 100) throw _disconnected;
        final split = starts[i + 1];
        steps[split] = _stopNotice(at, stops[i], steps[split].street);
      }
      arrivals.add(at);
      vertex = endVertex;
    } else {
      throw _disconnected;
    }
  }
  return (route: route, arrivals: List<double>.unmodifiable(arrivals));
}

// Stitch already validated BRouter legs. Keep each provider's own distance
// scale and timing profile, including when a leg has only a total duration.
_Itinerary _joinItinerary(List<DriveRoute> legs, List<Place> stops) {
  final points = <LatLng>[];
  final offsets = <double>[];
  final steps = <_Step>[];
  final lanes = <_LanePoint>[];
  final crossings = <RoadCrossing>[];
  final forks = <RoadFork>[];
  final arrivals = <double>[];
  final profile = <({double at, double seconds})>[(at: 0, seconds: 0)];
  var meters = 0.0, elapsed = 0.0;
  var timed = true;
  for (final (i, leg) in legs.indexed) {
    final skip = i == 0 ? 0 : 1;
    points.addAll(leg.points.skip(skip));
    for (final offset in leg._offsets.skip(skip)) {
      offsets.add(meters + offset);
    }
    if (i > 0) {
      final first = leg._steps.firstOrNull;
      final street = first != null && first.at == 0 ? first.street : '';
      steps.add(_stopNotice(meters, stops[i - 1], street));
    }
    for (final step in leg._steps) {
      if (i > 0 && step.at == 0 && step.type == 'depart') continue;
      steps.add((
        at: meters + step.at,
        street: step.street,
        instruction: step.instruction,
        type: step.type,
        modifier: step.modifier,
      ));
    }
    for (final point in leg._lanePoints) {
      lanes.add((at: meters + point.at, lanes: point.lanes));
    }
    for (final f in leg.forks) {
      forks.add((
        at: meters + f.at,
        planned: f.planned,
        alternatives: f.alternatives,
      ));
    }
    for (final crossing in leg.classCrossings) {
      crossings.add((
        start: meters + crossing.start,
        end: meters + crossing.end,
        kind: crossing.kind,
        name: crossing.name,
      ));
    }
    final duration = leg.seconds;
    if (duration == null) timed = false;
    if (timed && duration != null) {
      for (final time in leg._profile.skip(1)) {
        profile.add((at: meters + time.at, seconds: elapsed + time.seconds));
      }
      elapsed += duration;
      if (leg._profile.isEmpty) {
        profile.add((at: meters + leg.totalMeters, seconds: elapsed));
      }
    }
    meters = offsets.last;
    arrivals.add(meters);
  }
  final route = DriveRoute._(
    List.unmodifiable(points),
    offsets,
    steps,
    timed ? elapsed : null,
    timed ? profile : const [],
    legs.every((leg) => leg.offline),
    lanes,
    List.unmodifiable(crossings),
    List.unmodifiable(forks),
  );
  return (route: route, arrivals: List<double>.unmodifiable(arrivals));
}
