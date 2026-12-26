import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/energy_terrain.dart';

/// Pixel centres in an entirely synthetic z10 raster.
LatLng sample(int column, {int tile = 540}) {
  const size = 1024 * 256;
  const y = (330 * 256 + 100.5) / size;
  final latitude =
      math.atan(math.exp(math.pi * (1 - 2 * y))) * 360 / math.pi - 90;
  return LatLng(latitude, (tile * 256 + column + .5) * 360 / size - 180);
}

Future<Uint8List> raster(Map<int, double?> columns) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  for (final entry in columns.entries) {
    final h = entry.value;
    if (h == null) continue;
    final color = ui.Color(0xff800000 + (256 * h).round());
    canvas.drawRect(
      ui.Rect.fromLTWH(entry.key.toDouble(), 100, 1, 1),
      ui.Paint()..color = color,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(256, 256);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return Uint8List.sublistView(data);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'fixed host, sorted unique tiles, original order, signed fractions and gaps',
    () async {
      final png = await raster({20: -1.5, 23: 0, 26: 1.5, 29: null, 32: 7});
      final seen = <String>[];
      final result = await terrainHeights(
        [
          sample(20, tile: 541),
          sample(20),
          sample(23),
          sample(26),
          sample(29),
          sample(32),
          sample(32, tile: 541),
        ],
        current: () => true,
        client: MockClient.streaming((req, _) async {
          expect(req.followRedirects, isFalse);
          expect(req.method, 'GET');
          seen.add(req.url.toString());
          return seen.length == 1
              ? http.StreamedResponse(Stream.value(png), 200)
              : http.StreamedResponse(const Stream.empty(), 404);
        }),
      );
      expect(seen, [
        for (final x in [540, 541])
          'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/10/$x/330.png',
      ]);
      expect(result, [null, -1.5, 0, 1.5, null, 7, null]);
    },
  );

  test(
    'smooth short runs, isolate impossible grades and a confirmed seam trough',
    () async {
      final png = await raster({
        20: 20,
        23: 24,
        26: 20,
        29: 400,
        32: 20,
        112: 23,
        113: 13,
        114: 24,
      });
      final result = await terrainHeights(
        [
          for (final x in [20, 23, 26, 29, 32, 113]) sample(x),
        ],
        current: () => true,
        client: MockClient((_) async => http.Response.bytes(png, 200)),
      );
      expect(result, [20, 22, 20, null, 20, null]);

      final slope = await raster({112: 9, 113: 13, 114: 17});
      expect(
        await terrainHeights(
          [sample(113)],
          current: () => true,
          client: MockClient((_) async => http.Response.bytes(slope, 200)),
        ),
        [13],
      );
    },
  );

  test('the two sides of the turnaround are smoothed separately', () async {
    final png = await raster({20: 0, 23: 40, 26: 40});
    final heights = await terrainHeights(
      [for (final x in [20,23,23,26]) sample(x)],
      current: () => true,
      returnStart: 2,
      client: MockClient((_) async => http.Response.bytes(png, 200)),
    );
    expect(heights, [0,40,40,40]);
  });

  test(
    'no requests for obsolete work, oversized areas or invalid latitudes',
    () async {
      final never = MockClient(
        (_) async => throw StateError('Unexpected request'),
      );
      for (final points in [
        [const LatLng(89, 10)],
        [for (var i = 0; i < 25; i++) sample(2, tile: i)],
      ]) {
        expect(
          await terrainHeights(points, current: () => true, client: never),
          everyElement(isNull),
        );
      }
      expect(
        await terrainHeights([sample(2)], current: () => false, client: never),
        [null],
      );
    },
  );

  test(
    'redirects, bad images and over-budget streams do not supply a height',
    () async {
      final oversized = await raster({20: 8});
      ByteData.sublistView(oversized).setUint32(16, 20000);
      for (final response in [
        http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'https://example.invalid/'},
        ),
        http.StreamedResponse(Stream.value([1, 2]), 200),
        http.StreamedResponse(Stream.value(oversized), 200),
        http.StreamedResponse(Stream.value(Uint8List(384 * 1024 + 1)), 200),
      ]) {
        expect(
          await terrainHeights(
            [sample(20)],
            current: () => true,
            client: MockClient.streaming((_, _) async => response),
          ),
          [null],
        );
      }
    },
  );

  test(
    'cancellation discards all partial results and prevents further downloads',
    () async {
      var calls = 0;
      final png = await raster({20: 8});
      final result = await terrainHeights(
        [sample(20), sample(20, tile: 541), sample(20, tile: 542)],
        current: () => calls < 2,
        client: MockClient((_) async {
          calls++;
          return http.Response.bytes(png, 200);
        }),
      );
      expect(calls, 2);
      expect(result, [null, null, null]);
    },
  );
}
