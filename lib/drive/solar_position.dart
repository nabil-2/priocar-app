import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show LatLng;

typedef Sun = ({double elevation, double azimuth});

/// NOAA fractional-year series, geometric elevation (no refraction).
/// UTC removes device time zones and DST from the hour angle.
Sun solarPosition(LatLng point, DateTime instant) {
  const rad = math.pi / 180;
  final utc = instant.toUtc();
  final start = DateTime.utc(utc.year);
  final days = DateTime.utc(utc.year + 1).difference(start).inDays;
  final gamma =
      2 * math.pi / days * (utc.difference(start).inSeconds / 86400 - .5);
  double c(int n) => math.cos(n * gamma);
  double s(int n) => math.sin(n * gamma);
  final equation =
      229.18 *
      (.000075 +
          .001868 * c(1) -
          .032077 * s(1) -
          .014615 * c(2) -
          .040849 * s(2));
  final declination =
      .006918 -
      .399912 * c(1) +
      .070257 * s(1) -
      .006758 * c(2) +
      .000907 * s(2) -
      .002697 * c(3) +
      .00148 * s(3);
  final minutes = 60 * utc.hour + utc.minute + utc.second / 60;
  final angle = ((minutes + equation) / 4 + point.longitude - 180) * rad;
  final lat = point.latitudeInRad;
  final east = -math.cos(declination) * math.sin(angle);
  final north =
      math.sin(declination) * math.cos(lat) -
      math.cos(declination) * math.cos(angle) * math.sin(lat);
  final up =
      math.sin(declination) * math.sin(lat) +
      math.cos(declination) * math.cos(angle) * math.cos(lat);
  return (
    elevation: math.asin(up.clamp(-1, 1)) / rad,
    azimuth: (math.atan2(east, north) / rad + 360) % 360,
  );
}
