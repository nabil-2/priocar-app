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
    'a disputed lookahead cannot revive a previous green from a delayed poll',
    () async {
      final socket = StreamController<Map<String, dynamic>>(sync: true);
      final snapshot = green();
      var response = snapshot;
      final monitor = WaveMonitor(
        (_) async => response,
        () {},
        subscribe: (_) => socket.stream,
        clock: () => now,
      );
      final lines = s.alongRoute(path).take(2).toList();
      final head = Approach(lines.first.lane!, 80);
      final route = Object();
      Future<void> check(int seconds) async {
        monitor.update(now.add(Duration(seconds: seconds)), route, head, lines);
        await Future<void>.delayed(Duration.zero);
      }

      Wave? band() => monitor.band(now, const SpeedBand(20, 30), 3, 30, 30);
      await check(0);
      expect(band(), isNotNull);
      socket.add({
        'phenomenonTime': snapshot.last.when.toIso8601String(),
        'resultTime': now.toIso8601String(),
        'result': 1,
      });
      expect(band(), isNull);
      response = green(age: 6);
      await check(4);
      expect(band(), isNull);
      response = snapshot;
      await check(5);
      expect(band(), isNotNull);
      monitor.reset();
      await socket.close();
    },
  );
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
  test(
    'live lookahead only observes the two relevant lanes and cannot rewind',
    () async {
      final sockets = <int, StreamController<Map<String, dynamic>>>{};
      final loads = <int, Completer<History>>{};
      final monitor = WaveMonitor(
        (id) => (loads[id] = Completer()).future,
        () {},
        subscribe: (id) => (sockets[id] = StreamController(sync: true)).stream,
        clock: () => now,
      );
      final lines = s.alongRoute(path);
      final head = Approach(lines.first.lane!, 80);
      final route = Object();
      final routeWithMore = [
        ...lines,
        (lane: catalog([lane(5, 5, 400)]).lanes.single, meters: 400.0),
      ];
      monitor.update(now, route, head, routeWithMore);
      expect(sockets.keys, [3, 4]);
      expect(loads.keys, [3, 4]);
      for (final load in loads.values) {
        load.complete(green());
      }
      await Future<void>.delayed(Duration.zero);
      int? count() =>
          monitor.band(now, const SpeedBand(20, 30), 3, 30, 30)?.count;
      expect(count(), 3);
      monitor.update(
        now.add(const Duration(seconds: 4)),
        route,
        head,
        routeWithMore,
      );
      final amber = {
        'phenomenonTime': now
            .subtract(const Duration(seconds: 1))
            .toIso8601String(),
        'resultTime': now.toIso8601String(),
        'result': 2,
      };
      sockets[4]!.add(amber);
      expect(count(), 2);
      for (final load in loads.values) {
        load.complete(green());
      }
      await Future<void>.delayed(Duration.zero);
      expect(count(), 2);
      monitor.update(
        now.add(const Duration(seconds: 5)),
        route,
        head,
        lines.take(2).toList(),
      );
      expect(sockets[4]!.hasListener, isFalse);
      expect(sockets[3]!.hasListener, isTrue);
      monitor.reset();
      expect(sockets[3]!.hasListener, isFalse);
      for (final socket in sockets.values) {
        await socket.close();
      }
    },
  );

  test(
    'restoring the same path does not treat discarded valid signals as failures',
    () async {
      final reads = <int>[];
      final monitor = WaveMonitor((id) async {
        reads.add(id);
        if (id == 4) throw StateError('offline');
        return green();
      }, () {});
      final pathLights = s.alongRoute(path);
      final first = Approach(pathLights.first.lane!, 80);
      final route = Object();
      monitor.update(now, route, first, pathLights);
      await Future<void>.delayed(Duration.zero);
      monitor.reset();
      monitor.update(now, route, first, pathLights);
      expect(reads, [3, 4]);
      monitor.update(
        now.add(const Duration(seconds: 1)),
        route,
        first,
        pathLights,
      );
      expect(reads, [3, 4, 3]);
      await Future<void>.delayed(Duration.zero);
      monitor.update(
        now.add(const Duration(seconds: 12)),
        route,
        first,
        pathLights,
      );
      expect(reads, [3, 4, 3, 3, 4]);
      monitor.reset();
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
