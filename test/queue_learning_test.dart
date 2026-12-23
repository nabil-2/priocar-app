import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/queue_delay.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/signals.dart';

import 'report_learning_test.dart' show catalog, day, lane;

void pass(
  TripReports r, {
  int n = 0,
  DateTime? started,
  double accuracy = 3,
  List<double> samples = const [31, 32, 29, 34, 30],
  bool repeat = false,
  bool indicator = false,
  bool demo = false,
  bool breakSignal = false,
  bool incomplete = false,
  bool creep = false,
  int green = 8,
}) {
  final start = started ?? day(n);
  DateTime at(int i) => start.add(Duration(seconds: i));
  for (int i = 0; i <= (incomplete ? 10 : 14); i++) {
    final sampling = i >= 3 && i < 8;
    final meters = sampling
        ? samples[i - 3]
        : i < 3
        ? 60.0 - i * 10
        : i < 11
        ? 30.0
        : 80.0 - 5 * i;
    r.observe(
      at(i),
      fix: repeat && sampling ? at(3) : at(i),
      kmh: i < 3 || i >= 11
          ? 20
          : creep && i == 7
          ? 5
          : 0,
      accuracy: sampling ? accuracy : 3,
      approach: Approach(lane, meters, usesIndicator: indicator),
      demo: demo,
      history: History([
        SignalEvent(at(-12), Phase.red),
        if (i >= 8) ...[
          if (breakSignal) SignalEvent(at(green - 1), Phase.dark),
          SignalEvent(at(green), Phase.green),
        ],
      ], at(i)),
    );
  }
  r.finish(at(15));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'an uninterrupted queue across midnight belongs to the approach day',
    () async {
      final arrival = DateTime(2026, 1, 5, 23, 59, 55).toUtc();
      final departure = arrival.add(const Duration(seconds: 15));
      final r = TripReports.memory(clock: () => departure);
      addTearDown(r.dispose);
      await r.ready;
      pass(r, started: arrival);
      final stats = r.learning.junctions.single;
      expect(stats.stopMeters, 31);
      expect(stats.restart, 3);
      QueueDelay? estimate(DateTime t) =>
          r.queueEstimate(Approach(lane, 100), t, kmh: 30, stopped: false);
      expect(estimate(arrival), isNotNull);
      expect(estimate(departure), isNull);
    },
  );

  test(
    'a short queue is recovered only if delayed green covered the pass',
    () async {
      final start = day(1);
      DateTime at(int seconds) => start.add(Duration(seconds: seconds));
      final red = SignalEvent(at(-10), Phase.red);
      Future<TripReports> late(int green, {bool erase = false}) async {
        final r = TripReports.memory(
          clock: () => at(17),
          followUp: (_) async =>
              History([red, SignalEvent(at(green), Phase.green)], at(17)),
        );
        await r.ready;
        const ranges = [47, 39, 29, 21, 13, 9, 7, 7, 7, 7, 7, 6, 3];
        for (int i = 0; i < ranges.length; i++) {
          r.observe(
            at(i),
            accuracy: 3,
            kmh: i < 6
                ? 20
                : i < 11
                ? 0
                : 7,
            approach: Approach(lane, ranges[i].toDouble()),
            history: History([red], at(i)),
          );
        }
        expect(r.learning.junctions, isEmpty);
        r.observe(at(13), accuracy: 3, kmh: 12);
        r.observe(at(17), accuracy: 3, kmh: 20);
        if (erase) r.learning.clear();
        await Future<void>.delayed(Duration.zero);
        return r;
      }

      final valid = (await late(9)).learning.junctions.single;
      expect(valid.stopMeters, 7);
      expect(valid.restart, 2);
      expect(valid.passed, 1);
      expect((await late(13)).learning.junctions.single.passed, 0);
      expect((await late(9, erase: true)).learning.junctions, isEmpty);
    },
  );

  test(
    'only verified real red stands on a complete unambiguous approach count',
    () async {
      final r = TripReports.memory(clock: () => day(20));
      await r.ready;
      pass(r, n: 0, demo: true);
      pass(r, n: 1, accuracy: 11);
      pass(r, n: 2, samples: [20, 25, 30, 35, 40]);
      pass(r, n: 3, repeat: true);
      pass(r, n: 4, indicator: true);
      pass(r, n: 5, breakSignal: true);
      pass(r, n: 6, incomplete: true);
      pass(r, n: 7, green: 4);
      expect(r.learning.junctions.every((j) => j.distanceStops == 0), isTrue);
      pass(r, n: 8, creep: true);
      final first = r.learning.junctions.single;
      expect(first.distanceStops, 1);
      expect(first.stopMeters, 31.5);
      pass(r, n: 9, samples: [20, 20, 20, 20, 20]);
      pass(r, n: 9, samples: [60, 60, 60, 60, 60]);
      expect(first.distanceStops, 2);
      expect(first.stopMeters, closeTo(25.75, .001));
    },
  );

  test(
    'one observed tail can influence a later encounter, never another direction or time',
    () async {
      final r = TripReports.memory(clock: () => day(2));
      await r.ready;
      double? extra(Lane l, DateTime t) =>
          r.queueEstimate(Approach(l, 140), t, kmh: 30, stopped: false)?.extra;
      expect(extra(lane, day(1)), isNull);
      pass(r, n: 1);
      expect(extra(lane, day(0)), isNull);
      expect(extra(lane, day(1)), greaterThan(0));
      expect(extra(catalog.lanes[1], day(1)), extra(lane, day(1)));
      expect(extra(catalog.lanes[2], day(1)), isNull);
      expect(extra(lane, day(1).add(const Duration(hours: 4))), isNull);
      expect(extra(lane, day(2)), greaterThan(0));
      r.learning.setEnabled(false);
      expect(extra(lane, day(2)), isNull);
      r.learning.setEnabled(true);
      r.learning.clear(lane.junction);
      expect(extra(lane, day(2)), isNull);
    },
  );

  test(
    'red stop distance and optional release delay survive JSON, malformed rows are atomic',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('priocar/learning-files');
      String? data;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return data;
        data = call.arguments as String;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final r = TripReports.memory(clock: () => day(3));
      await r.ready;
      pass(r);
      pass(r, n: 1, creep: true);
      await r.learning.exportBackup();
      final source = jsonDecode(data!) as Map;
      final ranges = (source['rows'] as List)
          .where((row) => row[5] == 3)
          .toList();
      expect(ranges, hasLength(2));
      expect(ranges.first[8], 31);
      expect(ranges.first[9], 3);
      expect(ranges.last[9], isNull);
      final copy = TripReports.memory(clock: () => day(3));
      await copy.ready;
      expect(
        await copy.learning.importBackup(),
        (source['rows'] as List).length,
      );
      expect(await copy.learning.importBackup(), 0);
      final stats = copy.learning.junctions.single;
      expect(stats.visits, 2);
      expect(stats.distanceStops, 2);
      expect(stats.passed, 2);
      expect(stats.stopMeters, 31.25);
      expect(stats.restart, 3);
      copy.learning.clear();
      for (final (index, invalid) in [
        (6, 1),
        (8, 251),
        (8, 0),
        (9, 61),
        (9, -1),
        (10, 32),
      ]) {
        data = jsonEncode({
          ...source,
          'rows': [
            ranges.first,
            [...ranges.last as List]..[index] = invalid,
          ],
        });
        await expectLater(copy.learning.importBackup(), throwsFormatException);
        expect(copy.learning.junctions, isEmpty);
      }
    },
  );
}
