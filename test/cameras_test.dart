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

  test('opposing reports use the road at the camera, including on a bend', () {
    final back = Camera(_point(0, 40), 'Gegenrichtung', direction: 179);
    final ahead = Camera(_point(0, 110), 'Voraus', direction: 359);
    expect(CameraIndex.ahead([back, ahead], _here, 1)?.camera, ahead);
    final bend = [_here, _point(0, 90), _point(150, 90)];
    final west = Camera(_point(40, 90), 'West', direction: 270);
    final east = Camera(_point(70, 90), 'Ost', direction: 90);
    final hit = CameraIndex.ahead([back, west, east], _here, 0, route: bend);
    expect(hit?.camera, east);
    expect(hit?.meters, closeTo(160, .1));
    expect(CameraIndex.ahead([back, west], _here, 0, route: bend), isNull);
    final unknown = _camera(5, 65);
    expect(CameraIndex.ahead([unknown], _here, 0)?.camera, unknown);
    expect(CameraIndex([back, ahead]).nearby(_here), [back, ahead]);
  });

  test('route matching retains direct report details at a turn', () {
    final camera = Camera(
      _point(150, 100),
      'Mobil · 50 km/h',
      origin: CameraOrigin.direct,
      mobile: true,
      direction: 90,
      street: 'Am Markt',
    );
    final path = [_here, _point(0, 100), _point(200, 100)];
    expect(CameraIndex.ahead([camera], _here, null), isNull);
    expect(CameraIndex.ahead([camera], _here, 0), isNull);
    final hit = CameraIndex.ahead([camera], _here, 0, route: path);
    expect(hit?.camera, same(camera));
    expect(hit?.meters, closeTo(250, .01));
    expect(hit?.camera.direction, 90);
    expect(hit?.camera.street, 'Am Markt');
  });

  test(
    'route keeps cameras at the outside corner without extending its endpoints',
    () {
      final corner = _point(0, 100);
      final path = [_here, corner, corner, _point(130, 100)];
      final onBend = _camera(-7, 106);
      final outside = _camera(-15, 115);
      final behind = _camera(-1, -3);
      final pastEnd = _camera(133, 101);
      final opposing = Camera(onBend.point, 'Gegenrichtung', direction: 180);
      final others = [outside, behind, pastEnd, opposing];
      expect(CameraIndex.ahead(others, _here, null, route: path), isNull);
      final hit = CameraIndex.ahead(
        [...others, onBend],
        _here,
        null,
        route: path,
      );
      expect(hit?.camera, same(onBend));
      expect(hit?.meters, closeTo(100, .01));
    },
  );

  test('revisiting the starting point can still produce a future warning', () {
    final here = _camera(0, 0);
    final loop = [
      _here,
      _point(0, 100),
      _point(100, 100),
      _point(100, 0),
      _here,
    ];
    expect(
      CameraIndex.ahead([here], _here, null, route: loop)?.meters,
      closeTo(400, .01),
    );
  });
}
