import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/timing_learning.dart';

List<TimingDay> repeat(double error, int days, {bool red = true}) {
  final past = <TimingDay>[];
  for (int d = 0; d < days; d++) {
    final decision = personalTiming(past, red: red);
    past.add((day: d, value: error, trial: decision.trial, cycle: 90));
  }
  return past;
}

void main() {
  test('No unsupported personalised change after only a few visits', () {
    for (final red in [true, false]) {
      final sign = red ? 1 : -1;
      for (var n = 0; n < 8; n++) {
        final rows = repeat(sign * 2.0, n, red: red);
        final candidate = personalTiming(rows, red: red);
        expect(selectTiming(candidate, rows, null), isNull);
        if (n == 1) expect(candidate.trial, isNotNull);
        if (n == 3) {
          expect(candidate.apply, isTrue);
          expect(selectTiming(candidate, rows, 1000 * sign), 875 * sign);
        }
      }
    }
  });
  test('First contradictory personal sample can veto an initial shift', () {
    for (final red in [true, false]) {
      final sign = red ? 1 : -1;
      final rows = repeat(-sign * 4.0, 1, red: red);
      expect(
        selectTiming(personalTiming([], red: red), [], 1000 * sign),
        1000 * sign,
      );
      expect(
        selectTiming(personalTiming(rows, red: red), rows, 1000 * sign),
        isNull,
      );
    }
  });
  test(
    'Never stack corrections, revive unstable timing or accept bad trials',
    () {
      final rows = repeat(4, 8);
      expect(selectTiming(personalTiming(rows, red: true), rows, 3000), 4000);
      final noTests = repeat(4, 8)
          .map<TimingDay>(
            (r) => (day: r.day, value: r.value, trial: -6.0, cycle: r.cycle),
          )
          .toList();
      expect(
        selectTiming(personalTiming(noTests, red: true), noTests, null),
        isNull,
      );
      final mixed = [...repeat(9, 4), ...repeat(-7, 4)];
      expect(
        selectTiming(personalTiming(mixed, red: true), mixed, 1000),
        isNull,
      );
      expect(selectTiming(personalTiming([], red: true), [], 4000), isNull);
    },
  );
}
