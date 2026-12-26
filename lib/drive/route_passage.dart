import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

import 'route.dart';
import 'traffic_match.dart';

DateTime? routeArrival(
  DriveRoute route,
  double along,
  DateTime departure,
  RouteTraffic? traffic,
) {
  final seconds =
      traffic != null &&
          identical(traffic.route, route) &&
          traffic.start == 0 &&
          !traffic.at.isAfter(departure) &&
          departure.difference(traffic.at) <= const Duration(minutes: 2) &&
          (traffic.expires == null || traffic.expires!.isAfter(departure))
      ? traffic.seconds - traffic.remaining(along)
      : route.secondsAt(along);
  if (seconds == null || !seconds.isFinite || seconds < 0) return null;
  return departure.add(Duration(milliseconds: (1000 * seconds).round()));
}

double bearingOf(LatLng a, LatLng b) =>
    (math.atan2(
              (b.longitude - a.longitude) * math.cos(a.latitudeInRad),
              b.latitude - a.latitude,
            ) *
            180 /
            math.pi +
        360) %
    360;

/// Match a known site by street, orientation and approach on both sides.
double? siteAlong(
  DriveRoute route,
  LatLng point,
  String street,
  double axis, {
  double tolerance = 12,
}) {
  final hit = projectRoad(route, point, 0, route.totalMeters);
  if (hit.error > tolerance ||
      hit.offset < 10 ||
      hit.offset + 10 > route.totalMeters) {
    return null;
  }
  final a = route.positionAt(hit.offset - 10),
      b = route.positionAt(hit.offset + 10);
  if (((bearingOf(a, b) - axis + 90) % 180 - 90).abs() > 35) return null;
  final step = route.projectionSteps
      .where((s) => (s.first as double) <= hit.offset)
      .lastOrNull;
  if (step == null || step[2] != street) return null;
  return hit.offset;
}
