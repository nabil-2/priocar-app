import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:xml/xml.dart';

import 'route_check.dart';

const harbourZones =
    'https://geodienste.hamburg.de/HH_WFS_Evakuierungsgebiete?service=WFS&version=2.0.0&request=GetFeature&typeNames=app:evakuierungsgebiete&srsName=EPSG:4326';
const _gml = 'http://www.opengis.net/gml/3.2';
const _hh = 'http://www.deegree.org/app';

typedef _Ring = List<LatLng>;
_Ring _ring(XmlElement elem) {
  final text = elem
      .findAllElements('posList', namespace: _gml)
      .single
      .innerText;
  final parts = text.trim().split(RegExp(r'\s+')).map(double.parse).toList();
  if (parts.length < 8 || parts.length.isOdd || parts.length > 25000) {
    throw const FormatException('Zone');
  }
  final ring = <LatLng>[];
  for (var i = 0; i < parts.length; i += 2) {
    final x = parts[i], y = parts[i + 1];
    if (!(x > 9 && x < 11 && y > 53 && y < 54)) {
      throw const FormatException('Zone coordinates');
    }
    ring.add(LatLng(y, x));
  }
  if (ring.first != ring.last) throw const FormatException('Open ring');
  return ring;
}

bool _in(_Ring ring, LatLng p) {
  var inside = false;
  for (var i = 1; i < ring.length; i++) {
    final a = ring[i - 1], b = ring[i];
    if ((a.latitude > p.latitude) != (b.latitude > p.latitude) &&
        p.longitude <
            a.longitude +
                (b.longitude - a.longitude) *
                    (p.latitude - a.latitude) /
                    (b.latitude - a.latitude)) {
      inside = !inside;
    }
  }
  return inside;
}

List<String> zonesAt(Uint8List bytes, LatLng destination) {
  final xml = utf8.decode(bytes);
  if (xml.contains('<!DOCTYPE')) throw const FormatException('DOCTYPE');
  final root = XmlDocument.parse(xml).rootElement;
  final rows = root.findAllElements('evakuierungsgebiete', namespace: _hh);
  if (rows.isEmpty || rows.length > 300 || root.getAttribute('next') != null) {
    throw const FormatException('Zones');
  }
  final result = <String>{};
  for (final row in rows) {
    final label = row.getElement('gn', namespace: _hh)?.innerText.trim();
    if (label == null || label.isEmpty || label.length > 90) continue;
    for (final polygon in row.findAllElements('Polygon', namespace: _gml)) {
      if (polygon.getAttribute('srsName') != 'EPSG:4326') {
        throw const FormatException('CRS');
      }
      if (_in(
            _ring(polygon.findElements('exterior', namespace: _gml).single),
            destination,
          ) &&
          !polygon
              .findElements('interior', namespace: _gml)
              .any((e) => _in(_ring(e), destination))) {
        result.add(label);
      }
    }
  }
  return result.toList();
}

Future<List<String>> _zones(Uint8List bytes, LatLng destination) =>
    Isolate.run(() => zonesAt(bytes, destination));

Future<List<String>> loadZones(http.Client client, LatLng destination) async =>
    _zones(
      await publicBytes(client, Uri.parse(harbourZones), limit: 768 * 1024),
      destination,
    );

typedef FloodAlert = ({String headline, DateTime issued, DateTime expires});
FloodAlert? floodAlert(Object? raw, DateTime now) {
  if (raw is! Map ||
      raw['status'] != 'Actual' ||
      !['Alert', 'Update'].contains(raw['msgType']) ||
      raw['sent'] is! String ||
      raw['info'] is! List) {
    return null;
  }
  final sent = DateTime.tryParse(raw['sent'] as String);
  if (sent == null || !sent.isUtc || sent.isAfter(now)) return null;
  for (final info in raw['info'] as List) {
    if (info case {'headline': String title, 'expires': String end}) {
      if (title.length > 300 ||
          !RegExp(
            'sturmflut|hochwasser|überschwemmung',
            caseSensitive: false,
          ).hasMatch(title)) {
        continue;
      }
      final from = DateTime.tryParse(
        (info['effective'] ?? raw['sent']).toString(),
      );
      final expiry = DateTime.tryParse(end);
      if (expiry != null &&
          expiry.isUtc &&
          expiry.isAfter(now) &&
          from != null &&
          from.isUtc &&
          !from.isAfter(now)) {
        return (headline: title, issued: sent, expires: expiry);
      }
    }
  }
  return null;
}

Future<List<FloodAlert>> loadAlerts(http.Client client) async {
  Future<Object?> read(String path) async => jsonDecode(
    utf8.decode(
      await publicBytes(
        client,
        Uri.https('warnung.bund.de', '/api31/$path.json'),
        limit: 256 * 1024,
      ),
    ),
  );
  final dashboard = await read('dashboard/020000000000');
  if (dashboard is! List) throw const FormatException('NINA');
  final ids = <String>{};
  for (final row in dashboard.whereType<Map>()) {
    final id = row['id'];
    if (id is String &&
        RegExp(r'^[\w.-]{1,140}$').hasMatch(id) &&
        RegExp(
          'sturmflut|hochwasser|überschwemmung',
          caseSensitive: false,
        ).hasMatch(jsonEncode(row))) {
      ids.add(id);
    }
  }
  final result = <FloodAlert>[];
  for (final id in ids.take(3)) {
    final raw = await read('warnings/$id');
    if (raw is! Map || raw['identifier'] != id) continue;
    final alert = floodAlert(raw, DateTime.now().toUtc());
    if (alert != null) result.add(alert);
  }
  return result;
}
