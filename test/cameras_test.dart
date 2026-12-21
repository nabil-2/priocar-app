import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/cameras.dart';

const _here = LatLng(53.55, 10.0);

// Describe the roads in metres east and north from a fixed Hamburg location.
LatLng _point(double east, double north) => LatLng(
  _here.latitude + north / 111320,
  _here.longitude + east / (111320 * math.cos(_here.latitudeInRad)),
);

Camera _camera(double east, double north) =>
    Camera(_point(east, north), 'Blitzer');

void main() {
  test('decodes signed microdegrees, camera types and sparse street names', () {
    final index = CameraIndex.decode([
      '[[-33800000,151100000,0],[53550000,10000000,1]]',
      '{"53550000,10000000":"Mühlenstraße"}',
    ]);
    expect(index.items.first.point, const LatLng(-33.8, 151.1));
    expect(index.items.first.label, 'Blitzer');
    expect(index.items.first.street, isEmpty);
    expect(index.items.first.origin, CameraOrigin.offline);
    expect(index.items.first.mobile, isFalse);
    expect(index.items.last.point, _here);
    expect(index.items.last.label, 'Rotlicht');
    expect(index.items.last.street, 'Mühlenstraße');
  });

  test('the shipped index is sorted and resolves a Hamburg street offline', () {
    final index = CameraIndex.decode([
      for (final name in ['cameras', 'streets'])
        File('assets/drive/$name.json').readAsStringSync(),
    ]);
    expect(index.items.length, greaterThan(5000));
    var lastLat = -90.0;
    for (final camera in index.items) {
      final p = camera.point;
      if (!(p.latitude >= lastLat &&
          p.latitude <= 90 &&
          p.longitude.abs() <= 180)) {
        fail('Invalid or out-of-order camera at $p');
      }
      lastLat = p.latitude;
    }
    const here = LatLng(53.542973, 10.020577);
    final nearby = index.nearby(here);
    final bruteForce = index.items.where(
      (c) => CameraIndex.distance(here, c.point) <= 1800,
    );
    expect(nearby, orderedEquals(bruteForce));
    final camera = nearby.singleWhere(
      (c) => c.point == const LatLng(53.543973, 10.020577),
    );
    expect(camera.street, 'Amsinckstraße');
    final hit = CameraIndex.ahead(nearby, here, 0);
    expect(hit?.camera, same(camera));
    expect(hit?.meters, closeTo(111.32, .1));
  });

  test(
    'nearby includes both latitude edges and rejects distant side roads',
    () {
      final south = _camera(0, -1799);
      final north = _camera(0, 1799);
      final index = CameraIndex([
        _camera(0, -2100),
        _camera(0, -1801),
        south,
        _camera(1801, 0),
        _camera(1300, 1300),
        north,
        _camera(0, 1801),
        _camera(0, 2100),
      ]);
      expect(index.nearby(_here), [south, north]);
      expect(index.nearby(const LatLng(-35, 155)), isEmpty);
      expect(index.nearby(const LatLng(79, -20)), isEmpty);
      expect(CameraIndex([]).nearby(_here), isEmpty);
    },
  );

  test('distance and heading work across the 180-degree meridian', () {
    const here = LatLng(0, 179.999);
    const other = Camera(LatLng(0, -179.999), 'Blitzer');
    final nearby = CameraIndex([other]).nearby(here);
    expect(nearby, [other]);
    expect(CameraIndex.ahead(nearby, here, 90)?.meters, closeTo(222.64, .1));
    expect(CameraIndex.ahead(nearby, here, 270), isNull);
  });

  test('heading selects the closest forward camera within one kilometre', () {
    final front = _camera(2, 175);
    final back = _camera(0, -60);
    final east = _camera(70, 0);
    final cameras = [_camera(0, 450), back, east, _camera(35, 75), front];
    for (final heading in [359.0, 0.0, 1.0, 360.0]) {
      final hit = CameraIndex.ahead(cameras, _here, heading);
      expect(hit?.camera, same(front));
      expect(hit?.meters, closeTo(175, .1));
    }
    expect(CameraIndex.ahead(cameras, _here, 180)?.camera, same(back));
    expect(CameraIndex.ahead(cameras, _here, 90)?.camera, same(east));
    expect(CameraIndex.ahead(cameras, _here, null), isNull);
    expect(CameraIndex.ahead([_camera(0, 1001)], _here, 0), isNull);
    expect(
      CameraIndex.ahead([_camera(0, 999)], _here, 0)?.meters,
      closeTo(999, .01),
    );
  });

  test(
    'route follows a turn, rejecting the old heading and nearby parallel roads',
    () {
      final bend = _point(0, 200);
      final path = [_here, bend, bend, _point(700, 200)];
      final onRoute = _camera(500, 210);
      final straight = _camera(0, 250);
      final parallel = _camera(65, 220);
      final behind = _camera(0, -30);
      final others = [straight, parallel, behind];
      expect(CameraIndex.ahead(others, _here, 0, route: path), isNull);
      final hit = CameraIndex.ahead(
        [...others, onRoute],
        _here,
        null,
        route: path,
      );
      expect(hit?.camera, same(onRoute));
      expect(hit?.meters, closeTo(700, .01));
      final closer = _camera(0, 190);
      expect(
        CameraIndex.ahead([onRoute, closer], _here, 0, route: path)?.camera,
        same(closer),
      );
      expect(CameraIndex.ahead([straight], _here, 0, route: []), isNull);
      expect(CameraIndex.ahead([straight], _here, 0, route: [_here]), isNull);
    },
  );

  test(
    'route applies the 1 km limit to travel distance, not direct distance',
    () {
      final path = [_here, _point(0, 600), _point(700, 600)];
      final beyond = _camera(500, 600);
      expect(CameraIndex.distance(_here, beyond.point), lessThan(1000));
      expect(CameraIndex.ahead([beyond], _here, null, route: path), isNull);
    },
  );

  group('Dash provider', () {
    final now = DateTime.utc(2026, 12, 21, 12);
    final row = <String, Object>{
      'lat': _here.latitude,
      'lon': _here.longitude,
      'updated': now.millisecondsSinceEpoch,
      'street': 'Mühlenstraße',
      'label': 'Mobiler Blitzer',
      'speed': 50,
    };

    test('a valid alert preserves street, speed and timestamp', () {
      final camera = Camera.fromDash(row, now)!;
      expect(camera.point, _here);
      expect(camera.origin, CameraOrigin.dash);
      expect(camera.street, 'Mühlenstraße');
      expect(camera.label, 'Mobiler Blitzer · 50');
      expect(
        camera.updated?.millisecondsSinceEpoch,
        now.millisecondsSinceEpoch,
      );
      final fallback = Camera.fromDash({...row, 'label': '', 'speed': 0}, now);
      expect(fallback?.label, 'Blitzer');
    });

    test('rejects future observations and expires exactly at 15 seconds', () {
      expect(
        Camera.fromDash(row, now.subtract(const Duration(milliseconds: 1))),
        isNull,
      );
      expect(
        Camera.fromDash(row, now.add(const Duration(milliseconds: 14999))),
        isNotNull,
      );
      expect(
        Camera.fromDash(row, now.add(const Duration(seconds: 15))),
        isNull,
      );
    });

    test(
      'rejects missing data, invalid coordinates and malformed provider fields',
      () {
        expect(Camera.fromDash(null, now), isNull);
        expect(Camera.fromDash({}, now), isNull);
        for (final invalid in [
          {'lat': double.nan},
          {'lon': double.infinity},
          {'lat': -91.0},
          {'lon': 181.0},
          {'lat': 0.0, 'lon': 0.0},
          {'updated': 'yesterday'},
          {'updated': 9223372036854775807},
          {'updated': -1},
          {'street': 42},
          {'label': true},
        ]) {
          expect(Camera.fromDash({...row, ...invalid}, now), isNull);
        }
      },
    );

    test(
      'a nearby current alert takes priority and an expired or distant one falls back',
      () {
        final local = _camera(0, 75);
        final point = _point(0, 480);
        final live = {...row, 'lat': point.latitude, 'lon': point.longitude};
        final dash = Camera.fromDash(live, now);
        final hit = CameraIndex.ahead([local], _here, 0, dash: dash);
        expect(hit?.camera, same(dash));
        expect(hit?.meters, closeTo(480, .01));
        final stale = Camera.fromDash(
          live,
          now.add(const Duration(seconds: 16)),
        );
        expect(
          CameraIndex.ahead([local], _here, 0, dash: stale)?.camera,
          same(local),
        );
        expect(
          CameraIndex.ahead([local], _here, 0, dash: _camera(0, 5001))?.camera,
          same(local),
        );
      },
    );
  });
}
