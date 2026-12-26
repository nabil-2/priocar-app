import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/rest_access.dart';
import 'package:priobike/drive/route.dart';

LatLng _point(double east, [double north = 0]) =>
    LatLng(53 + north / 111320, 10 + east / 67000);

DriveRoute _route(
  List<LatLng> points, {
  int? seconds = 600,
  bool offline = false,
}) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'offline': offline,
  'routes': [
    {
      'duration': seconds,
      'geometry': {
        'coordinates': [
          for (final p in points) [p.longitude, p.latitude],
        ],
      },
    },
  ],
});

void main() {
  final start = _point(-2400), end = _point(2400);
  final south = _point(0, -85), north = _point(0, 85);
  final direct = _route([start, end]);
  final access = [
    start,
    _point(-500),
    _point(-220, -65),
    south,
    _point(220, -65),
    _point(500),
    end,
  ];

  test('only clearly right-hand sites on a timed pass are shortlisted', () {
    final p = restApproach(direct, south, 300)!;
    expect(p.at, closeTo(direct.totalMeters / 2, .1));
    expect(p.seconds, closeTo(300, .1));
    expect(p.offset, closeTo(85, .1));
    for (final site in [
      north,
      _point(0, -8),
      _point(0, -500),
      _point(2350, -80),
    ]) {
      expect(restApproach(direct, site, 300), isNull);
    }
    expect(
      restApproach(_route([start, end], seconds: null), south, 300),
      isNull,
    );
    expect(restApproach(direct, south, double.nan), isNull);
  });

  test('the motorway must match exactly on the current segment', () {
    const steps = [
      [0.0, 'A 7', 'A 70', '', ''],
      [200.0, '', 'A 1 / A 7', '', ''],
      [450.0, 'A7', '', '', ''],
      [550.0, '', 'Zubringer zur A 7', '', ''],
      [650.0, '', 'A 7;E 45', '', ''],
    ];
    expect(restRoadMatches(steps, 100, 'A7'), isFalse);
    expect(restRoadMatches(steps, 200, 'A7'), isTrue);
    expect(restRoadMatches(steps, 301, 'A1'), isTrue);
    expect(restRoadMatches(steps, 500, 'A7'), isFalse);
    expect(restRoadMatches(steps, 600, 'A7'), isFalse);
    expect(restRoadMatches(steps, 700, 'A7'), isTrue);
    expect(restRoadMatches([], 200, 'A7'), isFalse);
  });

  test('charger across the median or at the road centre is excluded', () {
    final approach = restApproach(direct, south, 300)!;
    expect(restChargerOnSide(direct, approach, _point(150, -100)), isTrue);
    expect(restChargerOnSide(direct, approach, north), isFalse);
    expect(restChargerOnSide(direct, approach, _point(0, -5)), isFalse);
  });

  test('direction precedes time preference even on repeated passages', () {
    final loop = _route([start, end, start, end]);
    expect(restApproach(loop, north, 10)!.seconds, closeTo(300, .1));
    expect(restApproach(loop, south, 15)!.seconds, closeTo(100, .1));
    expect(restApproach(loop, south, 520)!.seconds, closeTo(500, .1));
    final late = restApproach(loop, south, 520)!;
    expect(restApproach(loop, south, 15, after: 3000), late);
    expect(restApproach(loop, south, 15, after: late.at), isNull);
    final via = _route([start, end, ...access]);
    expect(restAccess(loop, late, south, via, via.offsetAtVertex(5)), isTrue);
    expect(
      restAccess(loop, late, south, via, via.offsetAtVertex(1) / 2),
      isFalse,
    );
  });

  test('a routed exit, stop and forward merge must all be present', () {
    final approach = restApproach(direct, south, 300)!;
    bool allowed(List<LatLng> path, {bool offline = false}) {
      final via = _route(path, offline: offline);
      return restAccess(direct, approach, south, via, via.offsetAtVertex(3));
    }

    expect(allowed(access), isTrue);
    expect(allowed(access, offline: true), isFalse);
    expect(
      allowed([...access.take(4), _point(200, 30), _point(500), end]),
      isFalse,
    );
    expect(
      allowed([...access.take(4), _point(-220, -65), _point(-500), end]),
      isFalse,
    );
    expect(allowed([...access.take(4), _point(1600, -100), end]), isFalse);
    expect(allowed([start, _point(-1600, -100), ...access.skip(2)]), isFalse);
  });

  test('replanning can change the origin but not the exit or re-entry', () {
    final via = _route(access);
    final checked = RestPass(via, via.offsetAtVertex(3));
    final longer = _route([_point(-2600), ...access]);
    expect(checked.matches(longer, longer.offsetAtVertex(4)), isTrue);
    expect(checked.matches(direct, direct.totalMeters / 2), isFalse);
    final otherExit = _route([...access]..[2] = _point(-220, 30));
    expect(checked.matches(otherExit, otherExit.offsetAtVertex(3)), isFalse);
    final otherEntry = _route([...access]..[4] = _point(220, 30));
    expect(checked.matches(otherEntry, otherEntry.offsetAtVertex(3)), isFalse);
  });

  test('a motorway snap within the POI tolerance is not a rest stop', () {
    final site = _point(0, -35);
    final p = restApproach(direct, site, 300)!;
    expect(restAccess(direct, p, site, direct, p.at), isFalse);
    expect(restAccess(direct, p, site, direct, double.nan), isFalse);
  });
}
