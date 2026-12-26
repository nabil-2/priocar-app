import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;

const _zoom = 10;
const _tiles = 1 << _zoom;
const _side = 256;
const _world = _side * _tiles;
const _tileLimit = 384 * 1024;
const _deadline = Duration(seconds: 12);
typedef _Sample = ({int index, int x, int y});

/// On explicit request only. Mapzen Terrain Tiles on AWS, as in TerrainStyle.kt.
/// Heights in metres, in input order. Use only local differences: source datums
/// can vary and terrain need not follow a bridge deck or a tunnel. Null means
/// missing, suspect, outside the budget, or cancelled. No persistent tile cache.
Future<List<double?>> terrainHeights(
  List<LatLng> samples, {
  required bool Function() current,
  Future<bool> Function()? networkAllowed,
  http.Client? client,
  int? returnStart,
}) async {
  final heights = List<double?>.filled(samples.length, null);
  if (!current() || samples.isEmpty) return heights;
  final points = List<LatLng>.of(samples, growable: false);
  final groups = <int, List<_Sample>>{};
  for (final (i, p) in points.indexed) {
    if (!(p.latitude.abs() <= 85.05112878 && p.longitude.abs() <= 180)) {
      continue;
    }
    final x = ((p.longitude + 180) * _world / 360).floor() % _world;
    final mercator = math.log(math.tan(math.pi / 4 + p.latitudeInRad / 2));
    final y = ((_world / 2) * (1 - mercator / math.pi))
        .floor()
        .clamp(0, _world - 1)
        .toInt();
    final id = (y ~/ _side) * _tiles + (x ~/ _side);
    (groups[id] ??= []).add((index: i, x: x % _side, y: y % _side));
    // Do not download a fragment of a long trip that cannot fit the tile budget.
    if (groups.length > 24) return heights;
  }
  if (groups.isEmpty) return heights;
  final transport = client ?? http.Client();
  final clock = Stopwatch()..start();
  var remaining = 4 * 1024 * 1024;
  var stop = false;
  Future<ByteData?> read(int id, Completer<void> abort) async {
    final url = Uri.https(
      's3.amazonaws.com',
      '/elevation-tiles-prod/terrarium/$_zoom/${id % _tiles}/${id ~/ _tiles}.png',
    );
    final request =
        http.AbortableRequest('GET', url, abortTrigger: abort.future)
          ..followRedirects = false
          ..maxRedirects = 0;
    final response = await transport.send(request);
    if (abort.isCompleted ||
        response.statusCode != 200 ||
        (response.contentLength ?? 0) > math.min(remaining, _tileLimit)) {
      if (response.statusCode != 404) stop = true;
      await response.stream.listen(null).cancel();
      return null;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (abort.isCompleted) return null;
      remaining -= chunk.length;
      if (!current() ||
          remaining < 0 ||
          bytes.length + chunk.length > _tileLimit) {
        stop = true;
        return null;
      }
      bytes.add(chunk);
    }
    if (abort.isCompleted || !current() || clock.elapsed >= _deadline) {
      return null;
    }
    return _decode(bytes.takeBytes());
  }

  try {
    // One GET per coarse tile, in tile order rather than direction of travel.
    final ids = groups.keys.toList()..sort();
    for (final id in ids) {
      if (networkAllowed != null) {
        try {
          if (!await networkAllowed().timeout(const Duration(seconds: 2))) {
            break;
          }
        } catch (_) {
          break;
        }
      }
      if (!current() || stop || remaining <= 0 || clock.elapsed >= _deadline) {
        break;
      }
      final abort = Completer<void>();
      final timeout = clock.elapsed + const Duration(seconds: 3);
      final watch = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (!abort.isCompleted &&
            (!current() ||
                clock.elapsed >= timeout ||
                clock.elapsed >= _deadline)) {
          abort.complete();
        }
      });
      try {
        final pixels = await Future.any<ByteData?>([
          read(id, abort),
          abort.future.then<ByteData?>((_) => null),
        ]);
        if (pixels == null || !current() || clock.elapsed >= _deadline) {
          continue;
        }
        for (final sample in groups[id]!) {
          heights[sample.index] = _height(pixels, sample, points[sample.index]);
        }
      } on Exception {
        // Unavailable or unreadable tiles are gaps. Never expose request URLs.
      } finally {
        watch.cancel();
        if (!abort.isCompleted) abort.complete();
      }
    }
  } finally {
    if (client == null) transport.close();
  }
  if (!current()) return List<double?>.filled(points.length, null);
  if (returnStart != null && returnStart > 0 && returnStart < points.length) {
    return [
      ..._profile(
        points.sublist(0, returnStart),
        heights.sublist(0, returnStart),
      ),
      ..._profile(points.sublist(returnStart), heights.sublist(returnStart)),
    ];
  }
  return _profile(points, heights);
}

Future<ByteData?> _decode(Uint8List png) async {
  if (png.length < 33) return null;
  final h = ByteData.sublistView(png);
  // Check signature, IHDR and dimensions before allocating a decoded image.
  if (h.getUint32(0) != 0x89504e47 ||
      h.getUint32(4) != 0x0d0a1a0a ||
      h.getUint32(8) != 13 ||
      h.getUint32(12) != 0x49484452 ||
      h.getUint32(16) != _side ||
      h.getUint32(20) != _side ||
      png[24] != 8 ||
      !const {2, 3, 6}.contains(png[25])) {
    return null;
  }
  final codec = await ui.instantiateImageCodec(png);
  try {
    if (codec.frameCount != 1) return null;
    final image = (await codec.getNextFrame()).image;
    try {
      if (image.width != _side || image.height != _side) return null;
      return await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

double? _height(ByteData pixels, _Sample s, LatLng p) {
  double? at(int x) {
    final i = 4 * (s.y * _side + x);
    if (pixels.getUint8(i + 3) != 255) return null;
    final value = ((pixels.getUint32(i) >> 8) - 0x800000) / 256;
    return value >= -500 && value <= 9000 ? value : null;
  }

  final h = at(s.x);
  if (h == null) return null;
  // TerrainRepair.kt targets a narrow Hamburg seam in z14/15. At z10 do
  // not reuse that correction or paint over a genuine slope. Withhold an
  // isolated trough only when both neighbouring pixels corroborate it.
  if (p.latitude >= 53 &&
      p.latitude <= 54 &&
      (p.longitude - 10).abs() <= 360 / _world &&
      s.x > 0 &&
      s.x < _side - 1) {
    final west = at(s.x - 1), east = at(s.x + 1);
    if (west != null &&
        east != null &&
        (west - east).abs() <= 3 &&
        math.min(west, east) - h >= 4) {
      return null;
    }
  }
  return h;
}

List<double?> _profile(List<LatLng> points, List<double?> raw) {
  // A 200–400 m sample spacing is expected. Do not average across gaps.
  const distance = DistanceHaversine(roundResult: false);
  final jumps = <int>{};
  for (var i = 1; i < raw.length; i++) {
    final a = raw[i - 1], b = raw[i];
    if (a == null || b == null) continue;
    final metres = distance(points[i - 1], points[i]);
    if ((b - a).abs() > 10 + .25 * metres) jumps.add(i);
  }
  // Prefer dropping one spike to throwing away both sound neighbours.
  for (final i in jumps) {
    if (jumps.contains(i + 1)) raw[i] = null;
  }
  for (final i in jumps) {
    if (raw[i - 1] != null && raw[i] != null) {
      raw[i - 1] = raw[i] = null;
    }
  }
  final result = List<double?>.filled(raw.length, null);
  for (var i = 1; i + 1 < raw.length; i++) {
    final a = raw[i - 1], b = raw[i], c = raw[i + 1];
    if (a == null || b == null || c == null) continue;
    if (distance(points[i - 1], points[i]) <= 500 &&
        distance(points[i], points[i + 1]) <= 500) {
      result[i] = (a + 2 * b + c) / 4;
      // Only carry an endpoint into the profile when a contiguous
      // three-sample window supports it. Keep the two directions separate.
      result[i - 1] ??= a;
      result[i + 1] ??= c;
    }
  }
  return result;
}
