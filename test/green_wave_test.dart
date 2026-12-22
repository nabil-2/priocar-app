import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/green_wave.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/signals.dart';

LatLng pt(int meters) => LatLng(53 + meters / 111195, 10);
List lane(
  int stream,
  int junction,
  int meters, {
  String group = 'A',
  int? exit,
}) => [
  stream,
  '$junction',
  '$stream',
  'in',
  'out',
  group,
  for (final i in [
    meters,
    meters - 15,
    meters + 15,
    exit ?? (meters + 40),
  ]) ...[10, pt(i).latitude],
];
LaneCatalog catalog(List rows) =>
    LaneCatalog.fromJson({'names': <String, dynamic>{}, 'lanes': rows});
final now = DateTime.utc(2026, 1, 1);
History green({int age = 5}) => History([
  for (int i = 3; i >= 0; i--)
    for (final e in [
      (0, Phase.green),
      (50, Phase.amber),
      (53, Phase.red),
      (88, Phase.prepare),
    ])
      if (i != 0 || e.$1 == 0)
        SignalEvent(now.subtract(Duration(seconds: 90 * i + age - e.$1)), e.$2),
], now);
void main() {
  final path = [pt(0), pt(300), pt(650)];
  final s = catalog([
    lane(2, 1, 80),
    lane(1, 1, 80),
    lane(3, 2, 190),
    lane(4, 3, 300),
  ]);
  test(
    'ordered polyline stop lines, duplicate signals, exact search boundary, reverse direction',
    () {
      final lights = s.alongRoute(path);
      expect(lights.map((l) => l.lane?.stream), [1, 3, 4]);
      expect(lights.last.meters, closeTo(300, .1));
      expect(s.alongRoute(path.reversed.toList()), isEmpty);
      expect(s.alongRoute(path, limit: 250), hasLength(2));
      expect(s.alongRoute([pt(0), pt(210)]).last.lane, isNull);
      final ambiguous = catalog([
        lane(1, 1, 80),
        lane(2, 1, 80, group: 'B'),
        lane(3, 2, 190),
      ]);
      expect(ambiguous.alongRoute(path).first.lane, isNull);
    },
  );
  test(
    'range narrows at each line and only consecutive reliable lights count',
    () {
      final following = s.alongRoute(path).skip(1).toList();
      Wave? check(Map<int, History> samples, {double kmh = 30, DateTime? at}) =>
          commonBand(
            now: at ?? now,
            first: const SpeedBand(20, 30),
            accuracy: 3,
            kmh: kmh,
            cap: 30,
            following: following,
            histories: samples,
          );
      expect(check({4: green()}), isNull);
      expect(check({3: green(), 4: green(age: 36)})?.count, 2);
      expect(check({3: green(age: 36)}), isNull);
      expect(check({3: green()}, kmh: 29), isNull);
      expect(
        check({3: green()}, at: now.add(const Duration(seconds: 9))),
        isNull,
      );
      final wave = check({3: green(), 4: green()})!;
      expect(wave.count, 3);
      expect(wave.band.label, '28–30');
    },
  );
  test('late polls do not survive a change of route or a gap', () async {
    final samples = <int, Completer<History>>{};
    final monitor = WaveMonitor(
      (id) => (samples[id] = Completer()).future,
      () {},
    );
    final lines = s.alongRoute(path);
    final first = Approach(lines.first.lane!, 80);
    final route = Object();
    monitor.update(now, route, first, [
      lines.first,
      (lane: null, meters: 180.0),
      lines.last,
    ]);
    expect(samples, isEmpty);
    monitor.update(now, route, first, lines);
    expect(samples.keys, [3, 4]);
    monitor.reset();
    for (final item in samples.values) {
      item.complete(green());
    }
    await Future<void>.delayed(Duration.zero);
    expect(monitor.band(now, const SpeedBand(20, 30), 3, 30, 30), isNull);
    monitor.update(now, route, first, lines);
    expect(
      samples[3]!.isCompleted,
      isTrue,
      reason: 'transient resets cannot start duplicate requests',
    );
    monitor.update(now.add(const Duration(seconds: 12)), route, first, lines);
    samples[3]!.complete(green());
    samples[4]!.completeError(StateError('offline'));
    await Future<void>.delayed(Duration.zero);
    expect(monitor.band(now, const SpeedBand(20, 30), 3, 30, 30)?.count, 2);
    expect(
      monitor.band(
        now,
        const SpeedBand(20, 30),
        3,
        30,
        30,
        exclude: (_, _) => true,
      ),
      isNull,
    );
    monitor.update(now, Object(), first, lines);
    expect(monitor.band(now, const SpeedBand(20, 30), 3, 30, 30), isNull);
  });
}
