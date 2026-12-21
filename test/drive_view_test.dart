import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show DistanceHaversine, LatLng;
import 'package:priobike/drive/drive_view.dart';

const _origin = LatLng(53.55, 9.99);
const _distance = DistanceHaversine(roundResult: false);
final _start = DateTime.utc(2026, 12, 21, 12);

LatLng _east(double metres) => _distance.offset(_origin, metres, 90);

void main() {
  late DriveView view;
  setUp(() => view = DriveView());

  DrivePose fix(
    int ms, {
    LatLng point = _origin,
    double? heading,
    double kmh = 36,
    double accuracy = 3,
    List<LatLng>? route,
    double? turnMeters,
  }) => view.update(
    point: point,
    heading: heading,
    kmh: kmh,
    accuracy: accuracy,
    now: _start.add(Duration(milliseconds: ms)),
    remaining: route,
    turnMeters: turnMeters,
  );

  test('begins flat and north-up, preserving the raw point for every fix', () {
    final initial = fix(0);
    expect(initial.oriented, isFalse);
    expect(initial.tilt, 0);
    expect(initial.bearing, 0);
    expect(initial.point, same(_origin));
    final next = _east(2);
    final moving = fix(500, point: next, heading: 360);
    expect(moving.oriented, isTrue);
    expect(moving.tilt, 50);
    expect(moving.bearing, 0);
    expect(moving.point, same(next));
  });

  test(
    'weights recent bearings along the short arc across north both ways',
    () {
      for (final (start, end) in [(359.0, 1.0), (1.0, 359.0)]) {
        view.reset();
        fix(0, heading: start);
        final bearing = fix(500, heading: end).bearing;
        expect(bearing, inExclusiveRange(0, 360));
        expect((bearing - end).abs(), lessThan(1));
        expect(bearing, isNot(end));
        expect((fix(1500, heading: end).bearing - end).abs(), lessThan(.2));
      }
    },
  );

  test('weight depends on elapsed time and repeated redraws add no weight', () {
    fix(0, heading: 0);
    final halfway = fix(500, heading: 90).bearing;
    expect(halfway, inExclusiveRange(45, 90));
    expect(fix(500, heading: 90).bearing, halfway);
    final full = fix(1000, heading: 90).bearing;
    expect(full, inExclusiveRange(halfway, 90));
    view.reset();
    fix(0, heading: 0);
    expect(fix(1000, heading: 90).bearing, closeTo(full, 1e-8));
  });

  test(
    'stopped fixes hold the moving course despite noise and a turn ahead',
    () {
      expect(fix(0, heading: 320, kmh: 0).oriented, isFalse);
      fix(500, heading: 145);
      for (var i = 1; i <= 90; i++) {
        final stopped = fix(
          500 + i * 1000,
          point: _east(i.isOdd ? 4 : 0),
          heading: i.isOdd ? null : 12,
          kmh: i.isOdd ? 0 : 3,
          route: [_origin, _east(50)],
        );
        expect(stopped.bearing, 145);
        expect(stopped.tilt, 50);
      }
      expect(fix(91000, point: _east(2)).bearing, 145);
    },
  );

  test(
    'accumulates movement above both GPS errors without inventing small turns',
    () {
      fix(0, accuracy: 5);
      expect(fix(500, point: _east(4), accuracy: 5).oriented, isFalse);
      expect(fix(1000, point: _east(9), accuracy: 5).oriented, isFalse);
      final east = fix(1500, point: _east(13), accuracy: 5);
      expect(east.bearing, closeTo(90, .01));
      expect(fix(2000, point: _east(11), accuracy: 5).bearing, east.bearing);
    },
  );

  test('movement across the date line is eastward, not a GPS jump', () {
    fix(0, point: const LatLng(0, 179.99995));
    final crossing = fix(1000, point: const LatLng(0, -179.99995));
    expect(crossing.oriented, isTrue);
    expect(crossing.bearing, closeTo(90, .01));
  });

  test(
    'route fallback starts on the road and measured heading takes priority',
    () {
      final start = _east(6);
      final north = _distance.offset(start, 30, 0);
      final route = [start, start, north, _east(250)];
      final fromRoute = fix(0, route: route);
      expect(fromRoute.point, same(_origin));
      expect(fromRoute.oriented, isTrue);
      expect(fromRoute.bearing, closeTo(0, .01));
      view.reset();
      expect(fix(0, route: route, heading: 88).bearing, 88);
      view.reset();
      fix(0);
      final fromMovement = fix(1000, point: _east(9), route: route);
      expect(fromMovement.bearing, closeTo(90, .01));
    },
  );

  test('ignores off-route, degenerate, malformed and stale geometry', () {
    for (final route in <List<LatLng>>[
      [],
      [_origin],
      [_origin, _origin],
      [_origin, _east(1)],
      [_east(30), _east(60)],
      [_origin, const LatLng(100, 0)],
      [const LatLng(double.nan, 10), _origin],
      [_origin, const LatLng(-20, 33)],
    ]) {
      view.reset();
      expect(fix(0, route: route).oriented, isFalse);
    }
    fix(500, heading: 90);
    expect(fix(6500).oriented, isFalse);
  });

  test('bad measurements never manufacture a direction', () {
    for (final heading in [double.nan, double.infinity, -1.0, 360.1]) {
      expect(fix(0, heading: heading).oriented, isFalse);
    }
    for (final invalid in [
      fix(0, heading: 55, accuracy: double.infinity),
      fix(0, heading: 55, accuracy: 0),
      fix(0, heading: 55, accuracy: 45),
      fix(0, heading: 55, kmh: double.nan),
      fix(0, heading: 55, kmh: -1),
      fix(0, heading: 55, point: const LatLng(91, 0)),
      fix(0, heading: 55, point: const LatLng(0, double.nan)),
    ]) {
      expect(invalid.oriented, isFalse);
      expect(invalid.tilt, 0);
      expect(invalid.bearing, 0);
      expect(invalid.zoom.isFinite, isTrue);
    }
  });

  test(
    'a teleport, time break or explicit demo reset removes stale history',
    () {
      fix(0, heading: 180);
      final jump = fix(500, point: _east(400));
      expect(jump.oriented, isFalse);
      expect(fix(1000, point: _east(400), heading: 70).bearing, 70);
      expect(fix(1500, heading: 270).bearing, 270);
      expect(fix(11000, heading: 10).bearing, 10);
      expect(fix(10000, heading: 200).bearing, 200);
      view.reset();
      expect(fix(10500, kmh: 0).oriented, isFalse);
      expect(fix(11000, heading: 104.28).bearing, closeTo(104.28, 1e-8));
    },
  );

  test(
    'speed widens the view and a nearby turn gently brings the road closer',
    () {
      double zoom(double speed, {double? turn, bool routed = true}) => fix(
        0,
        kmh: speed,
        heading: 90,
        turnMeters: turn,
        route: routed ? [_origin, _east(50)] : null,
      ).zoom;
      expect(zoom(0), greaterThan(zoom(30)));
      expect(zoom(30), greaterThan(zoom(60)));
      expect(zoom(60), greaterThan(zoom(100)));
      expect(zoom(180), greaterThanOrEqualTo(16));
      expect(zoom(0, turn: 1), lessThanOrEqualTo(18));
      expect(zoom(50, turn: 30), greaterThan(zoom(50, turn: 120)));
      expect(zoom(50, turn: 120), greaterThan(zoom(50, turn: 300)));
      expect(zoom(50, turn: 25, routed: false), zoom(50));
      for (final invalid in [-1.0, double.nan, double.infinity]) {
        expect(zoom(50, turn: invalid), zoom(50));
      }
    },
  );
}
