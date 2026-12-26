import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart' show LatLng;

import 'catalog_data.dart' show CatalogData;
import 'municipal_data.dart' show nearbyDistance;

/// In PCF1 order. Keep read-only entries separate from the live parking,
/// routing and bike models. A printed tariff is never a quote.
enum FacilityKind {
  garage('Parkhäuser', 100, 300),
  parkRide('P+R', 30, 150),
  meter('Parkscheinautomaten', 1700, 4000),
  bike('StadtRAD', 300, 600);

  const FacilityKind(this.label, this.min, this.max);
  final String label;
  final int min, max;
}

String _fold(String s) => s.toLowerCase().replaceAll('ß', 'ss');

class FacilityEntry {
  const FacilityEntry(
    this.kind,
    this.point,
    this.name,
    this.address,
    this.notes,
    this.tariff,
  );
  final FacilityKind kind;
  final LatLng point;
  final String name, address, notes, tariff;
}

typedef FacilityHit = ({FacilityEntry site, double meters});

class FacilityCatalog {
  const FacilityCatalog(this.stamp, this.entries, {required this.bundled});
  final DateTime stamp;
  final List<FacilityEntry> entries;
  final bool bundled;

  static Future<FacilityCatalog> load({
    Future<Uint8List?> Function()? read,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    try {
      final Uint8List? bytes = read == null
          ? await CatalogData.read('facilities')
          : await read();
      if (bytes != null) return await _decode(bytes, at, false);
    } catch (_) {
      // Unavailable platform channel, interrupted transfer or invalid update.
    }
    final data = await rootBundle.load('assets/drive/facilities.pcf');
    return _decode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      at,
      true,
    );
  }

  static Future<FacilityCatalog> _decode(
    Uint8List bytes,
    DateTime at,
    bool bundled,
  ) => Isolate.run(() => parse(bytes, at, bundled: bundled));

  static FacilityCatalog parse(
    Uint8List bytes,
    DateTime now, {
    bool bundled = false,
  }) {
    const bad = FormatException('Ortsverzeichnis beschädigt.');
    if (bytes.length < 32 || bytes.length > 4 << 20) throw bad;
    final data = ByteData.sublistView(bytes);
    final end = bytes.length - 4;
    if (data.getUint32(0) != 0x50434631 ||
        getCrc32(Uint8List.sublistView(bytes, 0, end)) != data.getUint32(end)) {
      throw bad;
    }
    final ms = data.getInt64(4);
    if (ms < DateTime.utc(2026).millisecondsSinceEpoch ||
        ms > now.millisecondsSinceEpoch + 300000) {
      throw bad;
    }
    var cursor = 12;
    int integer() {
      if (cursor + 4 > end) throw bad;
      cursor += 4;
      return data.getInt32(cursor - 4);
    }

    final unsafe = RegExp(
      r'[\p{Cc}\p{Cf}<>]|https?://',
      unicode: true,
      caseSensitive: false,
    );
    String field() {
      if (cursor + 2 > end) throw bad;
      final n = data.getUint16(cursor);
      cursor += 2;
      if (n > 2048 || cursor + n > end) throw bad;
      final value = const Utf8Decoder().convert(bytes, cursor, cursor + n);
      cursor += n;
      if (unsafe.hasMatch(value)) throw bad;
      return value;
    }

    final entries = <FacilityEntry>[];
    for (final kind in FacilityKind.values) {
      final count = integer();
      if (count < kind.min || count > kind.max) throw bad;
      final seen = <(int, int, String)>{};
      for (var i = 0; i < count; i++) {
        final lat = integer(), lon = integer();
        final name = field(),
            address = field(),
            notes = field(),
            tariff = field();
        if (lat < 53350000 ||
            lat > 53800000 ||
            lon < 9650000 ||
            lon > 10350000 ||
            name.trim().isEmpty ||
            !seen.add((lat, lon, name)) ||
            (kind == FacilityKind.bike &&
                (address.isNotEmpty ||
                    notes.isNotEmpty ||
                    tariff.isNotEmpty))) {
          throw bad;
        }
        entries.add(
          FacilityEntry(
            kind,
            LatLng(lat / 1e6, lon / 1e6),
            name,
            address,
            notes,
            tariff,
          ),
        );
      }
    }
    if (cursor != end) throw bad;
    return FacilityCatalog(
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      List.unmodifiable(entries),
      bundled: bundled,
    );
  }

  List<FacilityHit> nearby(
    LatLng center, {
    required double radius,
    FacilityKind? kind,
    String query = '',
  }) {
    final words = _fold(query.trim()).split(RegExp(r'\s+'));
    final found = <FacilityHit>[];
    for (final site in entries) {
      if (kind != null && kind != site.kind) continue;
      final distance = nearbyDistance(center, site.point);
      if (!distance.isFinite || distance > radius) continue;
      if (words.first.isNotEmpty) {
        final text = _fold('${site.name} ${site.address} ${site.notes}');
        if (!words.every(text.contains)) continue;
      }
      found.add((site: site, meters: distance));
    }
    return found..sort((a, b) => a.meters.compareTo(b.meters));
  }
}
