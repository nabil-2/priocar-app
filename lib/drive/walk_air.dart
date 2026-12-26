import 'dart:math' as math;
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'hamburg_wfs.dart';
import 'municipal_data.dart';
import 'parking_time.dart';
import 'route.dart';

/// Local tangent-plane projection onto each path segment around Hamburg.
/// Straight-line distance to a monitor does not imply representativeness.
double monitorDistance(LatLng sensor, List<LatLng> points) {
  if (points.isEmpty) return double.infinity;
  final k = math.cos(sensor.latitude * math.pi / 180);
  var best = nearbyDistance(sensor, points.first);
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1], b = points[i];
    final x = (b.longitude - a.longitude) * k, y = b.latitude - a.latitude;
    final size = x * x + y * y;
    if (size <= 0) continue;
    final t =
        (((sensor.longitude - a.longitude) * k * x +
                    (sensor.latitude - a.latitude) * y) /
                size)
            .clamp(0, 1);
    final p = LatLng(
      a.latitude + t * y,
      a.longitude + t * (b.longitude - a.longitude),
    );
    best = math.min(best, nearbyDistance(sensor, p));
  }
  return best;
}

class WalkMonitor {
  WalkMonitor(this.source, StreetPath walk)
    : meters = monitorDistance(source.location!, walk.points);
  final CityFeature source;
  final double meters;
  String get name => source['name'];
  String get kind => source['stationstyp'].isEmpty
      ? 'Stationstyp unbekannt'
      : source['stationstyp'];
  DateTime? get time {
    final text = "${source['datum']}T${source['messzeit']}";
    if (!RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d$').hasMatch(text)) {
      return null;
    }
    final wall = DateTime.tryParse('${text}Z');
    if (wall == null || wall.toIso8601String() != '$text.000Z') {
      return null;
    }
    return berlinInstant(wall);
  }

  int? get grade {
    final n = source.count('LQI');
    return n != null && n >= 1 && n <= 5 ? n : null;
  }

  String label(DateTime now) {
    final measured = time;
    if (measured == null || measured.isAfter(now)) {
      return 'Messzeit unklar · kein aktueller Index';
    }
    final age = now.difference(measured).inMinutes;
    final stamp = '${civilTime(measured)} Uhr · vor $age Min.';
    if (!freshReport(measured, now, 120)) {
      return '$stamp · Messung veraltet';
    }
    const levels = ['sehr gut', 'gut', 'mäßig', 'schlecht', 'sehr schlecht'];
    final n = grade;
    return n == null
        ? '$stamp · Index fehlt'
        : '$stamp · LQI $n (${levels[n - 1]})';
  }
}

Future<List<WalkMonitor>> walkAir(
  StreetPath walk, {
  required bool Function() current,
  http.Client? client,
}) async {
  final data = await cityFeatures(
    CityLayer.air,
    current: current,
    client: client,
  );
  final sites = [
    for (final f in data)
      if (f.location != null && f['name'].isNotEmpty) WalkMonitor(f, walk),
  ];
  sites.removeWhere((s) => s.meters > 5000);
  sites.sort((a, b) => a.meters.compareTo(b.meters));
  return sites.take(3).toList();
}
