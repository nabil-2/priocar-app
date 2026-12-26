import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show DistanceHaversine, LatLng;

import 'route.dart';

class RestData {
  const RestData(this.areas, this.chargingAvailable, this.received);

  final List<RestArea> areas;
  final bool chargingAvailable;
  final DateTime received;
}

class RestArea {
  const RestArea(
    this.place,
    this.direction,
    this.carSpaces,
    this.amenities,
    this.chargers,
  );

  final Place place;
  final String direction;
  // Published capacity and infrastructure only. Neither indicates live availability.
  final int carSpaces;
  final Set<String> amenities;
  final List<LatLng> chargers;
}

const _parking = 'parking_lorry';
const _charging = 'electric_charging_station';
const _budget = 512 * 1024;
const _failed = RouteException('Rastplatzdaten derzeit nicht verfügbar.');

/// Call only for an explicit search. Neither request includes a position or route.
Future<RestData> loadRestAreas(
  String road, {
  http.Client? client,
  required bool Function() current,
}) async {
  if (!RegExp(r'^A[1-9][0-9]{0,2}$').hasMatch(road)) {
    throw const RouteException('Autobahn von A1 bis A999 eingeben.');
  }
  void check() {
    if (!current()) throw const RouteException('Suche beendet.');
  }

  check();
  final transport = client ?? http.Client();
  Future<List<Map>> read(String service) async {
    final abort = Completer<void>();
    Future<List<Map>> fetch() async {
      final uri = Uri.https(
        'verkehr.autobahn.de',
        '/o/autobahn/$road/services/$service',
      );
      final req = http.AbortableRequest('GET', uri, abortTrigger: abort.future)
        ..followRedirects = false
        ..maxRedirects = 0;
      final response = await transport.send(req);
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > _budget) {
        await response.stream.listen(null).cancel();
        throw _failed;
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        check();
        if (bytes.length + chunk.length > _budget) throw _failed;
        bytes.add(chunk);
      }
      check();
      final json = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (json is! Map || json[service] is! List) throw _failed;
      final rows = json[service] as List;
      final items = rows
          .whereType<Map>()
          .where(
            (row) =>
                row['coordinate'] is Map &&
                row['title'] is String &&
                row['isBlocked'] != null &&
                row['future'] != null,
          )
          .toList();
      if (rows.isNotEmpty && items.isEmpty) throw _failed;
      return items
          .where(
            (row) =>
                (row['isBlocked'] == 'false' || row['isBlocked'] == false) &&
                row['future'] == false,
          )
          .toList();
    }

    try {
      return await fetch().timeout(const Duration(seconds: 8));
    } on Exception {
      check();
      throw _failed;
    } finally {
      abort.complete();
    }
  }

  try {
    final rows = await read(_parking);
    check();
    List<Map>? charging;
    try {
      charging = await read(_charging);
    } on RouteException {
      // A failure of the supplementary feed must not erase the parking data.
    }
    check();
    final points = <String, Set<LatLng>>{};
    for (final row in charging ?? const <Map>[]) {
      final parts = _title(row, road);
      final point = _point(row);
      if (parts.length != 3 || point == null) continue;
      final key = _side(parts.last);
      if (key != null) (points[key] ??= {}).add(point);
    }
    final areas = <RestArea>[];
    final seen = <LatLng>{};
    for (final row in rows) {
      final parts = _title(row, road);
      final point = _point(row);
      final name = _text(row['subtitle']);
      final description = row['description'];
      if (parts.length != 2 ||
          point == null ||
          name.isEmpty ||
          description is! List) {
        continue;
      }
      final car = description.whereType<String>().where(
        (s) => s.startsWith('PKW '),
      );
      if (car.length != 1) continue;
      final count = _capacity.firstMatch(car.single)?.group(1);
      if (count == null || !seen.add(point)) continue;
      final amenities = <String>{};
      if (row['lorryParkingFeatureIcons'] case final List icons) {
        for (final icon in icons.whereType<Map>()) {
          final label = _text(icon['description']);
          if ((icon['style'] == null || icon['style'] == '') &&
              _features.contains(label)) {
            amenities.add(label);
          }
        }
      }
      const distance = DistanceHaversine(roundResult: false);
      final nearby = (points[_side(name)] ?? const <LatLng>{}).where(
        (p) => distance(p, point) <= 250,
      );
      areas.add(
        RestArea(
          Place(name, point, restStop: true),
          parts[1],
          int.parse(count),
          Set.unmodifiable(amenities),
          List.unmodifiable(nearby),
        ),
      );
    }
    return RestData(List.unmodifiable(areas), charging != null, DateTime.now());
  } finally {
    if (client == null) transport.close();
  }
}

final _capacity = RegExp(r'^PKW Stellplätze:\s*([1-9][0-9]{0,3})$');
const _features = {
  'Toilette vorhanden',
  'Barrierefreie Toilettenkabine',
  'Dusche vorhanden',
  'Picknickmöglichkeiten',
  'Spielplatz',
  'Raststätte/Restaurant',
  'Tankstelle',
  'Tankstelle mit Raststätte',
  'Frischwasser',
  'Mülleimer',
  'Wildschutzzaun',
  'Lärmschutzwand',
  'Defibrillator',
  'Erste-Hilfe-Ausstattung',
  'Mautterminal',
  'Abwasserentsorgung/Chemietoilette',
  'Motel/Hotel',
  'Fitnessgerät',
  'Docstop',
};

String _text(Object? value) =>
    value is String &&
        value.length <= 160 &&
        !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(value)
    ? value.trim()
    : '';

List<String> _title(Map row, String road) {
  final fields = _text(row['title']).split('|').map((s) => s.trim()).toList();
  return fields.first == road && !fields.contains('') ? fields : const [];
}

// The two feeds may name different towns along the same carriageway. Require
// an explicit side in both place names, never match by proximity alone.
String? _side(String name) {
  final key = name
      .toLowerCase()
      .replaceAll(RegExp(r'[\s()-]+'), ' ')
      .trim()
      .replaceFirst(
        RegExp(
          r'^(autobahnraststätte|raststätte|rastanlage|rastplatz|pwc|t\+r) ',
        ),
        '',
      );
  return RegExp(r'^.+ (ost|west|nord|süd)$').hasMatch(key) ? key : null;
}

LatLng? _point(Map row) {
  final coord = row['coordinate'] as Map;
  double? number(Object? v) => v is num
      ? v.toDouble()
      : v is String
      ? double.tryParse(v)
      : null;
  final lat = number(coord['lat']), lon = number(coord['long']);
  // A generous bounding box for German motorways also rejects swapped axes.
  if (lat == null ||
      lon == null ||
      !(lat >= 47 && lat <= 56 && lon >= 5 && lon <= 16)) {
    return null;
  }
  return LatLng(lat, lon);
}
