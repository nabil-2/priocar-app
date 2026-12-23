import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/queue_delay.dart';

const prior = (intercept: 1.2, perMeter: .20, brake: .215);

QueueDelay? delay(
  List<QueueStop> stops, {
  double meters = 100,
  double kmh = 36,
  bool stopped = false,
}) => queueDelay(
  stops: stops,
  meters: meters,
  kmh: kmh,
  stopped: stopped,
  prior: prior,
);

QueueStop stop(double meters, {int day = 0, double? restart}) =>
    (day: day, meters: meters, restart: restart);

void main() {
  test(
    'while moving a simulated calibration never creates a personal queue',
    () {
      expect(delay([]), isNull);
      final one = delay([stop(40)])!;
      // 40m at 10m/s, 9.2s startup, minus 2.15s deceleration.
      expect(one.confidence, .25);
      expect(one.extra, closeTo((4 + 9.2 - 2.15) / 4, .0001));
      expect(delay([stop(40)], meters: 25), isNull);
      expect(delay([stop(40)], kmh: 4), isNull);
      expect(delay([stop(40)], kmh: double.nan), isNull);
      expect(delay([stop(40)], kmh: 101), isNull);
      expect(delay([stop(40)], meters: double.nan), isNull);
    },
  );

  test(
    'after stopping measured range replaces history, startup residuals adapt gradually',
    () {
      double? at(double meters, List<QueueStop> stops) =>
          delay(stops, meters: meters, kmh: 0, stopped: true)?.extra;
      expect(at(18, []), closeTo(4.8, .001));
      expect(at(18, [stop(75)]), closeTo(4.8, .001));
      expect(at(18, [stop(19, restart: 7)]), closeTo(5.3, .001));
      expect(at(18, [stop(19, restart: 40)]), closeTo(5.8, .001));
      expect(at(80, [stop(75, restart: 40)]), 16);
      expect(at(1, []), isNull);
      expect(at(90, []), isNull);
      expect(delay([stop(75)], stopped: true), isNull);
    },
  );

  test('recent distances dominate, a one-day outlier cannot take over', () {
    final typical = [stop(32), stop(32, day: 1)];
    final latest = [...typical, stop(170, day: 2)];
    final expanded = delay(latest)!;
    final expected = delay([...typical, stop(32, day: 2)])!;
    expect(expanded.extra, closeTo(expected.extra, .0001));
    final changed = delay([...latest, stop(10, day: 360)])!;
    expect(changed.extra, closeTo(delay([stop(10)])!.extra, .01));
    expect(changed.confidence, closeTo(.25, .001));
    final more = delay([for (int i = 0; i < 18; i++) stop(90, day: i)])!;
    expect(more.extra, lessThanOrEqualTo(20));
    expect(more.extra, greaterThan(expanded.extra));
  });
}
