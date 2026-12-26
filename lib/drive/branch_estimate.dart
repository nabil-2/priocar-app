import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

const _rad = math.pi / 180;
double headingDifference(double a, double b) =>
    ((a - b + 180) % 360 - 180).abs();

/// [at] is an offset on the route, in metres. Only the planned outgoing
/// edge has verified geometry. Other legal bearings can veto it, but can
/// never supply a replacement GPS fix or a route instruction.
typedef RoadFork = ({double at, double planned, List<double> alternatives});

RoadFork? readFork(Map row, double at) {
  final bearings = row['bearings'],
      entry = row['entry'],
      from = row['in'],
      to = row['out'];
  if (bearings is! List ||
      entry is! List ||
      bearings.length != entry.length ||
      bearings.length < 3 ||
      bearings.length > 32 ||
      from is! int ||
      to is! int ||
      from == to ||
      from < 0 ||
      to < 0 ||
      from >= entry.length ||
      to >= entry.length ||
      entry[to] != true ||
      entry.any((e) => e is! bool) ||
      bearings.any((b) => b is! num || !b.isFinite || b < 0 || b >= 360)) {
    return null;
  }
  final others = <double>[
    for (var i = 0; i < entry.length; i++)
      if (i != to && i != from && entry[i] == true)
        (bearings[i] as num).toDouble(),
  ];
  if (others.isEmpty) return null;
  return (
    at: at,
    planned: (bearings[to] as num).toDouble(),
    alternatives: List<double>.unmodifiable(others),
  );
}

/// Local coordinates east, north, clockwise heading in radians,
/// yaw bias and speed-scale error. Speed is a measured input each step.
/// Propagate with the exact arc Jacobian and independent process noise.
/// No map snapping as a measurement and no covariance reduction in an outage.
class ArcPrediction {
  ArcPrediction(double heading, double accuracy, double headingError)
    : angle = heading * _rad {
    _p[0] = _p[6] = accuracy * accuracy / 2;
    _p[12] = math.pow(headingError * _rad, 2).toDouble();
    _p[18] = math.pow(.6 * _rad, 2).toDouble();
    _p[24] = .03 * .03;
  }
  double east = 0, north = 0, angle;
  double get heading => (angle / _rad) % 360;
  double get error => math.sqrt(_p[0] + _p[6]);
  double get angularError => math.sqrt(_p[12]) / _rad;
  List<double> _p = List.filled(25, 0);
  void predict(double speed, double clockwiseDeg, double dt) {
    final h = clockwiseDeg * _rad * dt / 2;
    final sinc = h.abs() < 1e-4 ? 1 - h * h / 6 : math.sin(h) / h;
    final derivative = h.abs() < 1e-4
        ? -h / 3
        : (h * math.cos(h) - math.sin(h)) / (h * h);
    final sin = math.sin(angle + h), cos = math.cos(angle + h);
    final distance = speed * dt;
    final dx = distance * sinc * sin, dy = distance * sinc * cos;
    east += dx;
    north += dy;
    angle += 2 * h;
    final f = List<double>.filled(25, 0);
    for (var i = 0; i < 25; i += 6) {
      f[i] = 1;
    }
    f[2] = dy;
    f[7] = -dx;
    f[3] = -dt * (distance * derivative * sin + dy) / 2;
    f[8] = -dt * (distance * derivative * cos - dx) / 2;
    f[4] = dx;
    f[9] = dy;
    f[13] = -dt;
    final fp = List<double>.filled(25, 0), next = List<double>.filled(25, 0);
    for (var i = 0; i < 5; i++) {
      for (var j = 0; j < 5; j++) {
        for (var k = 0; k < 5; k++) {
          fp[i * 5 + j] += f[i * 5 + k] * _p[k * 5 + j];
        }
      }
    }
    for (var i = 0; i < 5; i++) {
      for (var j = 0; j < 5; j++) {
        for (var k = 0; k < 5; k++) {
          next[i * 5 + j] += fp[i * 5 + k] * f[j * 5 + k];
        }
      }
    }
    next[0] += .16 * dt;
    next[6] += .16 * dt;
    next[12] += _rad * _rad * dt;
    next[18] += .01 * _rad * _rad * dt;
    next[24] += .000001 * dt;
    _p = next;
  }
}

class ForkDecision {
  ForkDecision(this.fork, this.distance);
  final RoadFork fork;
  final double distance;
  double _confirmed = 0;
  bool get resolved => _confirmed >= .4;
  bool visible(
    ArcPrediction pose,
    double along,
    double error,
    double dt,
    double roadHeading,
  ) {
    final past = along - distance;
    if (past < -math.max(12, error + 5)) return true;
    final offset = headingDifference(pose.heading, fork.planned);
    // All legal exits stay plausible until separated in both angle and
    // position for several measurements. A close parallel branch vetoes.
    if (past < math.max(10, error + 4) ||
        offset > 10 ||
        headingDifference(roadHeading, fork.planned) > 12 ||
        fork.alternatives.any((other) {
          final separation = headingDifference(other, fork.planned);
          return headingDifference(pose.heading, other) <=
                  offset + 2 * pose.angularError + 6 ||
              2 * past * math.sin(separation * _rad / 2) < 2 * error + 4;
        })) {
      _confirmed = 0;
      return false;
    }
    _confirmed += math.min(.2, dt);
    return resolved;
  }
}

/// Do not advance the real route cursor on the first fix after a tunnel
/// outage. Two consecutive independent, accurate and consistent positions
/// must recover the track, even when the real exit was off the planned road.
class PortalGuard {
  static const _distance = DistanceHaversine(roundResult: false);
  DateTime? _anchor;
  ({DateTime at, LatLng point, double? course, double accuracy})? _first;
  bool get waiting => _first != null;
  void arm(DateTime? fix) {
    _anchor = fix;
    _first = null;
  }

  bool accept({
    required DateTime at,
    required LatLng point,
    required double accuracy,
    double? course,
  }) {
    final start = _anchor;
    if (start == null) return true;
    final elapsed = at.difference(start);
    if (elapsed.isNegative) return false;
    if (elapsed <= const Duration(milliseconds: 2200) && !waiting) return true;
    if (accuracy <= 0 || !accuracy.isFinite || accuracy > 15) {
      _first = null;
      return false;
    }
    final previous = _first;
    if (previous != null) {
      final step = at.difference(previous.at);
      if (step.inMilliseconds < 200) return false;
      final gap = _distance(previous.point, point);
      final tolerance = math.max(5.0, (previous.accuracy + accuracy) * .65);
      final headingOk =
          course == null ||
          previous.course == null ||
          headingDifference(course, previous.course!) <= 35;
      final trackOk =
          course == null ||
          gap <= 2 * tolerance ||
          headingDifference(_distance.bearing(previous.point, point), course) <
              40;
      if (step.inMilliseconds <= 2000 &&
          gap <= step.inMilliseconds * .052 + tolerance &&
          headingOk &&
          trackOk) {
        arm(null);
        return true;
      }
    }
    _first = (at: at, point: point, course: course, accuracy: accuracy);
    return false;
  }
}
