import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/branch_estimate.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_coast.dart';

final start = DateTime.utc(2026, 1, 1);
DateTime time(int ms) => start.add(Duration(milliseconds: ms));
const origin = LatLng(53.5, 10);
DriveRoute tunnel({int angle = 0, int other = 45, bool legal = true}) {
  final a = [10.0, 53.5], b = [10.0, 53.5002];
  final c = [
    10 +
        .003 * math.sin(angle * math.pi / 180) / math.cos(origin.latitudeInRad),
    53.5002 + .003 * math.cos(angle * math.pi / 180),
  ];
  return DriveRoute.fromOsrm({
    'code': 'Ok',
    'routes': [
      {
        'geometry': {
          'coordinates': [a, b, c],
        },
        'legs': [
          {
            'steps': [
              {
                'maneuver': {'type': 'depart', 'location': a},
                'geometry': {
                  'coordinates': [a, b],
                },
                'intersections': [
                  {
                    'location': a,
                    'classes': ['tunnel'],
                  },
                ],
              },
              {
                'maneuver': {'type': 'fork', 'location': b},
                'geometry': {
                  'coordinates': [b, c],
                },
                'intersections': [
                  {
                    'location': b,
                    'classes': ['tunnel'],
                    'in': 2,
                    'out': 0,
                    'entry': [true, legal, false],
                    'bearings': [angle, other, 180],
                  },
                ],
              },
            ],
          },
        ],
      },
    ],
  });
}

RouteCoast arm(DriveRoute route) {
  final p = route.progress(origin);
  final area = tunnelApproach(route, p, route.classCrossings)!;
  expect(area.blocked, isFalse);
  expect(area.fork!.at, closeTo(22.24, .1));
  return RouteCoast()..anchor(
    fix: start,
    now: start,
    point: origin,
    heading: 0,
    accuracy: 3,
    speed: 10,
    measuredSpeed: 10,
    progress: p,
    ahead: area.fork,
  );
}

void main() {
  test('OSRM direction, entry permissions and missing data', () {
    final path = tunnel();
    expect(path.forks.single.alternatives, [45]);
    expect(tunnel(legal: false).forks, isEmpty);
    expect(
      readFork({
        'bearings': [0, 45, 180],
        'entry': [true, true, false],
        'in': 2,
        'out': 5,
      }, 0),
      isNull,
    );
    expect(tunnelApproach(path, path.progress(origin), []), isNull);
  });
  test('exact arc for quarter circle, variable speed, stop and covariance', () {
    final p = ArcPrediction(0, 4, 3);
    p.predict(10, 0, 1);
    final initial = p.error;
    expect(p.north, closeTo(10, .00001));
    p.predict(5, 45, 2);
    expect(p.heading, closeTo(90, .00001));
    expect(p.east, closeTo(20 / math.pi, .00001));
    expect(p.north, closeTo(10 + 20 / math.pi, .00001));
    p.predict(0, 0, 1);
    expect(p.east, closeTo(20 / math.pi, .00001));
    expect(p.error, greaterThan(initial));
  });
  test('keep both hypotheses until separated, veto a parallel exit', () {
    for (final angle in [3, 45]) {
      final coast = arm(tunnel(other: angle));
      for (var t = 200; t <= 5800; t += 200) {
        coast.add(time(t), speed: 10, yaw: 0);
        if (t >= 2400 && t <= 3600) expect(coast.read(time(t)), isNull);
      }
      if (angle == 45) {
        final value = coast.read(time(5800))!;
        expect(value.error, greaterThan(3));
        expect(value.point.latitude, closeTo(53.50052, .00002));
      } else {
        expect(coast.read(time(5800)), isNull);
      }
    }
  });
  test('planned right arc needs yaw evidence, never snap to an alternate', () {
    // At 56 m the two 30° trajectories are still within the combined
    // uncertainty margin. A 40° split is separated for multiple samples.
    for (final (angle, right) in [(40, true), (40, false), (30, true)]) {
      final coast = arm(tunnel(angle: angle, other: 0));
      for (var t = 200; t <= 5600; t += 200) {
        coast.add(
          time(t),
          speed: 10,
          yaw: right && t > 1200 && t <= 3200 ? angle / 2 : 0,
        );
      }
      expect(
        coast.read(time(5600))?.heading,
        right && angle == 40 ? closeTo(40, .01) : isNull,
      );
    }
  });
  test('standstill, speed gap and revoked vehicle link disarm until GPS', () {
    for (final mode in [0, 1, 2]) {
      final coast = arm(tunnel());
      for (var t = 200; t <= 5600; t += 200) {
        if (t == 4200 && mode == 2) coast.clear();
        if (mode == 1 && t >= 3600 && t <= 4200) continue;
        coast.add(time(t), speed: mode == 0 && t == 4200 ? 0 : 10, yaw: 0);
      }
      expect(coast.read(time(5600)), isNull);
    }
  });
  test(
    'a displaced first portal fix and duplicate timestamp cannot move the cursor',
    () {
      final portal = PortalGuard()..arm(start);
      bool fix(int ms, double lat, {double quality = 4, double course = 0}) =>
          portal.accept(
            at: time(ms),
            point: LatLng(lat, 10),
            accuracy: quality,
            course: course,
          );
      expect(fix(500, 53.5), isTrue);
      expect(fix(3000, 53.507), isFalse);
      expect(fix(3200, 53.5003), isFalse);
      expect(fix(3200, 53.5003), isFalse);
      expect(fix(3600, 53.50035), isTrue);
      expect(portal.waiting, isFalse);
      portal.arm(time(3600));
      expect(fix(8000, 53.501, quality: 20), isFalse);
      expect(fix(8500, 53.501), isFalse);
      expect(fix(8900, 53.501, course: 175), isFalse);
    },
  );
}
