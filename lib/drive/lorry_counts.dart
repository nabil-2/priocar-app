import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng, Distance;

import 'drive.dart';
import 'map.dart' show meters;
import 'route.dart';
import 'route_check.dart';
import 'route_passage.dart';
import 'street_data.dart';
import 'traffic_match.dart';

const _motor = 'Anzahl_Kfz_Zaehlstelle_5-Min';
const _heavy = 'Anzahl_Schwerverkehr_Zaehlstelle_5-Min';
const _infra = 'HH_STA_Verkehrsdaten_Kfz_Infrarotdetektoren';
const _area =
    "st_within(observedArea,geography'POLYGON((9.8 53.43,10.15 53.43,10.15 53.58,9.8 53.58,9.8 53.43))')";
Uri countUrl(int skip) => Uri.https('iot.hamburg.de', '/v1.0/Datastreams', {
  r'$count': 'true',
  r'$top': '200',
  r'$skip': '$skip',
  r'$orderby': '@iot.id',
  r'$select': 'properties,observedArea',
  r'$filter':
      "properties/serviceName eq '$_infra' and (properties/layerName eq '$_motor' or properties/layerName eq '$_heavy') and $_area",
  r'$expand':
      r'Observations($orderby=phenomenonTime desc;$top=1;$select=phenomenonTime,result),Thing($select=properties,@iot.id)',
});

typedef CountKey = ({
  int id,
  DateTime start,
  DateTime end,
  String direction,
  double lat,
  double lon,
});
typedef HeavyShare = ({
  CountKey key,
  int total,
  int heavy,
  double mean,
  double deviation,
});
typedef _Counts = ({List<int> all, List<int> heavy});
const _bearings = {
  'Nord': 0,
  'Nordost': 45,
  'Ost': 90,
  'Südost': 135,
  'Süd': 180,
  'Südwest': 225,
  'West': 270,
  'Nordwest': 315,
};

int? directionBearing(String direction) {
  final parts = direction.split(' nach ');
  if (parts.length != 2) return null;
  final a = _bearings[parts.first], b = _bearings[parts.last];
  return a != null && b != null && (a - b).abs() == 180 ? b : null;
}

List<HeavyShare> motorShares(Iterable<Object?> rows, DateTime now) {
  final counts = <CountKey, _Counts>{};
  for (final row in rows) {
    if (row case {
      'properties': {'serviceName': _infra, 'layerName': String layer},
      'Thing': {
        '@iot.id': int id,
        'properties': {'richtung': String direction},
      },
      'observedArea': {'type': 'Point', 'coordinates': [num x, num y, ...]},
      'Observations': [{'phenomenonTime': String time, 'result': num count}],
    }) {
      if (![_motor, _heavy].contains(layer) ||
          directionBearing(direction) == null ||
          count < 0 ||
          count > 10000 ||
          !count.isFinite ||
          count != count.toInt() ||
          !(x > 9.8 && x < 10.15 && y > 53.43 && y < 53.58)) {
        continue;
      }
      final parts = time.split('/');
      if (parts.length != 2) continue;
      final start = DateTime.tryParse(parts.first),
          end = DateTime.tryParse(parts.last);
      if (start == null ||
          end == null ||
          !start.isUtc ||
          !end.isUtc ||
          // Hamburg includes the last whole second of a 5-minute bin.
          // Keep the original bounds in the key even for half-open feeds.
          (end.difference(start) != const Duration(minutes: 5) &&
              !(start.millisecondsSinceEpoch % 300000 == 0 &&
                  end.difference(start) == const Duration(seconds: 299))) ||
          end.isAfter(now) ||
          now.difference(end) > const Duration(minutes: 15)) {
        continue;
      }
      final key = (
        id: id,
        start: start,
        end: end,
        direction: direction,
        lat: y.toDouble(),
        lon: x.toDouble(),
      );
      final pair = counts[key] ??= (all: <int>[], heavy: <int>[]);
      (layer == _motor ? pair.all : pair.heavy).add(count.toInt());
    }
  }
  final result = <HeavyShare>[];
  for (final entry in counts.entries) {
    final h = entry.value.heavy.singleOrNull, n = entry.value.all.singleOrNull;
    if (n == null || h == null || n <= 0 || h > n) continue;
    final mean = (1 + h) / (2 + n);
    result.add((
      key: entry.key,
      total: n,
      heavy: h,
      mean: mean,
      deviation: math.sqrt(mean * (1 - mean) / (n + 3)),
    ));
  }
  return result;
}

typedef HeavySite = ({double along, HeavyShare share});
List<HeavySite> heavySites(
  DriveRoute route,
  List<HeavyShare> counts,
  List<RoadCrossing> levels,
) {
  final sites = <HeavySite>[];
  for (final share
      in counts.toList()..sort((a, b) => b.key.end.compareTo(a.key.end))) {
    final point = LatLng(share.key.lat, share.key.lon);
    final hit = projectRoad(route, point, 0, route.totalMeters);
    if (hit.error > 13 ||
        hit.offset < 20 ||
        hit.offset + 20 > route.totalMeters ||
        levels.any((c) => c.start <= hit.offset && c.end >= hit.offset)) {
      continue;
    }
    final direction = bearingOf(
      route.positionAt(hit.offset - 20),
      route.positionAt(hit.offset + 20),
    );
    if (((direction - directionBearing(share.key.direction)! + 180) % 360 - 180)
            .abs() >
        32) {
      continue;
    }
    if (sites.any(
      (s) =>
          const Distance()(LatLng(s.share.key.lat, s.share.key.lon), point) <
          45,
    )) {
      continue;
    }
    sites.add((along: hit.offset, share: share));
  }
  return sites..sort((a, b) => a.along.compareTo(b.along));
}

Future<List<HeavyShare>> _parse(List<String> pages, DateTime now) =>
    Isolate.run(() {
      final rows = <Object?>[];
      for (final page in pages) {
        rows.addAll((jsonDecode(page) as Map)['value'] as List);
      }
      return motorShares(rows, now);
    });

Future<List<HeavyShare>> loadShares(http.Client client) async {
  final pages = <String>[];
  for (var skip = 0; skip < 800; skip += 200) {
    final uri = countUrl(skip);
    final data = utf8.decode(
      await publicBytes(
        client,
        Uri.parse(uri.toString().replaceAll('+', '%20')),
        limit: 512 * 1024,
      ),
    );
    final response = jsonDecode(data);
    if (response is! Map || response['value'] is! List) {
      throw const FormatException('SensorThings');
    }
    pages.add(data);
    if ((response['value'] as List).length < 200 ||
        response['@iot.count'] == skip + 200) {
      break;
    }
  }
  return _parse(pages, DateTime.now().toUtc());
}

class HeavyPreview extends StatelessWidget {
  const HeavyPreview(this.drive, this.route, {super.key});
  final Drive drive;
  final DriveRoute route;
  @override
  Widget build(BuildContext context) => RouteCheck<List<HeavySite>>(
    drive: drive,
    route: route,
    title: 'Schwerverkehr im Hafenumfeld',
    icon: Icons.local_shipping_outlined,
    disclosure:
        'Fester Hamburger Ausschnitt ohne Standort. Infrarotzählungen · fünf Minuten · ungeprüfte Werte. Geschätzter Anteil unter der Annahme, dass schwere Fahrzeuge zur Kfz-Gesamtzahl gehören. $hamburgCredit',
    query: (client) async => heavySites(
      route,
      await loadShares(client),
      drive.routing.crossings(route),
    ),
    describe: (sites, now) {
      final info = drive.routing.info(route);
      final fresh = sites.where(
        (s) => now.difference(s.share.key.end) <= const Duration(minutes: 15),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fresh.isEmpty)
            const Text(
              'Keine aktuellen Zählpaare in Fahrtrichtung zugeordnet.',
            ),
          for (final site in fresh.take(5))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Nach ${meters(site.along)} · ${site.share.key.direction}',
              ),
              subtitle: Text(
                [
                  'Bis ${hamburgTimeLabel(site.share.key.end)} Uhr · ${site.share.heavy} schwere von ${site.share.total} Kfz',
                  'Anteil geschätzt ${(site.share.mean * 100).round()} % · Streuung ${(site.share.deviation * 100).ceil()} Prozentpunkte',
                  if (routeArrival(route, site.along, now, info) case final at?)
                    'Durchfahrt etwa ${hamburgTimeLabel(at)} Uhr',
                  if (info != null &&
                      !info.at.isAfter(now) &&
                      now.difference(info.at) < const Duration(minutes: 2) &&
                      (info.expires == null || info.expires!.isAfter(now)) &&
                      info.sections.any(
                        (s) =>
                            s.start <= site.along &&
                            s.end >= site.along &&
                            s.level > 0,
                      ))
                    'Verkehrslage meldet hier eine Verzögerung',
                ].join('\n'),
              ),
            ),
          const Text(
            'Eine Momentaufnahme. Hoher Schwerverkehrsanteil allein belegt keinen Stau. Fahrzeit unverändert.',
          ),
        ],
      );
    },
  );
}
