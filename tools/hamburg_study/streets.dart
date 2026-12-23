/// Capture a small set of public driving routes. Reuse those routes for
/// every simulated car. Geometry © OpenStreetMap contributors (ODbL).
library;

import 'dart:convert';
import 'dart:io';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/lanes.dart';

Future<void> main(List<String> args) async {
  final dir = Directory('${args.first}/routes')..createSync(recursive: true);
  final catalog = LaneCatalog.fromJson(
    jsonDecode(File('assets/drive/hamburg.json').readAsStringSync()),
  );
  const routes = {
    'Altona-Hauptbahnhof': '9.9342,53.5529;10.0053,53.5521',
    'Speicherstadt-Flughafen': '9.9899,53.5443;10.0069,53.6317',
    'Wandsbek-Altona': '10.0726,53.5716;9.9356,53.5525',
    'Barmbek-Dammtor': '10.0440,53.5880;9.9892,53.5607',
    'BerlinerTor-Elbchaussee': '10.0247,53.5524;9.8947,53.5473',
    'Eimsbuettel-Hamm': '9.9494,53.5799;10.0623,53.5532',
    'Alsterdorf-HafenCity': '10.0109,53.6072;9.9973,53.5411',
    'Rahlstedt-Barmbek': '10.1538,53.6057;10.0437,53.5873',
  };
  final client = HttpClient()..userAgent = 'PrioCar-HamburgStudy/1.0';
  final matched = <String, Object>{};
  try {
    for (final e in routes.entries) {
      final file = File('${dir.path}/${e.key}.json');
      if (!file.existsSync()) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final query = Uri.https(
          'routing.openstreetmap.de',
          '/routed-car/route/v1/driving/${e.value}',
          {'overview': 'full', 'geometries': 'geojson'},
        );
        final request = await client.getUrl(query);
        final response = await request.close();
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        final data = await response.transform(utf8.decoder).join();
        jsonDecode(data);
        file.writeAsStringSync(data);
      }
      final route = jsonDecode(file.readAsStringSync())['routes'][0];
      final path = [
        for (final p in route['geometry']['coordinates'])
          LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble()),
      ];
      final lights = catalog.alongRoute(path);
      final stops = [
        for (final a in lights)
          [a.meters, a.lane?.stream, a.lane?.junction, a.lane?.group],
      ];
      stdout.writeln(
        '${e.key} ${route["distance"]} m, ${stops.where((s) => s[1] != null).length} / ${stops.length}',
      );
      matched[e.key] = {
        'distance': route['distance'],
        'duration': route['duration'],
        'stops': stops,
      };
    }
    File('${args.first}/streets.json').writeAsStringSync(jsonEncode(matched));
  } finally {
    client.close(force: true);
  }
}
