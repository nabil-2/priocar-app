import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_eta.dart';

DriveRoute _route({bool missing = false}) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'routes': [
    {
      'distance': 2200,
      'duration': 240,
      'geometry': {
        'coordinates': [
          [10, 53],
          [10, 53.01],
          [10, 53.02],
        ],
      },
      'legs': [
        {
          'steps': [
            {
              'name': 'A',
              'duration': 180,
              'maneuver': {
                'type': 'depart',
                'location': [10, 53],
              },
            },
            {
              'name': 'B',
              if (!missing) 'duration': 60,
              'maneuver': {
                'type': 'turn',
                'modifier': 'right',
                'location': [10, 53.01],
              },
            },
            {
              'duration': 0,
              'maneuver': {
                'type': 'arrive',
                'location': [10, 53.02],
              },
            },
          ],
        },
      ],
    },
  ],
});

void main() {
  test(
    'cold red stop credits the exact approach profile and only adds excess',
    () {
      final route = _route();
      final path = route.progress(const LatLng(53.005, 10));
      RouteEta eta(double seconds, {double line = 35}) => RouteEta.estimate(
        path,
        lineMeters: line,
        stopped: (route: route, seconds: seconds),
      )!;
      // The local step has 180 s / 1100 m. The existing budget for the 35 m
      // approach and 20 m crossing is 9 s. The rest of the route stays intact.
      expect(eta(30).remaining, closeTo(171, .01));
      expect(eta(30).turn, closeTo(111, .01));
      expect(eta(30).low, isNull);
      expect(eta(30).high, isNull);
      expect(eta(4).remaining, closeTo(150, .01));
      expect(eta(130).remaining, closeTo(210, .01));
      expect(eta(double.nan).remaining, closeTo(150, .01));
      expect(eta(30, line: 81).remaining, closeTo(150, .01));
      expect(eta(30).remaining, closeTo(171, .01));
      expect(path.remainingSeconds, closeTo(150, .01));
      // A personal baseline and a cold estimate are never stacked.
      final personal = RouteEta.estimate(
        path,
        factors: (low: 1, high: 1),
        lineMeters: 35,
        normalWait: 15,
        expectedWait: 20,
        stopped: (route: route, seconds: 30),
      );
      expect(personal!.remaining, closeTo(155, .01));
    },
  );

  test(
    'two equal distances with different road speeds do not split the time in half',
    () {
      final route = _route();
      expect(route.seconds, 240);
      expect(route.secondsAt(550), closeTo(90, 1e-5));
      final p = route.progress(const LatLng(53.005, 10));
      expect(p.turnSeconds, closeTo(90, 1e-5));
      expect(p.remainingSeconds, closeTo(150, 1e-5));
      expect(route.secondsAt(2200), 240);
      expect(route.secondsAt(double.nan), isNull);
      expect(route.progress(const LatLng(53.02, 10)).remainingSeconds, 0);
      expect(_route(missing: true).secondsAt(550), closeTo(60, .01));
    },
  );

  test(
    'personal range, no delay double counting, and turn before the light',
    () {
      final route = _route();
      final p = route.progress(route.points.first);
      RouteEta eta(double wait, {double line = 1300, bool known = true}) =>
          RouteEta.estimate(
            p,
            normalWait: 20,
            expectedWait: wait,
            factors: known ? (low: .875, high: 1.125) : null,
            lineMeters: line,
          )!;
      final at = DateTime(2026, 1, 1, 23, 56);
      expect(eta(35).remaining, 255);
      expect(eta(35).turn, closeTo(180, 1e-5));
      expect(eta(35, line: 700).turn, closeTo(195, 1e-5));
      expect(eta(35).label(at), '23:59–00:00');
      expect(eta(25).remaining, 245);
      expect(eta(0).remaining, 220);
      expect(eta(35, known: false).remaining, 240);
      expect(eta(35, line: -4).remaining, 240);
      expect(eta(double.nan).remaining, 240);
      expect(RouteEta.estimate(route.progress(const LatLng(54, 10))), isNull);
    },
  );
}
