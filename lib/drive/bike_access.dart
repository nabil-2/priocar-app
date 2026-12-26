import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'hamburg_wfs.dart';
import 'municipal_data.dart';
import 'route.dart';

class BikeHub {
  const BikeHub(this.site, {this.bikes, this.at, this.cargo, this.cargoAt});
  final CityFeature site;
  final int? bikes, cargo;
  final DateTime? at, cargoAt;
  String get name => site['name'];
  LatLng get point => site.location!;
  int? free(DateTime now) => freshReport(at, now, 5) ? bikes : null;
  int? cargoFree(DateTime now) => freshReport(cargoAt, now, 5) ? cargo : null;
}

/// Reject both directions of ambiguity. Similar names and nearby stations
/// must never transfer usable bikes from one station to another.
List<BikeHub> bikeHubs(List<CityFeature> catalog, List<Map> data) {
  final sites = catalog
      .where((s) => s.location != null && s['name'].isNotEmpty)
      .toList();
  final reports = <CityFeature, Map<String, List<(int, DateTime)>>>{};
  for (final row in data) {
    if (row case {
      'properties': {
        'serviceName': 'HH_STA_StadtRad',
        'layerName': final String layer,
      },
      'Observations': [
        {'result': final num count, 'phenomenonTime': final String raw},
      ],
    }) {
      if (!{'Fahrraeder', 'E-Lastenraeder'}.contains(layer) ||
          !count.isFinite ||
          count < 0 ||
          count > 999 ||
          count != count.toInt()) {
        continue;
      }
      final point = sensorPoint(row), time = measuredUtc(raw);
      if (point == null || time == null) continue;
      final site = sites
          .where((s) => nearbyDistance(point, s.location!) <= 20)
          .singleOrNull;
      if (site == null) continue;
      ((reports[site] ??= {})[layer] ??= []).add((count.toInt(), time));
    }
  }
  return sites.map((s) {
    final normal = reports[s]?['Fahrraeder']?.singleOrNull;
    final cargo = reports[s]?['E-Lastenraeder']?.singleOrNull;
    return BikeHub(
      s,
      bikes: normal?.$1,
      at: normal?.$2,
      cargo: cargo?.$1,
      cargoAt: cargo?.$2,
    );
  }).toList();
}

Future<List<BikeHub>> bikeStations(
  LatLng from, {
  required bool Function() current,
  http.Client? client,
}) async {
  final sites = await cityFeatures(
    CityLayer.bikes,
    current: current,
    client: client,
  );
  List<Map> data;
  try {
    data = await cityRows(
      observationQuery('HH_STA_StadtRad', from),
      current: current,
      client: client,
    );
  } on RouteException {
    data = [];
  }
  if (!current()) throw noCityData;
  return bikeHubs(sites, data);
}

List<BikeHub> nearHubs(List<BikeHub> all, LatLng point) {
  final near = all
      .where((s) => nearbyDistance(point, s.point) <= 1000)
      .toList();
  near.sort(
    (a, b) => nearbyDistance(
      point,
      a.point,
    ).compareTo(nearbyDistance(point, b.point)),
  );
  return near;
}

class BikeChain {
  const BikeChain(this.access, this.ride, this.last, this.fallback);
  final StreetPath access, ride, last, fallback;
  int get success => access.minutes + ride.minutes + last.minutes;
  int failed(int wait) => access.minutes + wait + fallback.minutes;
  double expected(double chance, int wait) =>
      chance * success + (1 - chance) * failed(wait);
}

Future<BikeChain> bikeChain(
  RouteService routes,
  LatLng exit,
  BikeHub pick,
  BikeHub drop,
  LatLng door,
  bool Function() current,
) async {
  if (pick.site == drop.site || nearbyDistance(pick.point, drop.point) < 20) {
    throw const RouteException('Zwei verschiedene Stationen wählen.');
  }
  Future<StreetPath> part(LatLng a, LatLng b, {bool bicycle = false}) async {
    if (!current()) throw noCityData;
    return routes.streetPath(a, b, current: current, bicycle: bicycle);
  }

  final access = await part(exit, pick.point);
  final ride = await part(pick.point, drop.point, bicycle: true);
  final last = await part(drop.point, door);
  final fallback = await part(pick.point, door);
  if (!current()) throw noCityData;
  return BikeChain(access, ride, last, fallback);
}
