import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart' show LatLng;

import 'bus_lanes.dart';
import 'catalog_data.dart' show CatalogData;
import 'hamburg_roadworks.dart';
import 'roadwork_time.dart';
import 'route_check.dart' show hamburgTimeLabel;

/// A local planning record never enters the current traffic feeds or the
/// navigation warning state. No network request is made by this reader.
class RoadStore {
  const RoadStore();

  Future<Uint8List?> read() => CatalogData.read('roads');
  Future<DateTime?> checked() => CatalogData.checked('roads');
  Future<Uint8List> initial() async {
    final data = await rootBundle.load('assets/drive/roads.json');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

typedef StoredCamera = ({String label, LatLng point});

class RoadCatalog {
  RoadCatalog._(
    this.buses,
    this.cameras,
    this.works,
    this.stamps,
    this.checked,
    this.initial,
  );
  final List<BusLine> buses;
  final List<StoredCamera> cameras;
  final List<Roadwork> works;
  final Map<String, DateTime> stamps;
  final DateTime? checked;
  final bool initial;

  DateTime get cameraStamp {
    final a = stamps['verkehrskameras']!,
        b = stamps['verkehr_kameras_internet']!;
    return a.isBefore(b) ? a : b;
  }

  String label(DateTime stand, DateTime now) {
    final check = checked;
    return [
      initial ? 'Mitgelieferter Bestand' : 'Offline-Bestand',
      'Stand ${hamburgTimeLabel(stand)} Uhr',
      if (!initial)
        check == null || check.isAfter(now)
            ? 'Prüfzeit unbekannt'
            : 'geprüft ${hamburgTimeLabel(check)} Uhr',
      if (stand.isAfter(now) ||
          now.difference(stand) >= const Duration(days: 1) ||
          !initial &&
              (check == null ||
                  check.isAfter(now) ||
                  now.difference(check) >= const Duration(days: 1)))
        'Stand veraltet oder ungeklärt',
    ].join(' · ');
  }

  static Future<RoadCatalog?> load(
    DateTime now, {
    RoadStore store = const RoadStore(),
  }) async {
    Future<DateTime?> checked() async {
      try {
        return await store.checked();
      } catch (_) {
        return null;
      }
    }

    try {
      final before = await checked();
      final bytes = await store.read();
      if (bytes != null) {
        final after = await checked();
        return await _decode(
          bytes,
          now,
          before == after ? before : null,
          false,
        );
      }
    } catch (_) {
      // A broken or changing download must not hide the shipped inventory.
    }
    try {
      return await _decode(await store.initial(), now, null, true);
    } catch (_) {
      return null;
    }
  }

  static Future<RoadCatalog> _decode(
    Uint8List bytes,
    DateTime now,
    DateTime? checked,
    bool initial,
  ) => Isolate.run(() => parse(bytes, now, checked: checked, initial: initial));

  static RoadCatalog parse(
    Uint8List bytes,
    DateTime now, {
    DateTime? checked,
    bool initial = false,
  }) {
    void valid(bool ok) {
      if (!ok) throw const FormatException('Hamburg roads');
    }

    valid(bytes.isNotEmpty && bytes.length <= 8 << 20);
    final root = jsonDecode(utf8.decode(bytes)) as Map;
    valid(root['version'] == 1 && (root['initial'] == true) == initial);
    final layers = root['layers'] as Map, sources = root['sources'] as Map;
    DateTime timestamp(String value) {
      final instant = hamburgTimestamp(value);
      if (!value.endsWith('Z') || instant == null) {
        throw const FormatException('Hamburg roads timestamp');
      }
      return instant;
    }

    final asOf = timestamp(root['asOf'] as String);
    valid(!asOf.isAfter(now.add(const Duration(minutes: 2))));
    final stamps = <String, DateTime>{};
    Iterable<List> rows(
      String layer,
      String service,
      int min,
      int max,
      int width,
    ) sync* {
      final data = layers[layer] as List;
      valid(
        sources[layer] ==
            'https://geodienste.hamburg.de/$service?service=WFS&version=2.0.0&request=GetFeature&typeNames=de.hh.up:$layer&srsName=EPSG:4326',
      );
      valid(data.length == 2);
      final stamp = timestamp(data[0] as String);
      valid(
        !stamp.isAfter(now.add(const Duration(minutes: 2))) &&
            !stamp.isAfter(asOf.add(const Duration(minutes: 2))) &&
            asOf.difference(stamp) <= const Duration(days: 1),
      );
      stamps[layer] = stamp;
      final items = data[1] as List;
      valid(items.length >= min && items.length <= max);
      for (final item in items) {
        final row = item as List;
        valid(row.length == width);
        yield row;
      }
    }

    String text(Object? s, int limit) {
      final v = s as String;
      valid(v.trim().isNotEmpty && v.length <= limit);
      return v;
    }

    LatLng point(Object? x, Object? y) {
      final lon = (x as num).toDouble(), lat = (y as num).toDouble();
      valid(lon > 9.6 && lon < 10.4 && lat > 53.3 && lat < 53.8);
      return LatLng(lat, lon);
    }

    final buses = <BusLine>[];
    for (final r in rows(
      'busfahrstreifen',
      'wfs_hh_busfahrstreifen',
      350,
      1000,
      5,
    )) {
      final xy = r[4] as List;
      valid(xy.length.isEven && xy.length >= 4 && xy.length <= 4000);
      buses.add((
        street: text(r[0], 256),
        bikes: r[1] as bool,
        taxis: r[2] as bool,
        shared: r[3] as bool,
        line: [for (var i = 0; i < xy.length; i += 2) point(xy[i], xy[i + 1])],
      ));
    }
    final cameras = <StoredCamera>[];
    for (final layer in ['verkehrskameras', 'verkehr_kameras_internet']) {
      for (final r in rows(
        layer,
        'wfs_verkehrskameras',
        layer == 'verkehrskameras' ? 12 : 10,
        300,
        3,
      )) {
        cameras.add((label: text(r[0], 160), point: point(r[1], r[2])));
      }
    }
    final works = <Roadwork>[];
    if (!initial) {
      for (final r in rows('baustelle', 'hh_wfs_baustellen', 35, 2000, 8)) {
        final work = Roadwork.fromFields(
          title: r[0] as String,
          scope: r[1] as String,
          organization: r[2] as String,
          point: point(r[6], r[7]),
          begin: r[3] as String,
          end: r[4] as String,
          updated: hamburgTimestamp(r[5] as String),
          stamp: stamps['baustelle']!,
        );
        if (work == null) throw const FormatException('Baustelle');
        works.add(work);
      }
    }
    valid(stamps.length == layers.length && sources.length == layers.length);
    return RoadCatalog._(buses, cameras, works, stamps, checked, initial);
  }
}
