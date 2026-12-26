import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:xml/xml.dart';
import 'municipal_data.dart';

/// Each layer fixes both its host and expected record type. GML 3.2 uses
/// latitude then longitude for the EPSG URN, unlike GeoJSON.
enum CityLayer {
  air('HH_WFS_Luftmessnetz', 'app:luftmessnetz_messwerte', 80),
  bikes('HH_WFS_Stadtrad', 'de.hh.up:stadtrad_stationen', 600),
  meters('HH_WFS_Parkscheinautomaten', 'de.hh.up:parkscheinautomaten', 400),
  garages('wfs_parkhaeuser', 'de.hh.up:parkhaeuser', 300),
  parkRide('HH_WFS_P_und_R', 'de.hh.up:p_und_r', 150);

  const CityLayer(this.path, this.type, this.maxRows);
  final String path, type;
  final int maxRows;
}

class CityFeature {
  const CityFeature(this.id, this.fields, this.points);
  final String id;
  final Map<String, String> fields;
  final Map<String, LatLng> points;
  String operator [](String key) => fields[key] ?? '';
  int? count(String key) => int.tryParse(this[key]);
  double? number(String key) {
    final n = double.tryParse(this[key].replaceFirst(',', '.'));
    return n != null && n.isFinite ? n : null;
  }

  LatLng? get location =>
      points['geom'] ?? points['punkt'] ?? points['position'];
}

Future<List<CityFeature>> cityFeatures(
  CityLayer layer, {
  required bool Function() current,
  LatLng? near,
  http.Client? client,
}) async {
  const crs = 'urn:ogc:def:crs:EPSG::4326';
  final query = {
    'service': 'WFS',
    'request': 'GetFeature',
    'version': '2.0.0',
    'typeNames': layer.type,
    'srsName': crs,
    'count': '${layer.maxRows}',
  };
  if (near != null) {
    final lat = double.parse(near.latitude.toStringAsFixed(3)),
        lon = double.parse(near.longitude.toStringAsFixed(3));
    query['bbox'] =
        '${(lat - .008).toStringAsFixed(4)},${(lon - .013).toStringAsFixed(4)},${(lat + .008).toStringAsFixed(4)},${(lon + .013).toStringAsFixed(4)},$crs';
  }
  final xml = await cityText(
    Uri.https('geodienste.hamburg.de', '/${layer.path}', query),
    current: current,
    client: client,
    limit: 1600000,
  );
  if (!current()) throw noCityData;
  return decodeFeatures(layer, xml);
}

List<CityFeature> decodeFeatures(CityLayer layer, String xml) {
  if (xml.length > 1600000 ||
      RegExp(r'<!DOCTYPE|<!ENTITY', caseSensitive: false).hasMatch(xml)) {
    throw noCityData;
  }
  try {
    final root = XmlDocument.parse(xml).rootElement;
    if (root.name.local != 'FeatureCollection') throw noCityData;
    final result = <CityFeature>[];
    final seen = <String>{};
    int members = 0;
    for (final member in root.childElements.where(
      (e) => e.name.local == 'member',
    )) {
      if (++members > layer.maxRows) throw noCityData;
      final node = member.childElements.singleOrNull;
      if (node == null || node.name.local != layer.type.split(':').last) {
        continue;
      }
      final id =
          node.attributes
              .where((a) => a.name.local == 'id')
              .firstOrNull
              ?.value ??
          '';
      if (id.isNotEmpty && !seen.add(id)) continue;
      final fields = <String, String>{};
      final points = <String, LatLng>{};
      for (final element in node.childElements) {
        final name = element.name.local;
        if (element.childElements.isEmpty) {
          final label = cleanCityLabel(
            element.innerText.replaceAll(RegExp(r'\s+'), ' '),
            max: 2048,
          );
          if (label.isNotEmpty) fields[name] = label;
          continue;
        }
        final position = element.descendantElements
            .where((el) => el.name.local == 'pos')
            .singleOrNull;
        if (position == null) continue;
        final pair = position.innerText.trim().split(RegExp(r'\s+'));
        if (pair.length != 2) continue;
        final loc = hamburgPoint([
          double.tryParse(pair[1]),
          double.tryParse(pair.first),
        ]);
        if (loc != null) points[name] = loc;
      }
      if (points.isNotEmpty) result.add(CityFeature(id, fields, points));
    }
    if (members > 0 && result.isEmpty) throw noCityData;
    return result;
  } on Exception {
    throw noCityData;
  }
}
