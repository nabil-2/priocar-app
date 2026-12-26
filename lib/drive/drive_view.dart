import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show DistanceHaversine, LatLng;

/// Camera targets only. Course estimates must never feed back into matching.
class DrivePose {
  const DrivePose({
    required this.point,
    required this.bearing,
    required this.tilt,
    required this.zoom,
    required this.oriented,
  });

  final LatLng point;
  final double bearing, tilt, zoom;
  final bool oriented;
}

typedef _Fix = ({LatLng point, double kmh, double accuracy, DateTime time});

const _distance = DistanceHaversine(roundResult: false);

bool _valid(LatLng p) => p.latitude.abs() <= 90 && p.longitude.abs() <= 180;

/// Stateful heading-up view. Reset when switching between real and demo GPS.
class DriveView {
  _Fix? _last, _baseline;
  double? _bearing;
  DateTime? _courseAt;

  void reset() {
    _last = _baseline = null;
    _bearing = null;
    _courseAt = null;
  }

  DrivePose update({
    required LatLng point,
    required double? heading,
    required double kmh,
    required double accuracy,
    required DateTime now,
    required List<LatLng>? remaining,
    bool alignVehicle = false,
    double? turnMeters,
  }) {
    if (!_valid(point) ||
        !accuracy.isFinite ||
        accuracy <= 0 ||
        accuracy > 35 ||
        !kmh.isFinite ||
        kmh < 0 ||
        kmh > 350) {
      reset();
      return DrivePose(
        point: point,
        bearing: 0,
        tilt: 0,
        zoom: 16.5,
        oriented: false,
      );
    }

    final fix = (point: point, kmh: kmh, accuracy: accuracy, time: now);
    final last = _last;
    if (last != null && _discontinuous(last, fix)) reset();
    final moving = kmh >= 6;
    final course = moving && heading != null && heading >= 0 && heading <= 360
        ? heading
        : null;

    // Accumulate short steps until movement clears both fixes' uncertainty.
    // Never infer a new direction from GPS drift while waiting at a light.
    final baseline = _baseline;
    double? movement;
    if (course != null || !moving || baseline == null) {
      _baseline = fix;
    } else {
      final age = now.difference(baseline.time);
      final distance = _distance(baseline.point, point);
      if (age > const Duration(seconds: 6)) {
        _baseline = fix;
      } else if (age > Duration.zero &&
          distance > math.max(6, accuracy + baseline.accuracy)) {
        movement = _distance.bearing(baseline.point, point);
        _baseline = fix;
      }
    }

    final route = _routeBearing(point, remaining, accuracy);
    final target =
        course ?? movement ?? (moving || _bearing == null ? route : null);
    final previous = _bearing;
    if (target != null) {
      if (previous == null) {
        _bearing = (target + 360) % 360;
      } else {
        // Time-weighted smoothing on the shortest arc, including 359° → 0°.
        final elapsed = now.difference(_courseAt!).inMicroseconds / 1e6;
        final weight = 1 - math.exp(-elapsed / .5);
        final turn = (target - previous + 540) % 360 - 180;
        _bearing = (previous + turn * weight + 360) % 360;
      }
      _courseAt = now;
    } else if (!moving && previous != null) {
      // Keep the view steady through the first metres after a stop as well.
      _courseAt = now;
    } else if (_courseAt != null &&
        now.difference(_courseAt!) > const Duration(seconds: 5)) {
      _bearing = null;
      _courseAt = null;
    }
    _last = fix;

    // Show more road at higher speeds, easing closer near the next turn.
    final nearTurn =
        route != null &&
            turnMeters != null &&
            turnMeters.isFinite &&
            turnMeters >= 0
        ? (1 - turnMeters / 150).clamp(0.0, 1.0)
        : 0.0;
    final zoom = 17.85 - 1.85 * (kmh / 110).clamp(0.0, 1.0) + .4 * nearTurn;
    // The projected beginning of a valid route tail is the point on the
    // displayed line. Use the same point for the camera and the model. The
    // GPS sample stays untouched for directions, arrival and diagnostics.
    final align =
        alignVehicle &&
        route != null &&
        remaining != null &&
        _distance(point, remaining.first) <= accuracy.clamp(2.0, 7.0) &&
        (course == null || ((course - route + 540) % 360 - 180).abs() <= 50);
    return DrivePose(
      point: align ? remaining.first : point,
      bearing: _bearing ?? 0,
      // Perspective does not require a measured course. Until one is
      // available, look north and leave the vehicle centred.
      tilt: 50,
      zoom: zoom.clamp(16.0, 18.0),
      oriented: _bearing != null,
    );
  }
}

bool _discontinuous(_Fix last, _Fix next) {
  final seconds = next.time.difference(last.time).inMicroseconds / 1e6;
  if (seconds < 0 || seconds > 8) return true;
  final expected = math.max(last.kmh, next.kmh) * seconds / 3.6;
  final tolerance = last.accuracy + next.accuracy;
  return _distance(last.point, next.point) >
      math.max(15, expected * 2 + tolerance + 5);
}

double? _routeBearing(LatLng here, List<LatLng>? points, double accuracy) {
  if (points == null ||
      points.length < 2 ||
      !_valid(points.first) ||
      _distance(here, points.first) > accuracy.clamp(10.0, 20.0)) {
    return null;
  }
  // Start at the projection on the route so lateral GPS error doesn't
  // make the camera point across the road. Ignore duplicate vertices.
  for (final p in points.skip(1).take(8)) {
    if (!_valid(p)) return null;
    final distance = _distance(points.first, p);
    if (!distance.isFinite || distance > 5000) return null;
    if (distance >= 3) return _distance.bearing(points.first, p);
  }
  return null;
}
