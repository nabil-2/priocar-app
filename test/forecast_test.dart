import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/phone_estimate.dart';
import 'package:priobike/drive/signals.dart';

final _now = DateTime.utc(2026, 12, 22, 6);
DateTime _t(int s) => _now.add(Duration(seconds: s));

// A complete cycle has green, amber, red, red-amber. Times are seconds.
History _cycles(
  List<int> greens, {
  List<int>? waits,
  int? finalGreen,
  int age = 0,
}) {
  final history = <SignalEvent>[];
  int start = -age;
  if (finalGreen != null) {
    history.add(SignalEvent(_t(start), Phase.red));
    start -= 3;
    history.add(SignalEvent(_t(start), Phase.amber));
    start -= finalGreen;
  }
  history.add(SignalEvent(_t(start), Phase.green));
  for (int i = greens.length - 1; i >= 0; i--) {
    history.add(SignalEvent(_t(start - 1), Phase.prepare));
    start -= waits?[i] ?? 37;
    history.add(SignalEvent(_t(start), Phase.red));
    start -= 3;
    history.add(SignalEvent(_t(start), Phase.amber));
    start -= greens[i];
    history.add(SignalEvent(_t(start), Phase.green));
  }
  return History(history.reversed.toList(), _now);
}

PhoneEstimate _phone(
  History? h, {
  double meters = 70,
  double kmh = 30,
  int cap = 30,
  bool fresh = true,
}) => estimateForPhone(
  history: h,
  now: _now,
  meters: meters,
  accuracy: 3,
  kmh: kmh,
  cap: cap,
  freshFix: fresh,
  unavailable: 'Daten zu alt',
  band: h
      ?.estimate(_now)
      ?.band(_now, meters: meters, accuracy: 6, kmh: kmh, cap: cap),
);

void main() {
  test('the phone rounds the opening of a green window up, its end down', () {
    final events = _cycles([30, 30, 30], finalGreen: 30, age: 20).events;
    events[4] = SignalEvent(
      events[4].when.add(const Duration(milliseconds: 600)),
      Phase.green,
    );
    final phone = _phone(History(events, _now), meters: 180);
    expect(phone.uncertain, isFalse);
    expect(phone.detail, contains('22–40 s'));
  });

  test('no timing is recovered for missing or transitioning signals', () {
    final h = _cycles([30, 30, 30, 30], age: 30);
    expect(recoveredTiming(History([], _now)), isNull);
    expect(
      recoveredTiming(
        History([...h.events, SignalEvent(_now, Phase.amber)], _now),
      ),
      isNull,
    );
  });

  test('a repeated A-B plan uses the matching half, not the majority', () {
    final h = _cycles([24, 26, 24, 26, 24], age: 5);
    expect(forecast(h, _now)?.transition, _t(21));
  });

  test('recognizes two matching observations on a different plan', () {
    final h = _cycles([45, 45, 45, 25, 25], age: 5);
    expect(forecast(h, _now)?.transition, _t(20));
  });

  test(
    'uses the cycle offset when the red waits vary but the period does not',
    () {
      final h = _cycles(
        [20, 30, 25, 22],
        waits: [37, 27, 32, 35],
        finalGreen: 32,
        age: 5,
      );
      expect(forecast(h, _now)?.transition, _t(20));
    },
  );

  test(
    'a common green interval is useful even if the timer is unpredictable',
    () {
      final h = _cycles([38, 70, 100, 47, 85], age: 5);
      final f = forecast(h, _now)!;
      expect(f.transition, isNull);
      expect(f.window?.end, _t(28));
      expect(_phone(h).uncertain, isTrue);
      expect(_phone(h).detail, contains('schwanken'));
    },
  );

  test('dark interval prevents joining old and new cycles', () {
    final events = _cycles([30, 30, 30, 30]).events;
    final h = History([
      ...events.take(events.length - 2),
      SignalEvent(_t(-1), Phase.dark),
      events.last,
    ], _now);
    expect(forecast(h, _now), isNull);
    expect(_phone(h).referenceText, '30 km/h');
  });

  test('if green is closing, use an average for the next cycle', () {
    final h = _cycles([30, 30, 30, 30], age: 26);
    final phone = _phone(h);
    expect(phone.nextCycle, isTrue);
    expect(phone.detail, contains('Nächstes Grün'));
    expect(phone.detail, contains('inkl. Halt'));
    expect(phone.uncertain, isTrue);
    final v = phone.kmh!.low;
    expect(64 * 3.6 / v, greaterThan(44));
    expect(76 * 3.6 / v, lessThan(74));
  });

  test('rounding to whole km/h can miss a short phase at the next cycle', () {
    final h = _cycles([12, 12, 12], waits: [70, 70, 70], age: 5);
    final phone = _phone(h);
    expect(phone.kmh?.label, '2,9');
    expect(phone.distanceSensitive, isTrue);
    expect(phone.detail, contains('Nur bei 70 m'));
    expect(70 * 3.6 / phone.kmh!.low, inExclusiveRange(80, 92));
    expect(phone.nextCycle, isTrue);
  });

  test('an expired or impossible interval gives a reference only', () {
    expect(_phone(_cycles([30, 30, 30], age: 31)).referenceText, '30 km/h');
    expect(_phone(_cycles([30, 30, 30]), kmh: 50).referenceText, '30 km/h');
    expect(_phone(_cycles([30, 30, 30]), kmh: 0).referenceText, '0 km/h');
    expect(_phone(_cycles([30, 30, 30]), meters: 4).referenceText, '30 km/h');
  });

  test('GPS age, invalid inputs, amber and stale signals clear forecasts', () {
    final h = _cycles([30, 30, 30]);
    expect(_phone(h, fresh: false).detail, contains('GPS'));
    expect(_phone(h, fresh: false).speedText, isNull);
    expect(_phone(h, meters: double.nan).speedText, isNull);
    expect(_phone(h, kmh: double.infinity).speedText, isNull);
    expect(_phone(History(h.events, _t(-10))).referenceText, '30 km/h');
    expect(
      _phone(History([SignalEvent(_now, Phase.amber)], _now)).referenceText,
      '30 km/h',
    );
  });

  test(
    'at every approach speed estimates stay within the cap and current pace',
    () {
      for (final h in [
        _cycles([30, 30, 30]),
        _cycles([22, 32, 28], finalGreen: 25),
        _cycles([25, 25, 25], age: 23),
        null,
      ]) {
        for (int v = 0; v <= 50; v += 5) {
          for (int m = 1; m <= 250; m += 7) {
            final p = _phone(h, meters: m.toDouble(), kmh: v.toDouble());
            expect(p.speedText ?? p.referenceText, isNotNull);
            final band = p.kmh;
            if (band == null) continue;
            expect(band.low, greaterThan(0));
            expect(band.high, lessThanOrEqualTo(v));
            expect(band.high, lessThanOrEqualTo(30));
            expect(band.high, greaterThanOrEqualTo(band.low));
          }
        }
      }
    },
  );
}
