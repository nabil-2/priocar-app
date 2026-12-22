import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route_overview.dart';

// Project back into screen coordinates to verify the usable map rectangle.
({double x, double y}) _screen(
  LatLng p,
  ({LatLng point, double zoom}) camera,
  double width,
  double height,
) {
  double mercator(double lat) {
    final s = math.sin(lat * math.pi / 180);
    return math.log((1 - s) / (1 + s)) / (4 * math.pi);
  }

  final world = 256 * math.pow(2, camera.zoom);
  final delta = (p.longitude - camera.point.longitude + 180) % 360 - 180;
  return (
    x: width / 2 + delta * world / 360,
    y:
        height / 2 +
        (mercator(p.latitude) - mercator(camera.point.latitude)) * world,
  );
}

void main() {
  test(
    'fits interior bends and centers the route in the unobscured region',
    () {
      const points = [
        LatLng(53.55, 10.01),
        LatLng(53.56, 9.91),
        LatLng(53.54, 10.09),
        LatLng(53.55, 10.02),
      ];
      final camera = fitRouteOverview(
        points,
        width: 720,
        height: 360,
        left: 192,
        right: 32,
        top: 24,
        bottom: 96,
      );
      for (final p in points) {
        final pixel = _screen(p, camera, 720, 360);
        expect(pixel.x, inInclusiveRange(192 + 32, 720 - 32 - 32));
        expect(pixel.y, inInclusiveRange(24 + 24, 360 - 96 - 24));
      }
      final nw = _screen(points[1], camera, 720, 360);
      final se = _screen(points[2], camera, 720, 360);
      expect((nw.x + se.x) / 2, closeTo(440, .001));
      expect((nw.y + se.y) / 2, closeTo(144, .001));
      expect(se.x - nw.x, greaterThan(350));
      final remaining = fitRouteOverview(
        points.skip(2),
        width: 720,
        height: 360,
      );
      expect(remaining.zoom, greaterThan(camera.zoom));
    },
  );

  test(
    'a north-south route at high latitude is centered in Mercator space',
    () {
      const points = [LatLng(65, 20), LatLng(75, 20)];
      final camera = fitRouteOverview(points, width: 320, height: 640);
      final south = _screen(points.first, camera, 320, 640);
      final north = _screen(points.last, camera, 320, 640);
      expect(camera.point.latitude, greaterThan(70.5));
      expect(south.x, closeTo(160, .001));
      expect(north.y, inInclusiveRange(30, 80));
      expect(640 - south.y, closeTo(north.y, .001));
    },
  );

  test('a route crossing the date line repeatedly fits on either heading', () {
    const points = [
      LatLng(-17, 179.85),
      LatLng(-17, -179.95),
      LatLng(-17, 179.95),
      LatLng(-17, -179.85),
    ];
    for (final route in [points, points.reversed]) {
      final camera = fitRouteOverview(route, width: 480, height: 360);
      expect(camera.point.longitude.abs(), closeTo(180, 1e-8));
      expect(camera.zoom, inInclusiveRange(10, 12));
      for (final p in points) {
        expect(_screen(p, camera, 480, 360).x, inInclusiveRange(32, 448));
      }
    }
  });

  test('single or repeated points honor insets even at maximum zoom', () {
    const goal = LatLng(53.55, 10.01);
    for (final route in [
      [goal],
      [goal, goal],
    ]) {
      final camera = fitRouteOverview(
        route,
        width: 320,
        height: 640,
        top: 180,
        right: 48,
      );
      final pixel = _screen(goal, camera, 320, 640);
      expect(camera.zoom, 18);
      expect(pixel.x, closeTo(136, .001));
      expect(pixel.y, closeTo(410, .001));
    }
  });

  test('tiny viewports, poles and invalid input yield bounded cameras', () {
    final camera = fitRouteOverview(
      const [LatLng(90, 0), LatLng(-90, 170)],
      width: 2,
      height: 0,
      bottom: 80,
      right: 180,
      left: 48,
    );
    expect(camera.zoom, 2);
    expect(camera.point.latitude, inInclusiveRange(-85.052, 85.052));
    expect(camera.point.longitude, inInclusiveRange(-180, 180));
    final polar = fitRouteOverview(
      const [LatLng(double.nan, 0), LatLng(90, 10), LatLng(0, 181)],
      width: double.infinity,
      height: double.nan,
    );
    expect(polar.point.latitude, closeTo(85.05112878, 1e-6));
    expect(polar.point.longitude, 10);
    expect(fitRouteOverview(const [], width: 0, height: 0).zoom, 2);
  });

  test('large lazy polylines are consumed once', () {
    var visited = 0;
    Iterable<LatLng> route() sync* {
      for (var i = 0; i <= 100000; i++) {
        visited++;
        yield LatLng(52, 9 + i / 100000);
      }
    }

    final camera = fitRouteOverview(route(), width: 400, height: 800);
    expect(visited, 100001);
    expect(camera.point.longitude, closeTo(9.5, 1e-8));
    expect(camera.point.latitude, closeTo(52, 1e-8));
    expect(camera.zoom, inInclusiveRange(8, 10));
  });
}
