import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/auto_panel.dart';
import 'package:priobike/drive/signals.dart';

final _now = DateTime.utc(2026, 12, 21, 12);
DateTime _at(num seconds) => _now.add(
  Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round()),
);

// Chronological controller events with three complete cycles. The latest
// cycle starts [elapsed] seconds ago and ends in the measured phase.
History _history({
  bool red = false,
  num? elapsed,
  List<num> periods = const [90, 90, 90],
  List<num> greens = const [40, 40, 40, 40],
  List<num> amber = const [3, 3, 3, 3],
}) {
  final events = <SignalEvent>[];
  num start = -(elapsed ?? (red ? 63 : 20)) - periods.reduce((a, b) => a + b);
  for (int i = 0; i <= periods.length; i++) {
    events.add(SignalEvent(_at(start), Phase.green));
    if (i == periods.length && !red) break;
    events.add(SignalEvent(_at(start + greens[i]), Phase.amber));
    events.add(SignalEvent(_at(start + greens[i] + amber[i]), Phase.red));
    if (i == periods.length) break;
    start += periods[i];
    events.add(SignalEvent(_at(start - 1), Phase.prepare));
  }
  return History(events, _now);
}

Map<String, Object> _panel(
  History? history, {
  DateTime? now,
  double? meters = 190,
  double accuracy = 5,
  double kmh = 45,
  int cap = 50,
  bool freshFix = true,
}) => autoPanel(
  history,
  now ?? _now,
  meters: meters,
  accuracy: accuracy,
  kmh: kmh,
  cap: cap,
  freshFix: freshFix,
);

void main() {
  test(
    '100 km/h limits preserve timing, ceiling and no acceleration on green',
    () {
      final green = _history(elapsed: 32);
      final red = _history(red: true, elapsed: 82);
      // At 213 m the far edge is 221 m away with eight seconds to amber.
      // At 231 m the near edge is 223 m away with eight seconds to green.
      expect(_panel(green, meters: 213, kmh: 100, cap: 100)['kmh'], 100);
      expect(_panel(green, meters: 213, kmh: 99.9, cap: 100)['kmh'], isNull);
      expect(_panel(green, meters: 213, kmh: 100, cap: 99)['kmh'], isNull);
      expect(_panel(red, meters: 231, kmh: 100, cap: 100)['kmh'], 100);
      expect(_panel(red, meters: 231, kmh: 95, cap: 99)['kmh'], isNull);
      expect(_panel(red, meters: 231, kmh: 100, cap: 101)['kmh'], isNull);
    },
  );

  test('countdowns outside the native panel range carry no speed', () {
    final h = _history(
      greens: [200, 200, 200, 200],
      periods: [212, 212, 212, 212],
    );
    expect(_panel(h), {'signal': 'green'});
    expect(
      _panel(
        _history(
          greens: [200, 200, 200, 200],
          periods: [212, 212, 212, 212],
          elapsed: 43,
        ),
      )['seconds'],
      160,
    );
  });

  test('green countdown includes amber but the minimum must beat amber', () {
    final history = _history();
    final panel = _panel(history);
    // 20 seconds to amber, 23 to red. The latest possible line is 198 m away.
    expect(panel, {
      'signal': 'green',
      'seconds': 23,
      'bound': 'min',
      'kmh': 36,
    });
    expect(_panel(_history(amber: [5, 5, 5, 5])), {...panel, 'seconds': 25});
    // Exactly 36 km/h for 200 m in 20 s would reach the line on amber.
    expect(_panel(history, meters: 192)['kmh'], 37);
    // The existing phone estimate deliberately ends five seconds earlier.
    expect(history.estimate(_now)?.end, _at(15));
  });

  test(
    'red uses green onset directly and permits a stopped car on a matched lane',
    () {
      final history = _history(red: true);
      // The nearest line is 182 m away. At 25 km/h it could be reached on red.
      expect(_panel(history, kmh: 0), {
        'signal': 'red',
        'seconds': 27,
        'bound': 'max',
        'kmh': 24,
      });
      expect(_panel(history, kmh: 45), _panel(history, kmh: 0));
      expect(_panel(history, meters: 100, kmh: 0)['kmh'], 12);
      expect(history.estimate(_now)?.begin, _at(31));
    },
  );

  test('bounds preserve real timing instead of clipping to cruising speed', () {
    expect(_panel(_history(), meters: 90, kmh: 50)['kmh'], 18);
    expect(_panel(_history(red: true), kmh: 15)['kmh'], 24);
    expect(_panel(_history(red: true), kmh: 50)['kmh'], 24);
  });

  test(
    'rounds countdown conservatively without rounding speed input times',
    () {
      expect(_panel(_history(elapsed: 20.25)), {
        'signal': 'green',
        'seconds': 22,
        'bound': 'min',
        'kmh': 37,
      });
      expect(_panel(_history(red: true, elapsed: 62.75)), {
        'signal': 'red',
        'seconds': 28,
        'bound': 'max',
        'kmh': 24,
      });
      expect(_panel(_history(), now: _at(1))['seconds'], 22);
      expect(_panel(_history(red: true), now: _at(1))['seconds'], 26);
    },
  );

  test(
    'uses the earliest actual red, shortest green and latest green onset',
    () {
      final green = _history(greens: [40, 38, 39], amber: [3, 6, 3]);
      // Green-to-red durations are 43, 44 and 42 s. The shortest green was 38 s.
      expect(_panel(green), {
        'signal': 'green',
        'seconds': 22,
        'bound': 'min',
        'kmh': 40,
      });
      final red = _history(red: true, periods: [88, 92, 90]);
      expect(_panel(red), {
        'signal': 'red',
        'seconds': 29,
        'bound': 'max',
        'kmh': 22,
      });
    },
  );

  test(
    'withholds speeds that would require accelerating, speeding or missing green',
    () {
      final green = _history();
      final red = _history(red: true);
      for (final panel in [
        _panel(green, kmh: 35.99),
        _panel(green, kmh: 0),
        _panel(green, cap: 30, kmh: 30),
        _panel(green, kmh: 51),
        _panel(red, kmh: 51),
        _panel(red, cap: 20, kmh: 0),
        _panel(red, cap: 999, kmh: 0),
        _panel(red, meters: 7, kmh: 0),
        _panel(red, meters: 35, accuracy: 17, kmh: 0),
        _panel(red, meters: 250, kmh: 0, cap: 30),
        _panel(_history(red: true, elapsed: 88), kmh: 0),
      ]) {
        expect(
          panel.keys,
          unorderedEquals(['signal', 'seconds']),
          reason: panel.toString(),
        );
      }
    },
  );

  test('invalid GPS, no approach or stale data clear every panel field', () {
    final history = _history();
    for (final panel in [
      _panel(null),
      _panel(History([], _now)),
      _panel(history, freshFix: false),
      _panel(history, meters: null),
      _panel(history, meters: 0),
      _panel(history, meters: 250.01),
      _panel(history, accuracy: 18.1),
      _panel(history, accuracy: 0),
      _panel(history, kmh: -1),
      _panel(history, now: _at(-1)),
      _panel(history, now: _at(9)),
      _panel(_history(elapsed: 65)),
      _panel(_history(red: true, elapsed: 143)),
      for (final invalid in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) ...[
        _panel(history, meters: invalid),
        _panel(history, accuracy: invalid),
        _panel(history, kmh: invalid),
      ],
    ]) {
      expect(panel, isEmpty);
    }
  });

  test(
    'the timer outlasts the phone speed guard but never signals green during predicted amber',
    () {
      final history = _history(elapsed: 35);
      expect(history.estimate(_now), isNull);
      expect(_panel(history, meters: 35), {'signal': 'green', 'seconds': 8});
      expect(_panel(history, now: _at(4.99)), {
        'signal': 'green',
        'seconds': 3,
      });
      expect(_panel(history, now: _at(5)), isEmpty);
      expect(_panel(history, now: _at(7)), isEmpty);
      // The amber from a new measurement replaces the previous green.
      final amber = History([
        ...history.events,
        SignalEvent(_at(5), Phase.amber),
      ], _at(5));
      expect(_panel(amber, now: _at(5)), {'signal': 'amber'});
    },
  );

  test(
    'drops stale observations at the earliest plausible change in variable cycles',
    () {
      final green = _history(greens: [38, 40, 42], elapsed: 37);
      expect(_panel(green)['seconds'], 4);
      expect(_panel(green, now: _at(1)), isEmpty);
      final red = _history(periods: [88, 92, 90], red: true, elapsed: 87);
      expect(_panel(red)['seconds'], 5);
      expect(_panel(red, now: _at(1)), isEmpty);
      expect(_panel(_history(red: true, elapsed: 90)), isEmpty);
    },
  );

  test('unreliable cycles allow only a current observation', () {
    for (final history in [
      _history(periods: [90, 90]),
      _history(periods: [90, 95, 90]),
      _history(greens: [38, 42, 38], amber: [1, 6, 1]),
      _history(greens: [39, 43.1, 41]),
      _history(red: true, periods: [89, 93.5, 90]),
    ]) {
      expect(_panel(history), {'signal': history.last.phase.name});
    }
    for (final phase in [Phase.amber, Phase.prepare, Phase.green, Phase.red]) {
      final current = History([SignalEvent(_at(-1), phase)], _now);
      expect(_panel(current), {'signal': phase.name});
    }
    for (final phase in [Phase.dark, Phase.flashing, Phase.unknown]) {
      expect(_panel(History([SignalEvent(_at(-1), phase)], _now)), isEmpty);
    }
  });

  test(
    'every emitted limit respects both possible stop distances and round-trips via Android codec',
    () {
      const codec = StandardMessageCodec();
      for (final red in [false, true]) {
        final history = _history(red: red);
        var shown = 0;
        for (final error in [4.0, 9.0, 20.0]) {
          for (double meters = 10; meters <= 250; meters += 10) {
            final panel = _panel(history, meters: meters, accuracy: error - 3);
            expect(codec.decodeMessage(codec.encodeMessage(panel)), panel);
            final limit = panel['kmh'] as int?;
            if (limit == null) {
              expect(panel.containsKey('bound'), isFalse);
              continue;
            }
            shown++;
            expect(limit, inInclusiveRange(1, 50));
            expect((meters + error) * 3.6 / limit, lessThan(red ? 67 : 20));
            if (red) {
              expect((meters - error) * 3.6 / limit, greaterThanOrEqualTo(27));
            } else {
              expect(limit, lessThanOrEqualTo(45));
            }
          }
        }
        expect(shown, greaterThan(0));
      }
    },
  );
}
