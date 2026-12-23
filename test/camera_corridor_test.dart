import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/cameras.dart';

const _origin = LatLng(53.55, 10);
LatLng _point(double x, double y) => LatLng(
  _origin.latitude + y / 111320,
  _origin.longitude + x / (111320 * math.cos(_origin.latitudeInRad)),
);
Camera _camera(double x, double y) => Camera(_point(x, y), 'Fest');

void main() {
  test(
    'a sparse route includes side streets and circular endpoint caps up to 350 m',
    () {
      final path = [_origin, _point(150000, 0)];
      final on = _camera(70000, 0);
      final side = _camera(147000, -350);
      final start = _camera(-350, 0);
      final end = _camera(150200, 200);
      final items = [
        end,
        _camera(2000, 350.01),
        start,
        side,
        _camera(-270, -270),
        on,
        _camera(150351, 0),
      ];
      expect(
        CameraIndex.alongRoute(items, path),
        unorderedEquals([end, start, side, on]),
      );
      expect(
        CameraIndex.alongRoute(items, path.reversed.toList()),
        unorderedEquals([end, start, side, on]),
      );
    },
  );

  test(
    'loops and duplicate nodes keep one pin per site, with mobile reports preferred',
    () {
      final fixed = _camera(0, 700);
      final mobile = Camera(
        fixed.point,
        'Mobil',
        direction: 180,
        mobile: true,
        origin: CameraOrigin.direct,
        street: 'Am Park',
      );
      final near = _camera(160, 701);
      final path = [_origin, _point(0, 1800), _point(0, 1800), _origin];
      for (final items in [
        [fixed, mobile, near, fixed],
        [mobile, fixed, near],
      ]) {
        final result = CameraIndex.alongRoute(items, path);
        expect(result, unorderedEquals([mobile, near]));
        expect(result.singleWhere((c) => c.mobile).street, 'Am Park');
        expect(CameraIndex.ahead(result, _origin, 0, route: path), isNull);
      }
    },
  );

  test(
    'the corridor wraps in both directions and does not cross Greenwich',
    () {
      const path = [LatLng(0, 179), LatLng(0, -179)];
      const left = Camera(LatLng(.002, 179.99), 'A');
      const right = Camera(LatLng(-.002, -179.99), 'B');
      const mobile = Camera(LatLng(0, -180), 'C', mobile: true);
      for (final route in [path, path.reversed.toList()]) {
        final result = CameraIndex.alongRoute(const [
          Camera(LatLng(0, 0), 'Far'),
          Camera(LatLng(0, 180), 'D'),
          left,
          right,
          mobile,
        ], route);
        expect(result, unorderedEquals([left, right, mobile]));
      }
    },
  );

  test(
    'high-latitude strips account for convergence and reject invalid points',
    () {
      const path = [LatLng(-82.5, 1), LatLng(-82.4, 1)];
      const near = Camera(LatLng(-82.45, 1.023), 'West');
      const far = Camera(LatLng(-82.45, 1.025), 'East');
      const invalid = Camera(LatLng(double.nan, 1), 'Missing');
      expect(CameraIndex.alongRoute(const [invalid, far, near], path), [near]);
      expect(CameraIndex.alongRoute(const [near], const []), isEmpty);
      expect(
        CameraIndex.alongRoute(
          const [near],
          [path.first, invalid.point, path.last],
        ),
        isEmpty,
      );
    },
  );

  test(
    'diagonal grid lookup matches a full segment scan on unsorted candidates',
    () {
      final random = math.Random(9);
      final route = [
        for (var i = 0; i < 50; i++)
          _point(50000 * random.nextDouble(), 50000 * random.nextDouble()),
      ];
      final items = [
        for (var i = 0; i < 1500; i++)
          _camera(50000 * random.nextDouble(), 50000 * random.nextDouble()),
      ];
      bool exact(Camera camera) {
        final p = camera.point;
        math.Point<double> project(LatLng v) => math.Point(
          (v.longitude - p.longitude) * 111320 * math.cos(p.latitudeInRad),
          (v.latitude - p.latitude) * 111320,
        );
        var previous = project(route.first);
        for (final v in route.skip(1)) {
          final next = project(v);
          final diff = next - previous;
          final t =
              -(diff.x * previous.x + diff.y * previous.y) /
              (diff.x * diff.x + diff.y * diff.y);
          if ((previous + diff * t.clamp(0, 1)).magnitude <= 350) return true;
          previous = next;
        }
        return false;
      }

      expect(
        CameraIndex.alongRoute(items, route),
        orderedEquals(items.where(exact)),
      );
    },
  );
}
