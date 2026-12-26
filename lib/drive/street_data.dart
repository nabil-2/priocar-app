import 'dart:convert';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart' show LatLng;
import 'package:xml/xml.dart';

import 'roadwork_time.dart';

const hamburgCredit =
    'Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende · DL-DE BY 2.0';
const _wfs = 'http://www.opengis.net/wfs/2.0';
const _gml = 'http://www.opengis.net/gml/3.2';
const _hh = 'https://registry.gdi-de.org/id/de.hh.up';

Uri streetUrl(String service, String layer, {String? bbox, int? count}) =>
    Uri.https('geodienste.hamburg.de', '/$service', {
      'service': 'WFS',
      'version': '2.0.0',
      'request': 'GetFeature',
      'typeNames': 'de.hh.up:$layer',
      'srsName': 'EPSG:4326',
      if (bbox != null) 'bbox': '$bbox,EPSG:4326',
      if (count != null) 'count': '$count',
    });

extension StreetRow on XmlElement {
  String field(String key) =>
      getElement(key, namespace: _hh)?.innerText.trim() ?? '';
  List<LatLng> geometry(String kind, String coordinates) {
    final item = findAllElements(kind, namespace: _gml).singleOrNull;
    if (item == null || item.getAttribute('srsName') != 'EPSG:4326') {
      return const [];
    }
    final pos = item.findAllElements(coordinates, namespace: _gml).singleOrNull;
    if (pos == null || (pos.getAttribute('srsDimension') ?? '2') != '2') {
      return const [];
    }
    final parts = pos.innerText.trim().split(RegExp(r'\s+'));
    if (parts.length.isOdd || parts.length > 4000) return const [];
    final points = <LatLng>[];
    for (var i = 0; i < parts.length; i += 2) {
      final lon = double.tryParse(parts[i]),
          lat = double.tryParse(parts[i + 1]);
      if (lat == null ||
          lon == null ||
          !(lat > 53.3 && lat < 53.8 && lon > 9.6 && lon < 10.4)) {
        return const [];
      }
      points.add(LatLng(lat, lon));
    }
    return points;
  }

  LatLng? get location => geometry('Point', 'pos').singleOrNull;
}

class StreetData<T> {
  StreetData(this.rows, this.stamp, this.partial);
  final List<T> rows;
  final DateTime stamp;
  final bool partial;

  static StreetData<T> read<T>(
    Uint8List bytes,
    DateTime now,
    String layer,
    T? Function(XmlElement) parse, {
    int limit = 1000,
  }) {
    final xml = utf8.decode(bytes);
    if (xml.contains('<!DOCTYPE')) throw const FormatException('DOCTYPE');
    final root = XmlDocument.parse(xml).rootElement;
    final raw = root.getAttribute('timeStamp') ?? '';
    final stamp = hamburgTimestamp(raw);
    if (root.name.local != 'FeatureCollection' ||
        root.name.namespaceUri != _wfs ||
        stamp == null ||
        !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(raw) ||
        stamp.isAfter(now.add(const Duration(minutes: 2))) ||
        now.difference(stamp) > const Duration(hours: 24)) {
      throw const FormatException('WFS response');
    }
    final rows = <T>[], ids = <String>{};
    var count = 0;
    for (final member in root.findElements('member', namespace: _wfs)) {
      if (++count > limit) throw const FormatException('WFS limit');
      final row = member.getElement(layer, namespace: _hh);
      final id = row?.getAttribute('id', namespace: _gml);
      if (row == null || id == null || id.isEmpty || !ids.add(id)) continue;
      final data = parse(row);
      if (data != null) rows.add(data);
    }
    final matched = int.tryParse(root.getAttribute('numberMatched') ?? '');
    if (rows.isEmpty && (count > 0 || matched != 0)) {
      throw const FormatException('WFS data');
    }
    return StreetData(
      rows,
      stamp,
      rows.length != count ||
          root.getAttribute('next') != null ||
          (matched != null && matched > count) ||
          count == limit,
    );
  }
}
