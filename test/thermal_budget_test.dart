import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/thermal_budget.dart';

void main() {
  testWidgets(
    'a detached surface can dispose before the first platform reply',
    (tester) async {
      final budget = ThermalBudget();
      budget.activate(true);
      budget.dispose();
      await tester.pump(const Duration(seconds: 15));
      expect(tester.takeException(), isNull);
    },
  );
  Duration t(int seconds) => Duration(seconds: seconds);
  const fast = SurfaceLoad(p95: 14), slow = SurfaceLoad(p95: 52);
  const cool = HeatReading(phone: fast, status: 0, used: .5, low: false);
  test(
    'frame measurements are independent, finite and robust against a single spike',
    () {
      final sample = HeatReading.read({
        'phone': {
          'times': Float64List.fromList([...List.filled(19, 12.0), 300.0]),
        },
        'car': {
          'times': Float64List.fromList([100, double.nan]),
        },
        'used': double.nan,
        'status': -1,
      });
      expect(sample.phone.p95, 12);
      expect(sample.phone.peak, 300);
      expect(sample.car.p95, isNull);
      expect(sample.used, isNull);
      expect(sample.status, isNull);
      final budget = DisplayBudget();
      for (var i = 0; i < 8; i++) {
        budget.observe(sample, t(i * 12));
      }
      expect(budget.level, 0);
    },
  );
  test(
    'one warm sample is insufficient, sustained projection pressure counts',
    () {
      final budget = DisplayBudget();
      for (var i = 0; i < 4; i++) {
        budget.observe(const HeatReading(phone: fast, car: slow), t(i * 12));
        expect(budget.level, [0, 1, 1, 2][i]);
      }
    },
  );
  test(
    'hardware or RAM pressure acts immediately, recovery takes a minute per stage',
    () {
      for (final critical in [
        const HeatReading(status: 3),
        const HeatReading(used: 1.04),
        const HeatReading(low: true),
      ]) {
        final budget = DisplayBudget()..observe(critical, t(0));
        expect(budget.level, 2);
        for (var i = 1; i <= 5; i++) {
          budget.observe(cool, t(i * 12));
        }
        expect(budget.level, 2);
        budget.observe(cool, t(72));
        expect(budget.level, 1);
        budget.pause();
        budget.observe(cool, t(600));
        expect(budget.level, 1);
        for (var i = 1; i <= 6; i++) {
          budget.observe(cool, t(600 + i * 12));
        }
        expect(budget.level, 0);
      }
    },
  );
  test('missing sensors or idle frames do not establish thermal recovery', () {
    final budget = DisplayBudget()..observe(const HeatReading(used: .99), t(0));
    for (var i = 1; i <= 8; i++) {
      budget.observe(const HeatReading(low: false, phone: fast), t(i * 12));
    }
    expect(budget.level, 2);
  });
  test(
    'render-only devices recover on sustained fast frames and stable memory',
    () {
      final budget = DisplayBudget();
      for (var i = 0; i < 2; i++) {
        budget.observe(const HeatReading(phone: slow, low: false), t(12 * i));
      }
      expect(budget.level, 1);
      for (var i = 2; i <= 7; i++) {
        budget.observe(const HeatReading(phone: fast, low: false), t(12 * i));
      }
      expect(budget.level, 0);
    },
  );
  test('visual upgrades respect both budgets and camera position', () {
    const scene = SurfaceLoad(zoom: 17, night: true, satellite: true);
    expect(decorationMask(scene, 0), 7);
    expect(decorationMask(scene, 1), 5);
    expect(decorationMask(scene, 2), 1);
    expect(decorationMask(const SurfaceLoad(zoom: 18, satellite: true), 1), 6);
    expect(decorationMask(const SurfaceLoad(zoom: 7), 2), 0);
  });
}
