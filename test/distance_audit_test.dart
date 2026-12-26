import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/distance_audit.dart';

void main() {
  final start = DateTime.utc(2026, 1, 1);
  DateTime time(int s) => start.add(Duration(seconds: s));
  test(
    'time-aligns delayed odometers to integrated speed and map distance',
    () {
      final audit = DistanceAudit();
      audit.fix(time(0), 0, remaining: 1000);
      audit.reading(time(2), 5000, stepMeters: 1);
      audit.fix(time(10), 72, remaining: 900);
      audit.reading(time(8), 5000.06, stepMeters: 1);
      expect(audit.span, 6000);
      expect(audit.integrated, closeTo(60, .01));
      expect(audit.odometer, closeTo(60, .01));
      expect(audit.mapMeters, closeTo(60, .01));
      expect(audit.deviates, isFalse);
      expect(audit.encoded, isNot(contains(5000)));
      expect(DistanceAudit.read(audit.encoded).span, 6000);
    },
  );
  test(
    'never bridges a gap, reverse segment or reset, coarse values stay uncertain',
    () {
      final audit = DistanceAudit();
      audit.fix(time(0), 36);
      audit.reading(time(0), 500);
      audit.fix(time(2), 36);
      audit.reading(time(2), 500);
      expect(audit.resolved, isFalse);
      audit.fix(time(3), 36, reversing: true);
      audit.reading(time(4), 501);
      audit.fix(time(20), 36);
      audit.fix(time(22), 36);
      audit.reading(time(22), 502);
      audit.fix(time(50), 36);
      audit.reading(time(50), 502);
      audit.fix(time(51), 36);
      audit.reading(time(51), 2);
      expect(audit.gaps, 1);
      expect(audit.resets, 1);
      expect(audit.reverse, 1);
      expect(audit.span, 2000);
      expect(audit.integrated, 20);
      expect(DistanceAudit.read(['bad']).available, isFalse);
    },
  );
  test('quantization and material deviations are separate', () {
    final audit = DistanceAudit();
    for (int s = 0; s <= 120; s += 10) {
      audit.fix(time(s), 36);
      audit.reading(time(s), 80000 + s * .015, stepMeters: 10);
    }
    expect(audit.deviates, isTrue);
    expect(audit.residual, closeTo(600, .01));
  });
}
