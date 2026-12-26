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

_Step _stopNotice(double at, Place stop, String street, String ref) {
  final name = stop.name.split(',').first.trim();
  final kind = stop.fuelStop
      ? 'Tankstopp'
      : stop.chargingStop
      ? 'Ladestopp'
      : stop.parkingStop
      ? 'Parkstopp'
      : 'Zwischenstopp';
  return (
    at: at,
    street: street,
    ref: ref,
    instruction: name.isEmpty ? kind : '$kind · $name',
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

// OSRM can trim the end of one step and start the next at an adjacent
// vertex (< 1 m), while BOTH maneuvers still name the same snapped stop.
// Only reconcile that metadata on a single, fully witnessed road line.
// Do not splice paths or look for a "nearest" point on another visit.
Map _alignedStops(Map row, Object? waypoints) {
  final original = row['legs'];
  if (original is! List ||
      original.length < 2 ||
      original.length > 10 ||
      waypoints is! List ||
      waypoints.length != original.length + 1) {
    return row;
  }
  final geometry = row['geometry'];
  if (geometry is! Map || geometry['coordinates'] is! List) return row;
  final overview = geometry['coordinates'] as List;
  final legs = List<Object?>.of(original);
  List? path(Object? step) {
    if (step case {
      'geometry': {'coordinates': List line},
    } when line.length >= 2) {
      return line;
    }
    return null;
  }

  for (var i = 1; i < legs.length; i++) {
    final before = legs[i - 1], after = legs[i], waypoint = waypoints[i];
    if (before is! Map || after is! Map || waypoint is! Map) continue;
    final incoming = before['steps'], outgoing = after['steps'];
    if (incoming is! List ||
        outgoing is! List ||
        incoming.length < 2 ||
        outgoing.length < 2) {
      continue;
    }
    final last = incoming[incoming.length - 2];
    final arrival = incoming.last, departure = outgoing.first;
    if (last is! Map || arrival is! Map || departure is! Map) continue;
    final a = arrival['maneuver'], b = departure['maneuver'];
    if (a is! Map ||
        b is! Map ||
        a['type'] != 'arrive' ||
        b['type'] != 'depart') {
      continue;
    }
    final left = path(last), right = path(departure);
    if (left == null || right == null) continue;
    final stop = _point(waypoint['location']), vertex = _point(right.first);
    if (stop == null ||
        vertex == null ||
        stop == vertex ||
        _point(a['location']) != stop ||
        _point(b['location']) != stop ||
        _point(left.last) != stop ||
        _roadDistance(stop, vertex) >= 1) {
      continue;
    }
    final previous = _point(left[left.length - 2]), next = _point(right[1]);
    if (previous == null ||
        next == null ||
        previous == vertex ||
        next == vertex) {
      continue;
    }
    // The ordered maneuver decoder can otherwise find an earlier visit
    // to the very same vertex when the preceding step is inconsistent.
    final at = overview.indexWhere((v) => _point(v) == vertex);
    if (at <= 0 ||
        overview.any((v) => _point(v) == stop) ||
        at + 1 >= overview.length ||
        _point(overview[at - 1]) != previous ||
        _point(overview[at + 1]) != next ||
        overview.indexWhere((v) => _point(v) == vertex, at + 1) >= 0) {
      continue;
    }
    final end = {
      ...last,
      'geometry': {
        ...last['geometry'] as Map,
        'coordinates': [...left.take(left.length - 1), right.first],
      },
    };
    legs[i - 1] = {
      ...before,
      'steps': [
        ...incoming.take(incoming.length - 2),
        end,
        {
          ...arrival,
          'maneuver': {...a, 'location': right.first},
        },
      ],
    };
    legs[i] = {
      ...after,
      'steps': [
        {
          ...departure,
          'maneuver': {...b, 'location': right.first},
        },
        ...outgoing.skip(1),
      ],
    };
  }
  return {...row, 'legs': legs};
}

_Itinerary _parseItinerary(
  Map source,
  LatLng here,
  List<Place> stops,
  Object? waypoints,
) {
  final row = _alignedStops(source, waypoints);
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
        steps[split] = _stopNotice(
          at,
          stops[i],
          steps[split].street,
          steps[split].ref,
        );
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
      steps.add(
        _stopNotice(
          meters,
          stops[i - 1],
          street,
          first != null && first.at == 0 ? first.ref : '',
        ),
      );
    }
    for (final step in leg._steps) {
      if (i > 0 && step.at == 0 && step.type == 'depart') continue;
      steps.add((
        at: meters + step.at,
        street: step.street,
        ref: step.ref,
        instruction: step.instruction,
        type: step.type,
        modifier: step.modifier,
      ));
    }
    for (final point in leg._lanePoints) {
      lanes.add((at: meters + point.at, lanes: point.lanes));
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
  );
  return (route: route, arrivals: List<double>.unmodifiable(arrivals));
}
