import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/lanes.dart';

const _here = LatLng(53.55, 10.0);

// Describe the test roads in metres east/north, encoded in Hamburg's lon/lat order.
LatLng _point(double x, double y) => LatLng(
  _here.latitude + y / 111195,
  _here.longitude + x / (111195 * math.cos(_here.latitude * math.pi / 180)),
);

List<double> _xy(LatLng p) => [p.longitude, p.latitude];

List<dynamic> _lane(
  int id, {
  String group = 'K1',
  String junction = '100',
  double x = 0,
  double y = 60,
  LatLng? approach,
  LatLng? departure,
  LatLng? exit,
}) => [
  id,
  junction,
  '$id',
  '3',
  '4',
  group,
  ..._xy(_point(x, y)),
  ..._xy(approach ?? _point(x, y - 15)),
  ..._xy(departure ?? _point(x, y + 15)),
  ..._xy(exit ?? _point(x, y + 40)),
];

LaneCatalog _catalog(List<List<dynamic>> rows) => LaneCatalog.fromJson({
  'version': 1,
  'names': {'100': 'Test crossing'},
  'lanes': rows,
});

void main() {
  test(
    'reads lane identity, geometry and street labels in the published schema',
    () {
      final catalog = _catalog([_lane(35), _lane(12, junction: '2')]);
      final first = catalog.lanes.first;
      expect(first.name, 'Test crossing');
      expect(first.stream, 35);
      expect(first.junction, '100');
      expect(first.group, 'K1');
      expect(first.stop.latitude, _point(0, 60).latitude);
      expect(first.approach.longitude, _here.longitude);
      expect(first.exit.latitude, _point(0, 100).latitude);
      expect(catalog.lanes.last.name, 'LSA 2');
      expect(
        () => LaneCatalog.fromJson({'version': 42}),
        throwsFormatException,
      );
      expect(_catalog([]).match(_here, 0), isNull);
    },
  );

  test('north wraps at 360 and nearest unambiguous stop is chosen first', () {
    final catalog = _catalog([_lane(2, y: 120, junction: '200'), _lane(1)]);
    for (final heading in [0.0, 1.0, 359.0, 360.0]) {
      final match = catalog.match(_here, heading);
      expect(match?.lane.stream, 1);
      expect(match?.meters, closeTo(60, .01));
    }
    expect(catalog.match(_point(0, 65), 0)?.lane.stream, 2);
    expect(catalog.match(_point(0, 122), 0), isNull);
  });

  test(
    'ignores malformed inputs, far roads, cross traffic and the wrong side',
    () {
      final catalog = _catalog([_lane(1)]);
      for (final heading in [
        -1.0,
        361.0,
        double.nan,
        double.infinity,
        180.0,
        270.0,
      ]) {
        expect(catalog.match(_here, heading), isNull);
      }
      expect(catalog.match(const LatLng(double.nan, 10), 0), isNull);
      expect(catalog.match(_point(0, -300), 0), isNull);
      expect(catalog.match(_point(18, 0), 0), isNull);
      expect(
        _catalog([_lane(1, approach: _point(0, 75))]).match(_here, 0),
        isNull,
      );
      expect(
        _catalog([_lane(1, approach: _point(15, 60))]).match(_here, 0),
        isNull,
      );
    },
  );

  test('adjacent movements can share a signal, never an ambiguous group', () {
    final a = _lane(10);
    final b = _lane(12, x: -3.2);
    final c = _lane(13, x: 3.2, group: 'K2');
    expect(_catalog([a, b]).match(_here, 0)?.lane.stream, 10);
    expect(_catalog([b, a]).match(_here, 0)?.lane.stream, 10);
    expect(_catalog([a, c]).match(_here, 0), isNull);
    expect(
      _catalog([a, c]).match(_here, 0, route: [_here, _point(0, 110)]),
      isNull,
    );
    expect(_catalog([a, _lane(20, junction: '200')]).match(_here, 0), isNull);
  });

  group('current turn indicators in free driving', () {
    final left = _lane(2, group: 'K2', exit: _point(-30, 80));
    final right = _lane(3, group: 'K3', exit: _point(30, 80));

    test('only an individual active direction can resolve a tie', () {
      final catalog = _catalog([left, right]);
      final a = catalog.match(_here, 0, indicators: 1);
      expect(a?.lane.stream, 2);
      expect(a?.usesIndicator, isTrue);
      expect(a?.meters, closeTo(60, .01));
      for (final mask in [0, 3, 5, -1]) {
        expect(catalog.match(_here, 0, indicators: mask), isNull);
      }
      expect(catalog.match(_here, 0, indicators: 2)?.lane.stream, 3);
      expect(catalog.match(_here, 0), isNull);
      expect(catalog.match(_here, 180, indicators: 1), isNull);
      expect(catalog.match(_point(0, -50), 0, indicators: 1), isNull);
    });

    test('leaves unambiguous groups and all route decisions alone', () {
      final single = _catalog([_lane(1)]);
      expect(single.match(_here, 0, indicators: 1)?.usesIndicator, isFalse);
      final catalog = _catalog([_lane(1), right]);
      final route = [_here, _point(0, 60), _point(0, 110)];
      final straight = catalog.match(_here, 0, indicators: 2, route: route);
      expect(straight?.lane.stream, 1);
      expect(straight?.usesIndicator, isFalse);
      expect(catalog.match(_here, 0, indicators: 2, route: []), isNull);
      expect(catalog.match(_here, 0, indicators: 1), isNull);
      expect(catalog.match(_here, 0, indicators: 2)?.lane.stream, 3);
    });

    test('requires a single matching group on one physical approach', () {
      for (final other in [
        _lane(4, exit: _point(-28, 79)),
        _lane(4, junction: '200'),
        _lane(4, y: 73),
        _lane(4, exit: _point(-18, 99)), // shallow fork
        _lane(4, exit: _point(0, 75)), // missing outbound heading
        _lane(4, exit: _point(2, 30)), // U-turn
        _lane(4, departure: _point(12, 72), exit: _point(-35, 83)),
      ]) {
        expect(_catalog([other, left]).match(_here, 0, indicators: 1), isNull);
      }
      final shared = _lane(1, group: 'K2', exit: _point(-29, 81));
      for (final rows in [
        [left, right, shared],
        [right, shared, left],
      ]) {
        expect(_catalog(rows).match(_here, 0, indicators: 1)?.lane.stream, 1);
      }
    });

    test('a turn cannot pull the fix over to an adjacent lane', () {
      final offset = _lane(2, x: -3.2, group: 'K2', exit: _point(-34, 80));
      final catalog = _catalog([_lane(1), offset]);
      expect(catalog.match(_here, 0, indicators: 1), isNull);
      final here = _point(-3.2, 0);
      expect(catalog.match(here, 0), isNull);
      expect(catalog.match(here, 0, indicators: 1)?.lane.stream, 2);
    });

    test('resolves both turn directions on published Hamburg geometry', () {
      final data = jsonDecode(
        File('assets/drive/hamburg.json').readAsStringSync(),
      );
      final catalog = LaneCatalog.fromJson(data);
      for (final (here, heading, side, stream) in [
        (const LatLng(53.5498411, 9.9725113), 108.54, 1, 35),
        (const LatLng(53.5499279, 9.9960093), 160.31, 2, 2017),
      ]) {
        expect(catalog.match(here, heading), isNull);
        final hit = catalog.match(here, heading, indicators: side);
        expect(hit?.lane.stream, stream);
        expect(hit?.usesIndicator, isTrue);
        expect(catalog.match(here, heading, indicators: 3), isNull);
      }
    });
  });

  test(
    'incomplete or misdirected planned routes never fall back to free driving',
    () {
      final catalog = _catalog([_lane(1)]);
      for (final route in <List<LatLng>>[
        [],
        [_here],
        [_here, _here],
        [_here, _point(0, -40)],
        [_here, _point(0, 60)],
        [_here, _point(0, 60), _point(-50, 60)],
        [_here, _point(0, 15), _point(30, 30), _point(30, 100)],
        [_point(0, 30), _point(0, 150)],
        [_here, const LatLng(999, 0)],
      ]) {
        expect(
          catalog.match(_here, 0, route: route),
          isNull,
          reason: route.toString(),
        );
      }
      expect(
        catalog.match(_here, 0, route: [_here, _point(0, 1000)])?.meters,
        closeTo(60, .01),
      );
    },
  );

  test(
    'uses the outbound lane where the same stop and first 15 m later diverge',
    () {
      final catalog = _catalog([
        _lane(1),
        _lane(2, group: 'K2', exit: _point(30, 80)),
      ]);
      final path = [_here, _point(0, 60), _point(0, 75)];
      expect(catalog.match(_here, 0), isNull);
      expect(catalog.match(_here, 0, route: path), isNull);
      expect(
        catalog.match(_here, 0, route: [...path, _point(0, 110)])?.lane.stream,
        1,
      );
      expect(
        catalog.match(_here, 0, route: [...path, _point(40, 82)])?.lane.stream,
        2,
      );
      expect(
        catalog.match(_here, 0, route: [...path, _point(-40, 82)]),
        isNull,
      );
    },
  );

  test('checks travel direction and reports distance along a bent route', () {
    final catalog = _catalog([_lane(1, x: 30)]);
    final route = [
      _here,
      _here,
      _point(30, 30),
      _point(30, 30),
      _point(30, 120),
    ];
    expect(
      catalog.match(_here, 45, route: route)?.meters,
      closeTo(30 + math.sqrt(1800), .1),
    );
    expect(catalog.match(_here, 245, route: route), isNull);
    expect(catalog.match(_here, 45), isNull);
  });

  test(
    'a lateral GPS offset cannot bend a parallel route through the wrong light',
    () {
      final catalog = _catalog([_lane(1)]);
      final parallel = [_point(14, 0), _point(14, 350)];
      expect(catalog.match(_here, 0, route: parallel), isNull);
      // A short next segment should retain the projected route's true heading.
      final matched = [_point(10, 0), _point(10, 1), _point(10, 120)];
      final onRoute = _catalog([_lane(2, x: 10)]);
      expect(onRoute.match(_here, 0, route: matched)?.meters, closeTo(60, .01));
    },
  );

  test('real Hamburg approaches work with or without a route', () {
    final data = jsonDecode(
      File('assets/drive/hamburg.json').readAsStringSync(),
    );
    final catalog = LaneCatalog.fromJson(data);
    expect(
      catalog.lanes.map((v) => v.stream).toSet().length,
      catalog.lanes.length,
    );
    for (final (here, heading, id, label) in [
      (
        const LatLng(53.5475256, 9.9873799),
        104.28,
        2421,
        'Willy-Brandt-Straße/Kleiner Burstah',
      ),
      (
        const LatLng(53.5427592, 9.9860717),
        81.87,
        16742,
        'Am Sandtorkai/Kehrwiedersteg',
      ),
    ]) {
      final lane = catalog.lanes.firstWhere((v) => v.stream == id);
      final free = catalog.match(here, heading);
      expect(free?.lane.stream, id);
      expect(free?.lane.name, label);
      expect(free?.meters, closeTo(70, .2));
      final routed = catalog.match(here, heading, route: [here, lane.exit]);
      expect(routed?.lane.stream, id);
      expect(routed?.meters, closeTo(70, .2));
      expect(
        catalog.match(here, (heading + 180) % 360)?.lane.junction,
        isNot(lane.junction),
      );
    }
  });
}
