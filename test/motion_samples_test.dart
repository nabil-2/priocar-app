import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/reports_page.dart';
import 'package:priobike/drive/motion_samples.dart';

const x = Axis3(1, 0, 0), y = Axis3(0, 1, 0), z = Axis3(0, 0, 1);
Movement sample(
  double time,
  Axis3 a, {
  Axis3 up = z,
  Axis3 rotation = Axis3.zero,
}) => (time: time, acceleration: a, up: up, rotation: rotation);
void calibrate(
  MotionProcessor p,
  ComfortTotals c, {
  Axis3 forward = x,
  Axis3 up = z,
}) {
  for (var i = 0; i <= 100; i++) {
    final t = i * .04;
    p.add(sample(t, forward * 1.2, up: up), 5 + 1.2 * t, c);
  }
  expect(p.calibrated, isTrue);
}

void main() {
  testWidgets('opt-in is session-only and reports contain summaries', (
    tester,
  ) async {
    final r = TripReports.memory();
    addTearDown(r.dispose);
    await tester.pumpWidget(MaterialApp(home: ReportsPage(r)));
    await tester.pumpAndSettle();
    expect(r.motionEnabled, isFalse);
    await tester.tap(find.text('Speicherung & Löschen'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Fahrkomfort messen'));
    await tester.tap(find.text('Fahrkomfort messen'));
    await tester.pumpAndSettle();
    expect(r.motionEnabled, isTrue);
    final now = DateTime.now().toUtc();
    r.start(now, free: true);
    for (var i = 0; i <= 20; i++) {
      r.observe(now.add(Duration(seconds: i)), kmh: 20, accuracy: 4);
    }
    r.current!.motion.comfort
      ..attempted = true
      ..seconds = 15
      ..jerkIntegral = 60
      ..brakes = 1;
    r.finish(now.add(const Duration(seconds: 20)));
    await tester.pumpAndSettle();
    final trip = (await r.history()).single;
    expect(trip.motion.comfort.rms(20000), 2);
    await tester.pumpWidget(MaterialApp(home: TripDetails(r, trip)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Ruck · Effektivwert'), 150);
    expect(find.text('2,0 m/s³'), findsOneWidget);
    expect(find.text('75 % der Fahrzeit'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test(
    'raw acceleration subtracts gravity once, no inference on corrupt samples',
    () {
      Float64List frame(double mode, double g) =>
          Float64List.fromList([1, mode, 1, 0, g, 0, 0, 1, 0, 0, .1]);
      final a = readMovement(frame(1, 9.80665))!,
          b = readMovement(frame(0, 0))!;
      expect((a.acceleration - b.acceleration).norm, 0);
      expect(readMovement(frame(0, double.nan)), isNull);
      expect(readMovement(frame(0, 99)), isNull);
      expect(readMovement(frame(1, 9.8)..[7] = 0), isNull);
      expect(readMovement(<double>[]), isNull);
    },
  );
  test('quadratic derivative at actual centre, irregular clock and gap', () {
    final points = [
      for (final t in [0.0, .04, .11, .14, .19, .26, .29, .32, .36])
        (at: t, a: Axis3(1 + 2 * t + 3 * t * t, -t, 5)),
    ];
    final j = localJerk(points)!;
    expect(j.x, closeTo(2 + 6 * .19, 1e-8));
    expect(j.y, closeTo(-1, 1e-8));
    expect(j.z, closeTo(0, 1e-8));
    expect(localJerk([...points, points.last]), isNull);
    expect(localJerk([...points, (at: 1.0, a: y)]), isNull);
  });
  for (final (forward, up) in [(x, z), (y, x)]) {
    test('braking, bumps, curve, coverage, persistence with up ${up.z}', () {
      final p = MotionProcessor(), c = ComfortTotals();
      calibrate(p, c, forward: forward, up: up);
      for (var i = 101; i < 501; i++) {
        final t = i * .04;
        final accel = t >= 8 && t < 8.6 ? -3.0 : 0.0;
        final speed = 9.8 - 3 * (t - 8).clamp(0, .6);
        final rate = t >= 12 && t < 15 ? 0.2 : 0.0;
        final a =
            forward * accel +
            up.cross(forward) * (rate * speed) +
            up * (i == 251 || i == 252 ? 3.2 : 0);
        p.add(
          sample(t, a, up: up, rotation: up * rate),
          speed,
          c,
          elapsed: t + 12,
        );
        if (i == 320) expect(p.yawRate, closeTo(-.2, .001));
      }
      expect(c.loose, isFalse);
      expect(c.brakes, 1);
      expect(c.braking, closeTo(.6, .05));
      expect(c.peakBrake, 3);
      expect(c.peakAt, 20);
      expect(c.bumps, 1);
      expect(c.peakLateral, closeTo(1.6, .01));
      expect(c.coverage(20000), inInclusiveRange(.8, .85));
      expect(c.rms(20000), greaterThan(0));
      expect(c.rms(30000), isNull);
      expect(c.rms(10000), isNull);
      final copy = ComfortTotals()..restore(c.encode());
      expect(copy.encode(), c.encode());
      expect((ComfortTotals()..restore([-1])).seconds, 0);
    });
  }
  test(
    'speed loss, clock gap, rotating cradle and inconsistent turns fail closed',
    () {
      final p = MotionProcessor(), c = ComfortTotals();
      calibrate(p, c);
      p.add(sample(5, x), 10, c);
      expect(c.gaps, 1);
      expect(p.calibrated, isFalse);
      expect(p.yawRate, isNull);
      p.add(sample(5.04, x), null, c);
      calibrate(p, c);
      p.add(sample(4.04, x, up: x), 10, c);
      expect(c.loose, isTrue);
      expect(c.rms(1000), isNull);
      final turn = ComfortTotals();
      calibrate(p, turn);
      for (var i = 101; i < 115; i++) {
        p.add(sample(i * .04, x, rotation: z * .8), 10, turn);
      }
      expect(turn.loose, isTrue);
      expect(p.calibrated, isFalse);
    },
  );
  test('constant speed is insufficient for forward calibration', () {
    final p = MotionProcessor(), c = ComfortTotals();
    for (var i = 0; i < 500; i++) {
      p.add(sample(i * .04, x), 10, c);
    }
    expect(c.seconds, 0);
    expect(p.calibrated, isFalse);
  });
}
