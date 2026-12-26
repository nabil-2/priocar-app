import 'dart:typed_data';
import 'drive.dart';
import 'route_weather.dart';

/// Stable cross-platform values. Never expose the enum's declaration order.
int weatherCode(Precipitation? kind) => switch (kind) {
  null => -1,
  Precipitation.dry => 0,
  Precipitation.rain => 1,
  Precipitation.sleet => 2,
  Precipitation.snow => 3,
  Precipitation.graupel => 4,
  Precipitation.hail => 5,
  Precipitation.heavyHail => 6,
};

bool _covered(Drive d) {
  final route = d.route, progress = d.progress;
  if (route == null ||
      progress == null ||
      progress.offRoute ||
      d.approachingRoad) {
    return false;
  }
  final along = route.totalMeters - progress.meters;
  bool inside(double start, double end) =>
      start - 3 <= along && along <= end + 3;
  return d.routing
          .crossings(route)
          .any(
            (c) =>
                (c.kind == 'tunnel' || c.kind == 'covered') &&
                inside(c.start, c.end),
          ) ||
      d.routing.info(route)?.tunnels.any((s) => inside(s.start, s.end)) == true;
}

/// See RoadWeather.read. Each source retains its own absolute expiration.
/// The station fields share one observation and use the earliest deadline.
Float64List weatherPacket(
  RouteWeather w,
  DateTime now, {
  required bool covered,
  required bool reduced,
}) {
  final kind = w.precipitation, rate = w.intensityMmPerHour;
  final fields = [
    w.cloudFraction,
    w.windSpeedMps,
    w.windFromDeg,
    w.visibilityKm,
  ];
  double expiry(WeatherValue<Object>? v) =>
      v?.at(now) == null ? 0 : v!.validUntil.millisecondsSinceEpoch.toDouble();
  final ends = [
    for (final field in fields)
      if (field?.at(now) != null) expiry(field),
  ]..sort();
  return Float64List.fromList([
    now.millisecondsSinceEpoch.toDouble(),
    w.sunAzimuthDeg,
    w.sunElevationDeg,
    w.sunAzimuthDeg < 180 ? 1 : 0,
    weatherCode(kind?.at(now)).toDouble(),
    rate?.at(now) ?? -1,
    for (final field in fields) field?.at(now) ?? -1,
    expiry(kind),
    expiry(rate),
    ends.firstOrNull ?? 0,
    covered ? 1 : 0,
    reduced ? 1 : 0,
  ]);
}

class WeatherFrames {
  Float64List? _last;
  void reset() => _last = null;
  bool get active => _last?.isNotEmpty == true;
  void write(Drive d, Map<String, Object> row) {
    final prior = _last;
    final w = d.atmosphere.enabled && d.located ? d.weather : null;
    if (w == null) {
      if (prior == null || active) row['weather'] = _last = Float64List(0);
      return;
    }
    final now = d.now;
    final next = weatherPacket(
      w,
      now,
      covered: _covered(d),
      reduced: d.atmosphere.reduced,
    );
    if (prior != null &&
        prior.length == next.length &&
        next[0] >= prior[0] &&
        next[0] - prior[0] < 30000 &&
        (next[1] - prior[1]).abs() < .5 &&
        (next[2] - prior[2]).abs() < .25) {
      var same = true;
      for (var i = 3; i < next.length; i++) {
        if (next[i] != prior[i]) {
          same = false;
          break;
        }
      }
      if (same) return;
    }
    row['weather'] = _last = next;
  }
}
