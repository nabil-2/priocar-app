import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'route.dart';

typedef RestApproach = ({double at, double seconds, double offset});
typedef _Foot = ({double at, double offset, double right});
const _distance = DistanceHaversine(roundResult: false);

// Local east/north metres for German motorway corridors. The road offsets
// themselves retain the router's distance scale, including repeated visits.
_Foot _project(LatLng a, LatLng b, LatLng p, double start, double end) {
  final scale = 111320 * math.cos(p.latitudeInRad);
  final x = (p.longitude - a.longitude) * scale;
  final y = (p.latitude - a.latitude) * 111320;
  final dx = (b.longitude - a.longitude) * scale;
  final dy = (b.latitude - a.latitude) * 111320;
  final squared = dx * dx + dy * dy;
  final t = squared == 0 ? 0.0 : ((x * dx + y * dy) / squared).clamp(0.0, 1.0);
  final rx = x - t * dx, ry = y - t * dy;
  return (
    at: start + (end - start) * t,
    offset: math.sqrt(rx * rx + ry * ry),
    right: squared == 0 ? 0.0 : (x * dy - y * dx) / math.sqrt(squared),
  );
}

_Foot _segment(DriveRoute route, int i, LatLng p) => _project(
  route.points[i - 1],
  route.points[i],
  p,
  route.offsetAtVertex(i - 1),
  route.offsetAtVertex(i),
);

/// Shortlist only. A right-side location says nothing about permitted users.
RestApproach? restApproach(
  DriveRoute direct,
  LatLng site,
  double wantedSeconds, {
  double after = 0,
}) {
  if (!wantedSeconds.isFinite ||
      wantedSeconds < 0 ||
      direct.seconds == null ||
      !(site.latitude.abs() <= 90 && site.longitude.abs() <= 180)) {
    return null;
  }
  RestApproach? best;
  _Foot? closest;
  var delta = double.infinity;
  void visit() {
    final p = closest;
    closest = null;
    // Keep room for an upstream and downstream direction check. In a bend
    // require agreement from the local segment and a longer road chord.
    if (p == null ||
        p.at < after + 300 ||
        direct.totalMeters - p.at < 300 ||
        p.offset < 25 ||
        p.offset > 350 ||
        p.right < .8 * p.offset) {
      return;
    }
    final a = direct.positionAt(p.at - 70), b = direct.positionAt(p.at + 70);
    if (_distance(a, b) < 100 ||
        _project(a, b, site, 0, 1).right < .7 * p.offset) {
      return;
    }
    final seconds = direct.secondsAt(p.at);
    if (seconds == null || (seconds - wantedSeconds).abs() >= delta) return;
    best = (at: p.at, seconds: seconds, offset: p.offset);
    delta = (seconds - wantedSeconds).abs();
  }

  // Select the closest point of each pass before testing the side. Searching
  // only right-facing segments can select a distant tangent in a bend.
  for (var i = 1; i < direct.points.length; i++) {
    final start = direct.points[i - 1], end = direct.points[i];
    if (closest != null && _distance(start, site) > 400) visit();
    if (site.latitude < math.min(start.latitude, end.latitude) - .004 ||
        site.latitude > math.max(start.latitude, end.latitude) + .004) {
      continue;
    }
    final p = _segment(direct, i, site);
    if (p.offset <= 400 && p.offset < (closest?.offset ?? double.infinity)) {
      closest = p;
    }
  }
  visit();
  return best;
}

// Restrict matching to the same part of this trip, even on a return journey.
_Foot _near(DriveRoute route, LatLng p, double from, double until) {
  var lo = 1, hi = route.points.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    if (route.offsetAtVertex(mid) < from) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  var best = _segment(route, lo, p);
  for (
    var i = lo + 1;
    i < route.points.length && route.offsetAtVertex(i - 1) < until;
    i++
  ) {
    final foot = _segment(route, i, p);
    if (foot.offset < best.offset) best = foot;
  }
  return best;
}

// Bind the road to the segment being passed, including repeated journeys.
// A motorway mentioned only in a turn instruction is insufficient.
final _motorway = RegExp(r'^A\s*([1-9]\d{0,2})$', caseSensitive: false);

bool restRoadMatches(
  List<({double at, String road})> steps,
  double at,
  String road,
) {
  for (final step in steps.reversed) {
    if (step.at > at) continue;
    return step.road.split(RegExp(r'[/;,]')).any((ref) {
      final match = _motorway.firstMatch(ref.trim());
      return match != null && 'A${match[1]}' == road;
    });
  }
  return false;
}

// Do not accept a point on a parallel motorway or numbered interchange
// merely because its centreline is far enough from the original motorway.
bool _onMotorway(DriveRoute via, double arrival) {
  final steps = via.roadReferences;
  for (final step in steps.reversed) {
    final delta = step.at - arrival;
    if (delta > 4) continue;
    if (step.road
        .split(RegExp(r'[/;,]'))
        .any((ref) => _motorway.hasMatch(ref.trim()))) {
      return true;
    }
    if (delta < -4) break;
  }
  return false;
}

// Name and coordinates alone can match a charger across the median.
bool restChargerOnSide(DriveRoute route, RestApproach approach, LatLng point) {
  final at = approach.at;
  final foot = _near(route, point, at - 280, at + 280);
  return (foot.at - at).abs() <= 260 &&
      foot.offset <= 350 &&
      foot.right >= math.max(20, foot.offset * .8);
}

/// Geometric evidence for an exit and a forward re-entry only. The caller
/// must independently establish car access and the intended use of the site.
bool restAccess(
  DriveRoute direct,
  RestApproach approach,
  LatLng site,
  DriveRoute via,
  double arrival, {
  void Function(RestPass pass)? onVerified,
}) {
  final at = approach.at, extra = via.totalMeters - direct.totalMeters;
  if (!at.isFinite ||
      at < 300 ||
      direct.totalMeters - at < 300 ||
      !arrival.isFinite ||
      arrival <= 0 ||
      arrival >= via.totalMeters ||
      direct.offline != via.offline ||
      extra < -40 ||
      extra > 2500 ||
      _distance(direct.points.first, via.points.first) > 15 ||
      _distance(direct.points.last, via.points.last) > 15) {
    return false;
  }
  final stop = via.positionAt(arrival);
  if (!(_distance(stop, site) <= 55) || _onMotorway(via, arrival)) {
    return false;
  }
  final before = math.max(50.0, at - 1400);
  final after = math.min(direct.totalMeters - 50, at + 1400);
  _Foot mainRoad(LatLng p) => _near(direct, p, before - 50, after + 50);
  final parked = mainRoad(stop);
  if (parked.right < math.max(20, approach.offset * .5) ||
      (parked.at - at).abs() > 120) {
    return false;
  }

  // Verify a shared, oriented piece of road both before the exit and after
  // merging. Match the return from the end to account for the added distance.
  double? match(double pos, double expected) {
    final p = _near(
      via,
      direct.positionAt(pos),
      expected - 150,
      expected + 150,
    );
    if ((p.at - expected).abs() > 150 || p.offset > 10) return null;
    for (final shift in [-35.0, 35.0]) {
      if (_distance(
            via.positionAt(p.at + shift),
            direct.positionAt(pos + shift),
          ) >
          12) {
        return null;
      }
    }
    return p.at;
  }

  final enter = match(before, before), leave = match(after, after + extra);
  if (enter == null ||
      leave == null ||
      enter + 50 >= arrival ||
      leave - 50 <= arrival) {
    return false;
  }

  // Sample the routed legs, including long segments without vertices. Reject
  // motorway snaps, crossings to the opposite carriageway and backtracking.
  var furthest = before;
  double? departure;
  var reentry = leave;
  for (var pos = enter; pos < leave; pos += 20) {
    final p = mainRoad(via.positionAt(pos));
    if (p.right < -10 || p.offset > 500 || p.at < furthest - 100) return false;
    if (p.offset < 12 && (pos < arrival ? p.at > at - 25 : p.at < at + 25)) {
      return false;
    }
    if (p.offset >= 12) {
      departure ??= pos;
      reentry = pos;
    }
    furthest = math.max(furthest, p.at);
  }
  if (departure == null) return false;
  // Keep the entire detected excursion plus a shared piece of road on both
  // sides. The unused lead-in may disappear as the driver approaches.
  onVerified?.call(
    RestPass(
      via,
      arrival,
      before: arrival - math.max(enter - 35, departure - 120),
      after: math.min(leave + 35, reentry + 120) - arrival,
    ),
  );
  return true;
}

/// Keep a short sample of the verified access roads, not the whole journey.
/// A revised plan may change anywhere except around this exit and re-entry.
class RestPass {
  RestPass(
    DriveRoute route,
    double arrival, {
    double before = 1400,
    double after = 1400,
  }) : _samples = [
         for (
           double delta = -20.0 * (before / 20).ceil();
           delta <= 20 * (after / 20).ceil();
           delta += 20
         )
           if (arrival + delta >= 0 && arrival + delta <= route.totalMeters)
             (delta, route.positionAt(arrival + delta)),
       ];

  final List<(double, LatLng)> _samples;

  bool matches(DriveRoute route, double arrival) {
    if (!arrival.isFinite || _samples.isEmpty || _onMotorway(route, arrival)) {
      return false;
    }
    for (final (delta, point) in _samples) {
      final pos = arrival + delta;
      if (pos < 0 ||
          pos > route.totalMeters ||
          _distance(point, route.positionAt(pos)) > 5) {
        return false;
      }
    }
    return true;
  }
}
