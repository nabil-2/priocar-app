import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'branch_estimate.dart';
import 'route.dart';

/// Require a verified intersection in a tunnel and keep the cutoff for
/// another junction. A future alternative road has no assumed geometry.
({bool blocked, RoadFork? fork})? tunnelApproach(
  DriveRoute route,
  RouteProgress progress,
  List<RoadCrossing> levels,
) {
  final start = route.totalMeters - progress.meters;
  final spans = levels
      .where(
        (c) =>
            c.kind == 'tunnel' && c.end >= start - 20 && c.start <= start + 85,
      )
      .toList();
  if (spans.isEmpty) return null;
  final forks = route.forks
      .where((f) => f.at >= start - 12 && f.at <= start + 85)
      .take(2)
      .toList();
  if (forks.isEmpty) return (blocked: false, fork: null);
  final f = forks.first;
  final offset = f.at - start;
  final verified = spans.any((s) => s.start <= f.at && s.end >= f.at);
  if (!verified ||
      forks.length != 1 ||
      offset < 5 ||
      route.decisionAfter(f.at) < 45) {
    return (blocked: true, fork: null);
  }
  return (
    blocked: false,
    fork: (at: offset, planned: f.planned, alternatives: f.alternatives),
  );
}

typedef RouteEstimate = ({
  LatLng point,
  double heading,
  double kmh,
  double error,
  DateTime at,
});

/// A short-lived map marker. It never writes to the route cursor, location
/// services, alerts, trip recorder, or a destination request.
class RouteCoast {
  static const _distance = DistanceHaversine(roundResult: false);
  static const _maxGap = Duration(milliseconds: 500);
  static const _maxAge = Duration(seconds: 7);
  final _path =
      <({LatLng a, LatLng b, double end, double length, double heading})>[];
  DateTime? _fix, _sample;
  double _direction = 0,
      _speed = 0,
      _distanceM = 0,
      _uncertainty = 0,
      _limit = 0;
  RouteEstimate? _estimate;
  ForkDecision? _fork;
  ArcPrediction? _pose;
  LatLng? _origin;
  bool get undecided => _fork != null && !_fork!.resolved && _estimate == null;

  static double _angle(double a, double b) => ((a - b + 180) % 360 - 180).abs();

  void clear() {
    _path.clear();
    _pose = null;
    _origin = null;
    _fork = null;
    _fix = _sample = null;
    _estimate = null;
  }

  /// Arm only at a recent measured point very close to a route, travelling
  /// with its geometry. A fresh GPS fix always cancels the last extrapolation.
  void anchor({
    required DateTime fix,
    required DateTime now,
    required LatLng point,
    required double heading,
    required double accuracy,
    required double speed,
    required double measuredSpeed,
    required RouteProgress progress,
    RoadFork? ahead,
    double headingError = 4,
  }) {
    clear();
    final lag = now.difference(fix);
    if (lag.isNegative ||
        lag > _maxGap ||
        !heading.isFinite ||
        !accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 10 ||
        !speed.isFinite ||
        speed < 2 ||
        speed > 52 ||
        !measuredSpeed.isFinite ||
        (speed - measuredSpeed).abs() > 2.5 ||
        progress.offRoute ||
        progress.remaining.length < 2 ||
        !progress.turnMeters.isFinite ||
        !progress.meters.isFinite) {
      return;
    }
    final gap = _distance(point, progress.remaining.first);
    if (!gap.isFinite || gap > 8) return;
    // A verified tunnel fork can supersede its own turn cutoff, never
    // a separate maneuver or the approach to the destination.
    final related = ahead != null && (ahead.at - progress.turnMeters).abs() < 4;
    _limit = math.min(
      85.0,
      math.min(
            progress.meters,
            related ? progress.meters : progress.turnMeters,
          ) -
          25,
    );
    if (ahead != null && ahead.at < _limit) {
      if (ahead.at < 5 ||
          headingError > 8 ||
          !headingError.isFinite ||
          headingError <= 0 ||
          ahead.alternatives.isEmpty) {
        return;
      }
      _fork = ForkDecision(ahead, ahead.at);
      _limit = math.min(_limit, ahead.at + 40);
    }
    if (_limit < 8) return;
    var a = progress.remaining.first;
    var end = 0.0;
    for (final b in progress.remaining.skip(1).take(100)) {
      final length = _distance(a, b);
      if (!length.isFinite || length < .2) continue;
      final bearing = _distance.bearing(a, b) % 360;
      if (!bearing.isFinite ||
          _angle(bearing, heading) > (_fork == null ? 24 : 60)) {
        break;
      }
      end += length;
      _path.add((a: a, b: b, end: end, length: length, heading: bearing));
      if (end > _limit) break;
      a = b;
    }
    if (_path.isEmpty || _angle(heading, _path.first.heading) > 12) {
      clear();
      return;
    }
    _fix = fix;
    _sample = now;
    _direction = heading;
    _speed = speed;
    _distanceM = speed * lag.inMicroseconds / 1e6;
    _uncertainty = accuracy + gap * .5;
    _origin = point;
    _pose = ArcPrediction(heading, _uncertainty, math.max(3, headingError))
      ..predict(speed, 0, lag.inMicroseconds / 1e6);
  }

  /// Integrate fresh paired observations only. An interruption invalidates
  /// this anchor until GPS returns, even if the vehicle stream later resumes.
  void add(DateTime at, {required double speed, required double yaw}) {
    final fix = _fix, last = _sample;
    if (fix == null || last == null) return;
    final dt = at.difference(last);
    if (dt.isNegative ||
        dt > _maxGap ||
        at.difference(fix) >= _maxAge ||
        !speed.isFinite ||
        speed < 1 ||
        speed > 52 ||
        !yaw.isFinite ||
        yaw.abs() > (_fork == null ? 12 : 32) ||
        (speed - _speed).abs() > 1 + 6 * dt.inMicroseconds / 1e6) {
      clear();
      return;
    }
    if (dt == Duration.zero) return;
    final seconds = dt.inMicroseconds / 1e6;
    final delta = seconds * (speed + _speed) / 2;
    _distanceM += delta;
    final pose = _pose!..predict((speed + _speed) / 2, yaw, seconds);
    _direction = pose.heading;
    _speed = speed;
    _sample = at;
    final seg = _path.where((s) => s.end >= _distanceM).firstOrNull;
    if (seg == null || _distanceM >= _limit) {
      clear();
      return;
    }
    final disagreement = _angle(_direction, seg.heading);
    final fork = _fork;
    final near = fork != null && (_distanceM - fork.distance).abs() <= 16;
    _uncertainty = math.max(
      pose.error,
      _uncertainty + seconds * .5 + delta * .035,
    );
    if (disagreement > (near ? 38 : 14) || _uncertainty > 18) {
      clear();
      return;
    }
    final fraction = 1 - (seg.end - _distanceM) / seg.length;
    final lon = (seg.b.longitude - seg.a.longitude + 180) % 360 - 180;
    final onRoad = LatLng(
      seg.a.latitude + fraction * (seg.b.latitude - seg.a.latitude),
      (seg.a.longitude + fraction * lon + 540) % 360 - 180,
    );
    final raw = _distance.offset(
      _origin!,
      math.sqrt(pose.east * pose.east + pose.north * pose.north),
      math.atan2(pose.east, pose.north) * 180 / math.pi,
    );
    if (_distance(raw, onRoad) > math.min(14, _uncertainty + 4)) {
      clear();
      return;
    }
    if (fork != null &&
        !fork.visible(pose, _distanceM, _uncertainty, seconds, seg.heading)) {
      _estimate = null;
      return;
    }
    _estimate = (
      point: onRoad,
      heading: _direction,
      kmh: speed * 3.6,
      error: _uncertainty,
      at: at,
    );
  }

  RouteEstimate? read(DateTime now) {
    final fix = _fix, value = _estimate;
    if (fix == null ||
        value == null ||
        now.isBefore(value.at) ||
        now.difference(value.at) >= _maxGap ||
        now.difference(fix) <= const Duration(milliseconds: 2200) ||
        now.difference(fix) >= _maxAge) {
      return null;
    }
    return value;
  }
}
