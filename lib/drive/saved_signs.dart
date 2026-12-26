part of 'route_signs.dart';

/// The one slot is overwritten only on an explicit tap. Store public fields
/// and the rounded cell, never the requested point, route or raw response.
abstract final class SavedSigns {
  static const _key = 'hamburg.signs.v1';
  static const _limit = 192 * 1024;

  static String _box(LatLng point) => signUrl(point).queryParameters['bbox']!;

  static Future<bool> exists() async =>
      (await SharedPreferences.getInstance()).containsKey(_key);

  static Future<bool> remove() async =>
      (await SharedPreferences.getInstance()).remove(_key);

  static Future<bool> save(LatLng point, StreetData<RoadSign> data) async {
    final encoded = jsonEncode([
      _box(point),
      data.stamp.toUtc().toIso8601String(),
      data.partial,
      for (final s in data.rows)
        [
          s.post,
          s.street,
          s.number,
          s.text,
          s.reading,
          s.azimuth,
          s.point.longitude,
          s.point.latitude,
          s.captured.toUtc().toIso8601String(),
          s.order,
        ],
    ]);
    if (_decode(encoded, point, data.stamp) == null) return false;
    return (await SharedPreferences.getInstance()).setString(_key, encoded);
  }

  static Future<StreetData<RoadSign>?> read(LatLng point, DateTime now) async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) return _decode(raw, point, now);
    } catch (_) {
      // An unreadable slot can still be removed or explicitly overwritten.
    }
    return null;
  }

  static StreetData<RoadSign>? _decode(String raw, LatLng point, DateTime now) {
    if (raw.length > _limit || utf8.encode(raw).length > _limit) return null;
    final fields = jsonDecode(raw) as List;
    final box = _box(point);
    if (fields.length < 4 || fields.length > 303 || fields[0] != box) {
      return null;
    }
    final bounds = box.split(',').take(4).map(double.parse).toList();
    final stamp = DateTime.parse(fields[1] as String);
    if (!stamp.isUtc || stamp.isAfter(now)) return null;
    final rows = <RoadSign>[];
    for (final r in fields.skip(3).cast<List>()) {
      if (r.length != 10) return null;
      final s = (
        post: r[0] as String,
        street: r[1] as String,
        number: r[2] as String,
        text: r[3] as String,
        reading: r[4] as String,
        azimuth: (r[5] as num).toDouble(),
        point: LatLng((r[7] as num).toDouble(), (r[6] as num).toDouble()),
        captured: DateTime.parse(r[8] as String),
        order: r[9] as int,
      );
      if (s.post.isEmpty ||
          s.post.length > 128 ||
          s.street.length > 256 ||
          s.number.isEmpty ||
          s.number.length > 40 ||
          s.text.length > 140 ||
          s.reading.length > 100 ||
          !(s.azimuth >= 0 && s.azimuth <= 360) ||
          s.order < 1 ||
          !s.captured.isUtc ||
          s.captured.isAfter(stamp) ||
          !(s.point.longitude >= bounds[0] &&
              s.point.longitude <= bounds[2] &&
              s.point.latitude >= bounds[1] &&
              s.point.latitude <= bounds[3])) {
        return null;
      }
      rows.add(s);
    }
    return StreetData(rows, stamp, fields[2] as bool);
  }
}
