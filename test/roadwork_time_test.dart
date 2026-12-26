import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/roadwork_time.dart';

void main() {
  test(
    'Hamburg timestamps distinguish the DST fold, gap and explicit zones',
    () {
      expect(hamburgTimestamp('2026-03-29T02:30:00'), isNull);
      expect(hamburgTimestamp('2026-10-25T02:30:00'), isNull);
      expect(
        hamburgTimestamp('2026-10-25T02:30:00+02:00'),
        DateTime.utc(2026, 10, 25, 0, 30),
      );
      expect(
        hamburgTimestamp('2026-10-25T02:30:00+0100'),
        DateTime.utc(2026, 10, 25, 1, 30),
      );
      expect(
        hamburgTimestamp('2026-12-25T22:15:00Z'),
        DateTime.utc(2026, 12, 25, 22, 15),
      );
      expect(
        hamburgTimestamp('2026-07-01T00:00:00'),
        DateTime.utc(2026, 6, 30, 22),
      );
      expect(hamburgTimestamp('2026-02-29T12:15:00'), isNull);
      expect(hamburgTimestamp('2026-02-28T15:65:00'), isNull);
      expect(hamburgClock(DateTime.utc(2026, 12, 31, 23)), DateTime.utc(2027));
    },
  );

  RoadworkSchedule december(String scope) =>
      RoadworkSchedule.tryParse('25.12.2026', '26.12.2026', scope)!;
  DateTime utc(int day, int hour, [int minute = 0]) =>
      DateTime.utc(2026, 12, day, hour, minute);

  test('inclusive calendar dates, strict parsing and half-open visits', () {
    for (final begin in [
      '1.12.2026',
      '2026-12-01',
      '31.11.2026',
      '27.12.2026',
    ]) {
      expect(RoadworkSchedule.tryParse(begin, '26.12.2026', ''), isNull);
    }
    final plan = december('Bauarbeiten');
    expect(plan.uncertain, isFalse);
    expect(plan.overlap(utc(24, 22), utc(24, 23)), 0);
    expect(plan.overlap(utc(24, 23), utc(24, 23, 1)), 1);
    expect(plan.overlap(utc(26, 22), utc(26, 23)), 1);
    expect(plan.overlap(utc(26, 23), utc(27, 0)), 0);
    expect(plan.overlap(utc(25, 15), utc(25, 15)), 0);
  });

  test('recurring overnight works have no invented previous evening', () {
    final plan = december('Täglich von 22:15 bis 06:00 Uhr gesperrt');
    expect(plan.uncertain, isFalse);
    expect(plan.overlap(utc(25, 0), utc(25, 1)), 0);
    expect(plan.overlap(utc(25, 21), utc(25, 21, 15)), 0);
    expect(plan.overlap(utc(25, 21, 15), utc(25, 22)), 1);
    expect(plan.overlap(utc(25, 23), utc(26, 1)), 1);
    expect(plan.overlap(utc(26, 5), utc(26, 6)), 0);
    expect(plan.overlap(utc(26, 22), utc(26, 23)), 1);
  });

  test('a nightly release is an exception to the reported closure', () {
    final plan = december('Vollsperrung, Freigabe jede Nacht 22 – 6 Uhr');
    expect(plan.overlap(utc(25, 16), utc(25, 17)), 1);
    expect(plan.overlap(utc(25, 23), utc(26, 2)), 0);
    expect(plan.overlap(utc(26, 5), utc(26, 6)), 1);
    final partial = december('Teilöffnung täglich 22.00 bis 05.00 Uhr');
    expect(partial.uncertain, isTrue);
    expect(partial.overlap(utc(25, 21), utc(25, 22)), 1);
  });

  test('unclear constraints do not silently rule out a route warning', () {
    for (final text in [
      '22 bis 6 Uhr',
      'Montag bis Freitag nachts 22-6 Uhr',
      'täglich 05:00–08:00 und 16:00–19:00 Uhr',
      'täglich ab 22 Uhr',
      'täglich 19 bis 24:10 Uhr',
      'täglich 22–6 Uhr gesperrt, für Busse befahrbar',
      'nachts 22 bis 6 Uhr teilweise freigegeben',
    ]) {
      final plan = december(text);
      expect(plan.uncertain, isTrue, reason: text);
      expect(plan.overlap(utc(25, 11), utc(25, 12)), 1, reason: text);
    }
  });

  test(
    'uniform arrival error respects the whole visit and counts a shift once',
    () {
      final plan = december('täglich von 22 Uhr bis 6 Uhr');
      expect(
        plan.overlap(
          utc(25, 20, 55),
          utc(25, 21, 5),
          uncertainty: const Duration(minutes: 10),
        ),
        .75,
      );
      expect(
        plan.overlap(
          utc(26, 5),
          utc(26, 6),
          uncertainty: const Duration(minutes: 10),
        ),
        .5,
      );
      expect(
        plan.overlap(
          utc(25, 20),
          utc(26, 22),
          uncertainty: const Duration(hours: 2),
        ),
        1,
      );
    },
  );

  test('daily windows inside the DST switch hour are skipped or repeated', () {
    final plan = RoadworkSchedule.tryParse(
      '01.03.2026',
      '31.10.2026',
      'täglich 02:15 – 02:45 Uhr',
    )!;
    DateTime spring(int hour) => DateTime.utc(2026, 3, 29, hour);
    DateTime autumn(int hour, int minute) =>
        DateTime.utc(2026, 10, 25, hour, minute);
    expect(plan.overlap(spring(0), spring(4)), 0);
    expect(plan.overlap(autumn(0, 20), autumn(0, 25)), 1);
    expect(plan.overlap(autumn(0, 50), autumn(1, 10)), 0);
    expect(plan.overlap(autumn(1, 20), autumn(1, 25)), 1);
  });
}
