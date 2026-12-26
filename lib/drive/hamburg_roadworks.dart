import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:xml/xml.dart';

import 'roadwork_time.dart';

const hamburgRoadworksUrl =
    'https://geodienste.hamburg.de/hh_wfs_baustellen?service=WFS&version=2.0.0&request=GetFeature&typeNames=de.hh.up:baustelle&srsName=EPSG:4326';
const _wfs = 'http://www.opengis.net/wfs/2.0';
const _gml = 'http://www.opengis.net/gml/3.2';
const _hh = 'https://registry.gdi-de.org/id/de.hh.up';

class Roadwork {
  const Roadwork._(
    this.title,
    this.scope,
    this.organization,
    this.point,
    this.begin,
    this.end,
    this.schedule,
    this.updated,
  );

  static Roadwork? fromFields({
    required String title,
    required String scope,
    required String organization,
    required LatLng point,
    required String begin,
    required String end,
    required DateTime? updated,
    required DateTime stamp,
  }) {
    final schedule = RoadworkSchedule.tryParse(begin, end, scope);
    if (schedule == null ||
        title.trim().isEmpty ||
        scope.trim().isEmpty ||
        title.length > 256 ||
        scope.length > 4096 ||
        organization.length > 256 ||
        !inHamburg(point.latitude, point.longitude)) {
      return null;
    }
    return Roadwork._(
      title,
      scope,
      organization,
      point,
      begin,
      end,
      schedule,
      updated != null && updated.isAfter(stamp.add(const Duration(minutes: 2)))
          ? null
          : updated,
    );
  }

  final String title, scope, organization, begin, end;
  final LatLng point;
  final RoadworkSchedule schedule;
  final DateTime? updated;

  // A published work can remain in the catalogue for years. Distinguish
  // the age of its last edit from that of the WFS query.
  bool historical(DateTime now) =>
      updated == null ||
      updated!.isAfter(now.add(const Duration(minutes: 2))) ||
      now.difference(updated!) > const Duration(days: 90);

  static Roadwork? _read(XmlElement row, DateTime stamp) {
    String field(String key) =>
        row.getElement(key, namespace: _hh)?.innerText.trim() ?? '';
    final point = row
        .getElement('tns_koordinate_value', namespace: _hh)
        ?.getElement('Point', namespace: _gml);
    if (point == null || point.getAttribute('srsName') != 'EPSG:4326') {
      return null;
    }
    // Hamburg serves x/y (longitude first) for this literal srsName.
    // Reject swapped axes and UTM instead of guessing the CRS.
    final xy = point
        .getElement('pos', namespace: _gml)
        ?.innerText
        .trim()
        .split(RegExp(r'\s+'));
    if (xy == null || xy.length != 2) return null;
    final lon = double.tryParse(xy[0]), lat = double.tryParse(xy[1]);
    if (lon == null || lat == null) return null;
    return fromFields(
      title: field('titel'),
      scope: field('umfang'),
      organization: field('organisation'),
      point: LatLng(lat, lon),
      begin: field('baubeginn'),
      end: field('bauende'),
      updated: hamburgTimestamp(field('letzteaktualisierung')),
      stamp: stamp,
    );
  }
}

bool inHamburg(double lat, double lon) =>
    lat >= 53.35 && lat <= 53.8 && lon >= 9.6 && lon <= 10.4;

class RoadworkSnapshot {
  const RoadworkSnapshot._(this.stamp, this.received, this.items, this.partial);
  final DateTime stamp, received;
  final List<Roadwork> items;
  final bool partial;

  bool fresh(DateTime now) =>
      !received.isAfter(now) &&
      !stamp.isAfter(received.add(const Duration(minutes: 2))) &&
      now.difference(stamp) < const Duration(minutes: 30);

  static RoadworkSnapshot parse(String xml, DateTime received) {
    if (xml.contains('<!DOCTYPE')) throw const FormatException('DOCTYPE');
    final root = XmlDocument.parse(xml).rootElement;
    final raw = root.getAttribute('timeStamp') ?? '';
    final stamp = hamburgTimestamp(raw);
    if (root.name.local != 'FeatureCollection' ||
        root.name.namespaceUri != _wfs ||
        stamp == null ||
        !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(raw)) {
      throw const FormatException('WFS FeatureCollection');
    }

    // numberReturned was 0 on a live response with 125 actual members.
    final rows = <String, XmlElement>{};
    final duplicates = <String>{};
    var count = 0, partial = root.getAttribute('next') != null;
    for (final member in root.findElements('member', namespace: _wfs)) {
      count++;
      final row = member.getElement('baustelle', namespace: _hh);
      final id = row?.getAttribute('id', namespace: _gml);
      if (row == null || id == null || id.isEmpty) {
        partial = true;
        continue;
      }
      if (rows.containsKey(id)) duplicates.add(id);
      rows[id] = row;
    }
    final matched = int.tryParse(root.getAttribute('numberMatched') ?? '');
    if (count == 0 && matched != 0 ||
        count > 2000 ||
        count > 0 && rows.isEmpty) {
      throw const FormatException('WFS members');
    }
    final items = <Roadwork>[];
    for (final entry in rows.entries) {
      if (duplicates.contains(entry.key)) {
        partial = true;
        continue;
      }
      final row = entry.value;
      // 'istfreigegeben' describes publication, never an open road.
      final published = row
          .getElement('istfreigegeben', namespace: _hh)
          ?.innerText
          .trim();
      final disruption = row
          .getElement('iststoerung', namespace: _hh)
          ?.innerText
          .trim();
      if (published == 'false' || disruption == 'false') continue;
      final item = Roadwork._read(row, stamp);
      if (published != 'true' || disruption != 'true' || item == null) {
        partial = true;
        continue;
      }
      items.add(item);
    }
    return RoadworkSnapshot._(
      stamp,
      received.toUtc(),
      List.unmodifiable(items),
      partial || matched != null && matched != count,
    );
  }
}

Future<RoadworkSnapshot> fetchRoadworks(
  http.Client client,
  DateTime Function() now,
) async {
  final request = http.Request('GET', Uri.parse(hamburgRoadworksUrl))
    ..followRedirects = false
    ..headers['Accept'] = 'application/gml+xml, application/xml, text/xml';
  final response = await client.send(request);
  const limit = 2 * 1024 * 1024;
  if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
    throw const FormatException('WFS response');
  }
  final data = BytesBuilder(copy: false);
  await for (final chunk in response.stream) {
    if (data.length + chunk.length > limit) {
      throw const FormatException('WFS size');
    }
    data.add(chunk);
  }
  return _decode(data.takeBytes(), now());
}

Future<RoadworkSnapshot> _decode(Uint8List bytes, DateTime received) =>
    Isolate.run(() => RoadworkSnapshot.parse(utf8.decode(bytes), received));
