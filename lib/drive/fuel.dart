import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

import 'route.dart';

/// Planning allowance only, never a range calculation from the fuel gauge.
double fuelReserve(double routeMeters) => math.max(20000, routeMeters * .10);

bool needsFuelStop(double? rangeMeters, double routeMeters) =>
    rangeMeters != null &&
    rangeMeters.isFinite &&
    rangeMeters >= 0 &&
    routeMeters.isFinite &&
    routeMeters > 0 &&
    rangeMeters < routeMeters + fuelReserve(routeMeters);

typedef FuelCandidate = ({Place place, double along, double offset});

double _wrap(double longitude) => (longitude + 540) % 360 - 180;

/// Project station POIs onto the selected route without advancing its GPS
/// cursor. Distances here are for shortlisting, not road detour estimates.
class FuelPlan {
  FuelPlan(List<LatLng> path, this.meters, double range)
    : _points = List.of(path),
      limit = math.min(
        meters,
        math.max(.60 * range, range - fuelReserve(meters)),
      ) {
    const distance = DistanceHaversine(roundResult: false);
    _at = [0];
    for (var i = 1; i < _points.length; i++) {
      _at.add(_at.last + distance(_points[i - 1], _points[i]));
    }
    if (_points.length < 2 ||
        !_at.last.isFinite ||
        _at.last <= 0 ||
        !meters.isFinite ||
        meters <= 0 ||
        !range.isFinite ||
        range <= 0) {
      throw const RouteException('Keine passende Strecke verfügbar.');
    }
    final scale = meters / _at.last;
    for (var i = 1; i < _at.length; i++) {
      _at[i] *= scale;
    }
  }

  final List<LatLng> _points;
  late final List<double> _at;
  final double limit, meters;
  double get _target => limit * .8;

  LatLng get center {
    final i = _at.indexWhere((v) => v >= _target, 1);
    final a = _points[i - 1], b = _points[i];
    final part = (_target - _at[i - 1]) / (_at[i] - _at[i - 1]);
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * part,
      _wrap(a.longitude + _wrap(b.longitude - a.longitude) * part),
    );
  }

  List<FuelCandidate> nearby(List<Place> stations) {
    final results = <FuelCandidate>[];
    for (final station in stations.take(40)) {
      final point = station.point;
      final scale = 111320 * math.cos(point.latitudeInRad);
      var best = double.infinity, at = 0.0;
      for (var i = 1; i < _points.length && _at[i - 1] < limit; i++) {
        final a = _points[i - 1], b = _points[i];
        if (point.latitude < math.min(a.latitude, b.latitude) - .02 ||
            point.latitude > math.max(a.latitude, b.latitude) + .02) {
          continue;
        }
        final x = _wrap(point.longitude - a.longitude) * scale;
        final y = (point.latitude - a.latitude) * 111320;
        final dx = _wrap(b.longitude - a.longitude) * scale;
        final dy = (b.latitude - a.latitude) * 111320;
        final squared = dx * dx + dy * dy;
        if (squared <= 0) continue;
        final t = ((x * dx + y * dy) / squared).clamp(0.0, 1.0);
        final rx = x - t * dx, ry = y - t * dy;
        final offset = math.sqrt(rx * rx + ry * ry);
        final along = _at[i - 1] + t * (_at[i] - _at[i - 1]);
        if (offset > 1500 || offset >= best || along + offset > limit) continue;
        best = offset;
        at = along;
      }
      if (best.isFinite) results.add((place: station, along: at, offset: best));
    }
    double score(FuelCandidate p) => p.offset + (p.along - _target).abs() * .15;
    results.sort((a, b) => score(a).compareTo(score(b)));
    final distinct = <FuelCandidate>[];
    const distance = DistanceHaversine(roundResult: false);
    for (final p in results) {
      if (distinct.every((q) => distance(p.place.point, q.place.point) > 85)) {
        distinct.add(p);
      }
      if (distinct.length == 4) break;
    }
    return distinct;
  }
}
