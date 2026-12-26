import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/charge_plan.dart';

ChargeResult estimate({
  double car = 100,
  double port = 100,
  double shared = 100,
  double target = 70,
  int pause = 30,
  int? price = 45,
  int? after = 20,
  int? block = 10,
  int walk = 200,
}) => ChargePlan(
  capacity: 60,
  initialPercent: 20,
  targetPercent: target,
  vehicleKw: car,
  portKw: port,
  sharedKw: shared,
  pause: pause,
  wait: 4,
  setup: 2,
  priceCents: price,
  blockAfter: after,
  blockCents: block,
).estimate(detourSeconds: 100, walkSeconds: walk);

void main() {
  test('includes losses, waiting, setup, both walks and overstay', () {
    final r = estimate();
    expect(r.gridKwh, closeTo(33.333, .001));
    expect(r.energyCents, 1500);
    expect(r.minutes, closeTo(20, .001));
    expect(r.afterPause, 70);
    expect(r.extraSeconds, 300);
    expect(r.visitSeconds, 2000);
    expect(r.pluggedMinutes, closeTo(24 + 200 / 60, .00001));
    expect(r.blockCents, 80);
    expect(estimate(walk: 0).blockCents, 40);
    expect(estimate(walk: 0).visitSeconds, 1800);
    expect(estimate(walk: 1).blockCents, 50);
    expect(estimate(price: null, after: null, block: null).energyCents, isNull);
  });
  test('limited port, power sharing and cold battery each cap charging', () {
    for (final result in [
      estimate(port: 20),
      estimate(shared: 20),
      estimate(car: 20),
    ]) {
      expect(result.peakKw, 20);
      expect(result.minutes, closeTo(100, .01));
      expect(result.afterPause, closeTo(32, .01));
      // The 200 second walk takes place while the car is charging.
      expect(result.extraSeconds, 100 + 76 * 60);
      expect(result.visitSeconds, 106 * 60);
      expect(result.blockCents, 800);
    }
    expect(estimate(pause: 4).afterPause, 20);
    expect(estimate(target: 100).minutes, greaterThan(32));
    expect(estimate(target: 100, pause: 140).afterPause, 100);
  });
  test('no invented power or target', () {
    for (final value in [0.0, double.nan, -1.0, double.infinity, 1e-300]) {
      expect(() => estimate(port: value), throwsFormatException);
    }
    expect(() => estimate(target: 10), throwsFormatException);
    expect(() => estimate(block: null), throwsFormatException);
  });
}
