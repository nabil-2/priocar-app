import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/signals.dart';

final _now = DateTime.utc(2026, 12, 21, 12);

DateTime _s(int seconds) => _now.add(Duration(seconds: seconds));

Map<String, dynamic> _observation(int seconds, Object? result, {int lag = 1}) =>
    {
      'phenomenonTime': _s(seconds).toIso8601String(),
      'resultTime': _s(seconds + lag).toIso8601String(),
      'result': result,
    };

History _parse(List<dynamic> entries) =>
    History.parse({'value': entries}, _now);

// The last green starts 20 seconds ago if currently green, 63 if red.
// A completed cycle is green, amber, red, red-amber, next green.
History _cycles({
  List<int> periods = const [90, 90, 90],
  List<int> lengths = const [40, 40, 40, 40],
  bool red = false,
  int? anchor,
}) {
  final rows = <Map<String, dynamic>>[];
  var green = (anchor ?? (red ? -63 : -20)) - periods.reduce((a, b) => a + b);
  for (int i = 0; i <= periods.length; i++) {
    rows.add(_observation(green, 3));
    if (i == periods.length && !red) break;
    rows.add(_observation(green + lengths[i], 2));
    rows.add(_observation(green + lengths[i] + 3, 1));
    if (i == periods.length) break;
    green += periods[i];
    rows.add(_observation(green - 1, 4));
  }
  return _parse(rows.reversed.toList());
}

void main() {
  test('a late tail is trimmed without splicing across the gap', () {
    final payload = {
      'value': [
        _observation(-2, 1),
        _observation(-5, 2),
        _observation(-35, 3, lag: 10),
        _observation(-36, 4),
      ],
    };
    expect(() => History.parse(payload, _now), throwsFormatException);
    final h = History.fromPoll(payload, _now);
    expect(h.events.map((e) => e.phase), [Phase.amber, Phase.red]);
    expect(h.estimate(_now), isNull);
  });

  test(
    'late current or previous observations and reversed times are rejected',
    () {
      for (final rows in [
        [_observation(-15, 1, lag: 10)],
        [_observation(-1, 1), _observation(-21, 2, lag: 10)],
        [_observation(-1, 1), _observation(-4, 2), _observation(-4, 3)],
        [
          _observation(-1, 1),
          _observation(-4, 2),
          _observation(-21, 3, lag: -9),
        ],
      ]) {
        expect(
          () => History.fromPoll({'value': rows}, _now),
          throwsFormatException,
        );
      }
      expect(History([], _now).fresh(_now), isFalse);
    },
  );

  group('Hamburg observation parsing', () {
    test(
      'maps the SensorThings primary_signal states, including nonstandard codes',
      () {
        expect([0, 1, 2, 3, 4, 5, 6, 9, null, '3', 99].map(Phase.parse), [
          Phase.dark,
          Phase.red,
          Phase.amber,
          Phase.green,
          Phase.prepare,
          Phase.flashing,
          Phase.flashing,
          Phase.unknown,
          Phase.unknown,
          Phase.unknown,
          Phase.unknown,
        ]);
      },
    );

    test('uses the controller timestamp and returns chronological changes', () {
      final result = _parse([
        _observation(-5, 1),
        _observation(-8, 2),
        _observation(-57, 3),
      ]);
      expect(result.events.map((v) => v.phase), [
        Phase.green,
        Phase.amber,
        Phase.red,
      ]);
      expect(result.last.when, _s(-5));
      expect(result.checked, _now);
      expect(result.estimate(_now), isNull);
    });

    test(
      'rejects empty, mixed-timezone, future, delayed, reversed and duplicate events',
      () {
        final local = '2026-12-21T11:59:55';
        for (final rows in <List<dynamic>>[
          [],
          [null],
          [{}],
          [_observation(-4, 1, lag: 0), _observation(-5, 2, lag: 3)],
          [_observation(-5, 3)..['phenomenonTime'] = local],
          [_observation(-5, 3)..['resultTime'] = local],
          [_observation(1, 1)],
          [_observation(0, 3, lag: 3)],
          [_observation(-20, 2, lag: 9)],
          [_observation(-20, 2, lag: -9)],
          [_observation(-3, 1), _observation(-2, 2)],
          [_observation(-3, 1), _observation(-3, 2)],
          [_observation(-3, 1)..['resultTime'] = 'bad'],
        ]) {
          expect(
            () => _parse(rows),
            throwsFormatException,
            reason: rows.toString(),
          );
        }
      },
    );

    test(
      'live client requests only recent event fields with result time descending',
      () async {
        final client = MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.scheme, 'https');
          expect(request.url.host, 'tld.iot.hamburg.de');
          expect(request.url.path, '/v1.1/Datastreams(2421)/Observations');
          expect(request.url.queryParameters[r'$top'], '24');
          expect(request.url.queryParameters[r'$orderby'], 'resultTime desc');
          expect(
            request.url.queryParameters[r'$select'],
            'phenomenonTime,resultTime,result',
          );
          return http.Response(
            jsonEncode({
              'value': [_observation(-1, 1)],
            }),
            200,
          );
        });
        addTearDown(client.close);
        final history = await hamburgHistory(client, 2421);
        expect(history.last.phase, Phase.red);
        expect(history.last.when, _s(-1));
      },
    );

    test('HTTP failure and invalid JSON do not generate a phase', () async {
      for (final response in [
        http.Response('busy', 429),
        http.Response('not JSON', 200),
      ]) {
        final client = MockClient((_) async => response);
        addTearDown(client.close);
        await expectLater(hamburgHistory(client, 2421), throwsFormatException);
      }
    });
  });

  group('freshness and observed cycle consistency', () {
    test(
      'fractional transitions retain their full uncertainty and margins',
      () {
        History shifted(int index, int ms) {
          final events = _cycles(red: true).events;
          final event = events[index];
          events[index] = SignalEvent(
            event.when.add(Duration(milliseconds: ms)),
            event.phase,
          );
          return History(events, _now);
        }

        // Move one start by 0.6 s, leaving the following amber unchanged.
        final window = shifted(4, 600).estimate(_now)!;
        expect(window.begin, _s(31).add(const Duration(milliseconds: 600)));
        expect(window.end, _s(62).subtract(const Duration(milliseconds: 1200)));
        expect(shifted(2, 3500).estimate(_now), isNull); // 6.5 s amber.
        expect(shifted(1, 2000).estimate(_now), isNotNull);
      },
    );

    test(
      'strict green spread cannot be rounded below its four-second limit',
      () {
        final events = _cycles().events;
        final amber = events[1];
        events[1] = SignalEvent(
          amber.when.add(const Duration(milliseconds: 4200)),
          Phase.amber,
        );
        events[2] = SignalEvent(
          events[2].when.add(const Duration(milliseconds: 4200)),
          Phase.red,
        );
        expect(History(events, _now).estimate(_now), isNull);
      },
    );

    test('a fresh HTTP check cannot make an old controller reading fresh', () {
      for (final (code, lifetime) in [(1, 100), (3, 65), (2, 5), (4, 5)]) {
        expect(_parse([_observation(1 - lifetime, code)]).fresh(_now), isTrue);
        expect(_parse([_observation(-lifetime, code)]).fresh(_now), isFalse);
      }
    });

    test('losing updates or rolling back the clock invalidates estimates', () {
      final sample = _cycles();
      expect(sample.fresh(_s(-1)), isFalse);
      expect(sample.estimate(_s(-1)), isNull);
      expect(sample.fresh(_s(8)), isTrue);
      expect(sample.fresh(_s(9)), isFalse);
      expect(sample.estimate(_s(9)), isNull);
    });

    test('green uses only the current interval with margins on both sides', () {
      final green = _cycles().estimate(_now)!;
      expect(green.begin, _s(-16));
      expect(green.end, _s(15));
      expect(_cycles(anchor: -35).estimate(_now), isNull);
      expect(_cycles(anchor: -65).estimate(_now), isNull);
    });

    test('red uses the conservative overlap of the next cycle only', () {
      final red = _cycles(
        red: true,
        periods: [88, 92, 90],
        lengths: [38, 40, 41, 42],
      ).estimate(_now)!;
      expect(red.begin, _s(33));
      expect(red.end, _s(58));
      expect(_cycles(red: true, anchor: -90).estimate(_now), isNull);
      expect(_cycles(red: true, anchor: -91).estimate(_now), isNull);
    });

    test(
      'rejects insufficient, erratic or physically implausible cycle lengths',
      () {
        for (final history in [
          _cycles(periods: [90, 90]),
          _cycles(periods: [90, 95, 90]),
          _cycles(lengths: [40, 40, 35, 40]),
          _cycles(red: true, lengths: [40, 40, 40, 47]),
          _cycles(periods: [29, 29, 29], lengths: [18, 18, 18]),
          _cycles(periods: [151, 151, 151]),
          _cycles(lengths: [11, 11, 11]),
          _cycles(periods: [46, 46, 46]),
        ]) {
          expect(history.estimate(_now), isNull);
        }
      },
    );

    test(
      'missing, unknown and flashing transitions never count as a stable cycle',
      () {
        final valid = _cycles().events;
        for (final phase in [
          null,
          Phase.unknown,
          Phase.flashing,
          Phase.dark,
          Phase.red,
        ]) {
          final broken = [...valid]..removeAt(1);
          if (phase != null) {
            broken.insert(1, SignalEvent(valid[1].when, phase));
          }
          expect(History(broken, _now).estimate(_now), isNull);
        }
        for (final phase in [
          Phase.amber,
          Phase.prepare,
          Phase.flashing,
          Phase.unknown,
          Phase.dark,
        ]) {
          final current = History([...valid, SignalEvent(_s(-1), phase)], _now);
          expect(current.estimate(_now), isNull);
        }
      },
    );
  });

  group('average speed band', () {
    test('a fractional start cannot round an early arrival into green', () {
      final interval = GreenWindow(
        _s(20).add(const Duration(microseconds: 1)),
        _s(25),
      );
      expect(
        interval.band(_now, meters: 200, accuracy: 0, kmh: 45, cap: 50)?.high,
        35,
      );
    });

    final window = GreenWindow(_s(20), _s(25));
    SpeedBand? band({
      double meters = 200,
      double accuracy = 10,
      double kmh = 45,
      int cap = 50,
    }) => window.band(
      _now,
      meters: meters,
      accuracy: accuracy,
      kmh: kmh,
      cap: cap,
    );

    test('accounts for distance error before rounding inward', () {
      expect(band()?.label, '31–34');
      expect(band(accuracy: 0)?.label, '30–36');
      expect(band(accuracy: 20)?.label, '32');
      expect(band(accuracy: 19, kmh: 50), isNull);
    });

    test('unsafe, missing and out-of-range values are withheld', () {
      for (final invalid in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(band(meters: invalid), isNull);
        expect(band(accuracy: invalid), isNull);
        expect(band(kmh: invalid), isNull);
      }
      expect(band(meters: 49), isNull);
      expect(band(accuracy: -1), isNull);
      expect(band(accuracy: 20.1), isNull);
      expect(band(kmh: 14.9), isNull);
      expect(band(kmh: 51.1), isNull);
      expect(band(cap: 14), isNull);
      expect(band(meters: 400), isNull);
      expect(band(meters: 60), isNull);
    });

    test(
      'a current green never asks for acceleration or exceeding the cap',
      () {
        final current = GreenWindow(_s(-10), _s(25));
        expect(
          current
              .band(_now, meters: 200, accuracy: 10, kmh: 40.9, cap: 50)
              ?.high,
          40,
        );
        expect(
          current.band(_now, meters: 200, accuracy: 10, kmh: 51, cap: 50)?.high,
          50,
        );
        expect(
          current.band(_now, meters: 200, accuracy: 10, kmh: 50, cap: 50)?.low,
          33,
        );
      },
    );

    test('even the extreme arrival times stay inside the permitted window', () {
      var accepted = 0;
      for (final (start, end) in [(-5, 12), (0, 40), (15, 26), (35, 57)]) {
        final green = GreenWindow(_s(start), _s(end));
        for (final error in [0.0, 5.0, 17.5]) {
          for (final speed in [16.0, 30.0, 46.25, 50.8]) {
            for (double meters = 50; meters <= 250; meters += 25) {
              final band = green.band(
                _now,
                meters: meters,
                accuracy: error,
                kmh: speed,
                cap: 50,
              );
              if (band == null) continue;
              accepted++;
              expect(band.low, greaterThanOrEqualTo(15));
              expect(band.low, greaterThanOrEqualTo(speed * .65));
              expect(band.high, greaterThanOrEqualTo(band.low));
              expect(band.high, lessThanOrEqualTo(50));
              expect(band.high, lessThanOrEqualTo(speed));
              expect(
                (meters - error) * 3.6 / band.high,
                greaterThanOrEqualTo(start - 1e-8),
              );
              expect(
                (meters + error) * 3.6 / band.low,
                lessThanOrEqualTo(end + 1e-8),
              );
            }
          }
        }
      }
      expect(accepted, greaterThan(0));
    });

    test('no advice as green ends or when too far in the future', () {
      final ending = GreenWindow(_s(-10), _s(5));
      expect(
        ending.band(_now, meters: 50, accuracy: 2, kmh: 50, cap: 50),
        isNull,
      );
      final later = GreenWindow(_s(61), _s(90));
      expect(
        later.band(_now, meters: 600, accuracy: 4, kmh: 35, cap: 40),
        isNull,
      );
    });
  });
}
