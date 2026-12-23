import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/approach_motion.dart';
import 'package:priobike/drive/phone_estimate.dart';
import 'package:priobike/drive/signals.dart';

final _now = DateTime.utc(2026, 12, 22, 7);

// The current phase starts 400 ms later than an integral second. This
// distinguishes rounding the time to green up from rounding its end down.
History _signal({
  bool red = false,
  int age = 5,
  List<int> greens = const [30, 30, 30],
}) {
  final events = <SignalEvent>[];
  var t = _now
      .subtract(Duration(seconds: age))
      .add(const Duration(milliseconds: 400));
  void prior(int seconds, Phase phase) {
    t = t.subtract(Duration(seconds: seconds));
    events.add(SignalEvent(t, phase));
  }

  if (red) {
    prior(0, Phase.red);
    prior(3, Phase.amber);
    prior(30, Phase.green);
  } else {
    prior(0, Phase.green);
  }
  for (final green in greens.reversed) {
    prior(1, Phase.prepare);
    prior(36, Phase.red);
    prior(3, Phase.amber);
    prior(green, Phase.green);
  }
  return History(events.reversed.toList(), _now);
}

PhoneEstimate _estimate(
  History? history, {
  double meters = 70,
  double kmh = 30,
  int cap = 30,
  bool fresh = true,
  bool queued = false,
  int lights = 1,
  bool strict = false,
  Duration? correction,
}) => estimateForPhone(
  now: _now,
  history: history,
  meters: meters,
  accuracy: 3,
  kmh: kmh,
  cap: cap,
  freshFix: fresh,
  band: strict
      ? history
            ?.estimate(_now)
            ?.band(_now, meters: meters, accuracy: 6, kmh: kmh, cap: cap)
      : null,
  motion: ApproachState(queued: queued),
  lightCount: lights,
  unavailable: 'Daten zu alt',
  correction: correction,
);

void main() {
  test('high caps work in 1 km/h steps without raising the current pace', () {
    final green = _signal();
    for (var cap = 71; cap <= 100; cap++) {
      final atCap = _estimate(
        green,
        kmh: cap.toDouble(),
        cap: cap,
        strict: true,
      );
      expect(atCap.kmh?.high, cap);
      final slower = _estimate(green, kmh: 47.8, cap: cap, strict: true);
      expect(slower.kmh?.high, 47);
    }
    expect(_estimate(green, kmh: 86, cap: 101, strict: true).kmh, isNull);
  });

  test(
    'strict window counts to opening on red and closing on green, including a green wave',
    () {
      for (final count in [1, 3]) {
        final red = _estimate(
          _signal(red: true, age: 20),
          meters: 180,
          strict: true,
          lights: count,
        );
        final green = _estimate(_signal(), strict: true, lights: count);
        expect(red.countdownSeconds, 22);
        expect(green.countdownSeconds, 20);
        for (final estimate in [red, green]) {
          expect(estimate.uncertain, isFalse);
          expect(estimate.transition, isNull);
          expect(estimate.referenceKmh, isNull);
        }
        if (count == 1) {
          expect(red.detail, 'Grün geschätzt in 22–42 s');
          expect(green.detail, 'Geschätztes Grünfenster noch 20 s');
        } else {
          expect(red.detail, 'Grüne Welle · 3 Ampeln');
          expect(green.detail, red.detail);
        }
      }
    },
  );

  test('ordinary estimates use the same transition as the phone text', () {
    final red = _estimate(_signal(red: true, age: 20), meters: 180);
    final green = _estimate(_signal());
    expect(red.countdownSeconds, 18);
    expect(red.detail, 'Grün in ca. 18 s');
    expect(green.countdownSeconds, 25);
    expect(green.detail, 'Noch ca. 25 s Grün');
    final samePace = _estimate(_signal(), meters: 30);
    expect(samePace.countdownSeconds, 25);
    expect(samePace.detail, 'Noch ca. 25 s Grün · bei gleichem Tempo');
    final corrected = _estimate(
      _signal(),
      correction: const Duration(milliseconds: -500),
    );
    expect(corrected.countdownSeconds, 24);
    expect(corrected.detail, 'Noch ca. 24 s Grün');
  });

  test('average counts to the next green and never to the closing green', () {
    final closing = _estimate(_signal(age: 26));
    expect(closing.nextCycle, isTrue);
    expect(closing.transition, isNull);
    expect(closing.average, isTrue);
    expect(closing.countdownSeconds, 45);
    expect(closing.detail, 'Nächstes Grün in ca. 45 s · Ø inkl. Halt');
    final red = _estimate(_signal(red: true, age: 20));
    expect(red.average, isTrue);
    expect(red.nextCycle, isFalse);
    expect(red.countdownSeconds, 18);
    expect(red.detail, 'Grün in ca. 18 s · Ø inkl. Halt');
  });

  test('a speed band without a reliable change time never invents a timer', () {
    final variable = _estimate(_signal(greens: [38, 70, 100, 47, 85]));
    expect(variable.detail, 'Schaltzeiten schwanken');
    expect(variable.kmh, isNotNull);
    expect(variable.countdownSeconds, isNull);
    expect(variable.referenceKmh, isNull);
  });

  test(
    'references match displayed speed, never travel seconds or phase timings',
    () {
      final history = _signal();
      for (final (estimate, speed) in [
        (_estimate(null, kmh: 22.9), 22),
        (_estimate(null, kmh: 41.6), 30),
        (_estimate(history, kmh: 0), 0),
        (_estimate(history, kmh: 22.9, fresh: false), 23),
        (_estimate(history, kmh: 22.9, queued: true), 23),
        (
          _estimate(
            History(history.events, _now.subtract(const Duration(seconds: 10))),
          ),
          30,
        ),
        (_estimate(History([SignalEvent(_now, Phase.amber)], _now)), 30),
      ]) {
        expect(estimate.referenceKmh, speed);
        expect(estimate.referenceText, '$speed km/h');
        expect(estimate.countdownSeconds, isNull);
        expect(estimate.kmh, isNull);
      }
      final invalid = _estimate(history, meters: double.nan);
      expect(invalid.countdownSeconds, isNull);
      expect(invalid.referenceKmh, isNull);
    },
  );
}
