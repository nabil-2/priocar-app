import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/reports_page.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/traffic_match.dart';

final day = DateTime.utc(2026, 3, 2, 8);
DateTime at(int seconds) => day.add(Duration(seconds: seconds));
final lanes = LaneCatalog.fromJson({
  'names': {'1': 'Kreuzung'},
  'lanes': [
    for (final n in [1, 2])
      [n, '1', '$n', '1', '2', 'A', 10, 53.51, 10, 53.50, 10, 53.52, 10, 53.53],
  ],
}).lanes;
final lane = Approach(lanes.first, 80);
final other = Approach(lanes.last, 75);
History h(int time, List<(int, Phase)> events) => History([
  for (final (n, phase) in events) SignalEvent(at(n), phase),
], at(time));

DriveRoute route([double bend = 10]) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'routes': [
    {
      'geometry': {
        'coordinates': [
          [10, 53.50],
          [bend, 53.505],
          [10, 53.51],
        ],
      },
      'duration': 100,
    },
  ],
});

void main() {
  test('refreshing a GPS fix cannot finish the six-second arrival hold', () {
    final r = TripReports.memory();
    addTearDown(r.dispose);
    final path = route();
    r.start(day, route: path);
    r.observe(day, accuracy: 3, kmh: 20);
    final end = path.points.last;
    for (final (second, fix) in [(1, 1), (3, 3), (5, 5), (7, 5)]) {
      r.observe(
        at(second),
        fix: at(fix),
        accuracy: 3,
        progress: path.progress(end),
        here: end,
      );
    }
    expect(r.last, isNull);
    r.observe(
      at(8),
      fix: at(7),
      accuracy: 3,
      progress: path.progress(end),
      here: end,
    );
    expect(r.last!.arrived, isTrue);
    expect(r.last!.elapsed, 1);
  });

  test('a stale final position cannot produce a comparable journey', () async {
    final r = TripReports.memory();
    await r.ready;
    r.start(day, route: route());
    r.setComparisons(true);
    expect(r.current!.compare, isTrue);
    r.setTraffic(TrafficLoad.normal);
    r.observe(day, accuracy: 3, kmh: 20);
    r.finish(at(3600), arrived: true);
    expect(r.last!.comparable, isFalse);
    expect(r.comparisonCount, 0);
  });

  test(
    'a delayed load must respect opt-out and deletion during startup',
    () async {
      final read = Completer<String?>();
      final r = TripReports(
        read: (key) =>
            key.contains('tripComparisons') ? read.future : Future.value(),
        write: (_, _) async => true,
        clock: () => DateTime.utc(1970, 1, 1),
      );
      r.setComparisons(false);
      r.clearComparisons();
      read.complete('{"enabled":true,"rows":[["123",0,1,true,1,100,110]]}');
      await r.ready;
      await r.settled;
      expect(r.comparisons, false);
      expect(r.comparisonCount, 0);
    },
  );

  test('an old free drive cannot consume the next manual baseline', () {
    final next = day.add(const Duration(days: 1));
    final r = TripReports.memory(clock: () => next);
    r.observe(day, accuracy: 3, kmh: 12);
    r.observe(at(8), accuracy: 3, kmh: 20);
    r.setManual(1670);
    r.start(next, route: route());
    expect(r.last!.elapsed, 8);
    expect(r.last!.arrived, isFalse);
    expect(r.current!.google, isNull);
    r.setManual(1670);
    expect(r.current!.google, 1670);
  });

  test(
    'parked GPS separates free drives without cutting a guided journey',
    () async {
      final r = TripReports.memory();
      await r.ready;
      r.observe(day, accuracy: 3, kmh: 12);
      for (int i = 1; i <= 901; i += 2) {
        r.observe(at(i), accuracy: 3, kmh: 0);
      }
      expect(r.current, isNull);
      expect(r.last!.elapsed, 1);
      expect(r.last!.extraStop, isFalse);
      expect(r.last!.motion.observedMs, 1000);
      r.observe(at(905), accuracy: 3, kmh: 12);
      expect(r.current!.free, isTrue);
      r.start(at(920), route: route());
      r.observe(at(920), accuracy: 3, kmh: 12);
      for (int i = 921; i <= 1821; i += 2) {
        r.observe(at(i), accuracy: 3, kmh: 0);
      }
      expect(r.current!.route, isNotNull);
      await r.settled;
      expect(r.tripCount, 2);
    },
  );

  test(
    'a parked replan is a new route, even with the same destination',
    () async {
      final r = TripReports.memory();
      await r.ready;
      final original = route(), replacement = route(10.03);
      r.start(day, route: original);
      r.setManual(200);
      r.setTraffic(TrafficLoad.heavy);
      r.start(at(12), route: replacement, reroute: true);
      expect(r.current!.route, same(replacement));
      expect(r.current!.plannedMeters, replacement.totalMeters);
      expect(r.current!.detour, isFalse);
      expect(r.current!.traffic, isNull);
      expect(r.current!.google, isNull);
      r.setManual(220);
      expect(r.current!.google, 220);
      r.clearComparisons();
      r.observe(
        at(15),
        accuracy: 3,
        live: false,
        progress: replacement.progress(const LatLng(53.497, 10.02)),
      );
      expect(r.current!.detour, isFalse);
      r.observe(at(85), kmh: 20, accuracy: 3, live: false);
      r.finish(at(100), arrived: true);
      await r.settled;
      expect(r.tripCount, 1);
      expect(r.last!.live, isFalse);
      expect(r.last!.sample, isTrue);
    },
  );

  test(
    'automatic traffic expires before departure without changing a manual choice',
    () {
      final r = TripReports.memory();
      final path = route();
      for (final (expiry, departure, manual) in [
        (31, 31, false),
        (480, 122, false),
        (25, 30, true),
      ]) {
        r.start(day, route: path);
        r.departureTraffic(
          RouteTraffic(
            at: day,
            route: path,
            start: 0,
            seconds: 160,
            reference: 100,
            expires: at(expiry),
          ),
        );
        expect(r.current!.automaticTraffic, TrafficLoad.heavy);
        if (manual) r.setTraffic(TrafficLoad.light);
        r.observe(at(departure), accuracy: 3, kmh: 20);
        expect(r.current!.automaticTraffic, isNull);
        expect(r.current!.traffic, manual ? TrafficLoad.light : null);
        r.finish(at(departure + 10));
      }
    },
  );

  test(
    'pace is displayed without selecting prior journeys by their outcome',
    () async {
      final r = TripReports.memory();
      await r.ready;
      final path = route();
      int start = 0;
      for (final seconds in [90, 160, 155]) {
        r.start(at(start), route: path);
        for (int i = 0; i <= seconds; i += 5) {
          r.observe(at(start + i), accuracy: 3, kmh: 25);
        }
        r.finish(at(start + seconds), arrived: true);
        await r.settled;
        start += seconds + 10;
      }
      expect(r.last!.trafficSource, TrafficSource.pace);
      final result = r.last!.comparison!;
      expect(result.matchedTraffic, isFalse);
      expect(result.count, 2);
      expect(result.median, 125);
      r.start(at(start), route: path);
      r.setTraffic(TrafficLoad.heavy);
      r.observe(at(start), accuracy: 3, kmh: 25);
      r.finish(at(start + 20), arrived: true);
      await r.settled;
      expect(r.last!.comparison!.matchedTraffic, isFalse);
      expect(r.last!.comparison!.count, 3);
    },
  );

  test(
    'deleting a rolled back trip clears only its own recovery record',
    () async {
      final data = <String, String>{};
      bool fail = false;
      TripReports open() => TripReports(
        read: (key) async => data[key],
        write: (key, value) async {
          if (fail) return false;
          data[key] = value;
          return true;
        },
      );
      final r = open();
      await r.ready;
      r.observe(day, accuracy: 3, kmh: 20);
      await r.settled;
      fail = true;
      r.finish(at(10));
      await r.settled;
      expect(r.last!.id, isNull);
      expect(r.failed, isTrue);
      final before = open();
      fail = false;
      final checkpoint = Map.of(data);
      await before.ready;
      expect(before.tripCount, 1);
      data
        ..clear()
        ..addAll(checkpoint);
      r.remove(r.last!);
      await r.settled;
      final reopened = open();
      await reopened.ready;
      expect(reopened.tripCount, 0);
      expect(r.last, isNull);
    },
  );

  test('stationary, simulated and bad fixes never start free reports', () {
    final r = TripReports.memory();
    r.observe(day, accuracy: 3);
    r.observe(day, kmh: 20, accuracy: 3, demo: true);
    r.observe(day, kmh: 20, accuracy: 22);
    r.observe(day, kmh: 20, accuracy: 3, fresh: false);
    expect(r.current, isNull);
    r.observe(day, kmh: 20, accuracy: 3);
    expect(r.current!.free, isTrue);
    r.finish(at(60));
    expect(r.last!.comparable, isFalse);
  });

  test(
    'one shot per lead despite refresh and stream changes, signed errors and green interval',
    () {
      final r = TripReports.memory();
      for (var i = 0; i < 20; i++) {
        final time = day.add(Duration(milliseconds: i * 500));
        r.observe(
          time,
          accuracy: 3,
          kmh: 20,
          approach: i.isEven ? lane : other,
          history: History([SignalEvent(at(-5), Phase.red)], time),
          phoneChange: at(15),
          arrival: at(26),
        );
      }
      r.observe(
        at(21),
        accuracy: 3,
        kmh: 20,
        approach: lane,
        history: h(21, [
          (-5, Phase.red),
          (20, Phase.prepare),
          (21, Phase.green),
        ]),
      );
      r.observe(
        at(30),
        accuracy: 3,
        kmh: 20,
        approach: lane,
        history: h(30, [
          (-5, Phase.red),
          (20, Phase.prepare),
          (21, Phase.green),
          (30, Phase.amber),
        ]),
      );
      r.finish(at(30));
      final trip = r.last!;
      expect(trip.greenHits, 1);
      expect(trip.outsideGreen, 0);
      expect(
        trip.checks.where((c) => c.target == Phase.green).map((c) => c.error),
        [6, 6],
      );
      final noForecast = trip.checks.singleWhere(
        (c) => c.target == Phase.amber,
      );
      expect(noForecast.estimate, isNull);
      expect(noForecast.actual, at(30));
    },
  );

  test('amber onset and Auto red countdown are scored separately', () {
    final r = TripReports.memory();
    final changes = <(int, Phase)>[
      for (final n in [-200, -140, -80]) ...[
        (n, Phase.green),
        (n + 30, Phase.amber),
        (n + 33, Phase.red),
        (n + 59, Phase.prepare),
      ],
      (-20, Phase.green),
    ];
    r.observe(
      day,
      accuracy: 3,
      kmh: 20,
      approach: lane,
      history: h(0, changes),
      phoneChange: at(10),
      auto: true,
      arrival: at(11),
    );
    r.observe(
      at(15),
      accuracy: 3,
      kmh: 20,
      approach: lane,
      phone: false,
      auto: false,
      history: h(15, [...changes, (11, Phase.amber), (14, Phase.red)]),
    );
    r.finish(at(15));
    final trip = r.last!;
    expect(trip.outsideGreen, 1);
    expect(trip.checks.map((c) => c.target), [Phase.amber, Phase.red]);
    expect(trip.checks.map((c) => c.error), [1, 1]);
  });

  test('bounded follow-up confirms a departed signal without timers', () async {
    int calls = 0;
    final r = TripReports.memory(
      followUp: (stream) async {
        expect(stream, 1);
        calls++;
        return h(5, [(0, Phase.red), (4, Phase.green)]);
      },
    );
    r.observe(
      day,
      kmh: 18,
      accuracy: 3,
      approach: lane,
      history: h(0, [(0, Phase.red)]),
      phoneChange: at(3),
    );
    for (var i = 1; i <= 38; i++) {
      r.observe(at(i), kmh: 18, accuracy: 3);
      await Future<void>.delayed(Duration.zero);
    }
    r.finish(at(40));
    expect(calls, 1);
    expect(r.last!.checks.single.error, 1);
  });

  test(
    'late confirmation after interrupt cannot repair a missing interval',
    () async {
      final deferred = Completer<History>();
      final r = TripReports.memory(followUp: (_) => deferred.future);
      r.observe(
        day,
        kmh: 18,
        accuracy: 3,
        approach: lane,
        history: h(0, [(0, Phase.red)]),
        phoneChange: at(3),
      );
      r.observe(at(1), kmh: 18, accuracy: 3);
      r.observe(at(5), kmh: 18, accuracy: 3);
      r.interrupt();
      deferred.complete(h(5, [(0, Phase.red), (4, Phase.green)]));
      await Future<void>.delayed(Duration.zero);
      r.finish(at(6));
      expect(r.last!.checks.single.actual, isNull);
    },
  );

  test(
    'arrival requires a sustained stationary fix at the correct route end',
    () {
      final r = TripReports.memory();
      final path = route();
      r.start(day, route: path);
      r.observe(
        day,
        accuracy: 3,
        kmh: 20,
        progress: path.progress(path.points.first),
        here: path.points.first,
      );
      final end = path.points.last;
      final progress = path.progress(end);
      for (final i in [1, 2, 3, 4, 5, 6, 7]) {
        r.observe(
          at(i),
          accuracy: 3,
          progress: progress,
          here: path.points.first,
        );
      }
      expect(r.last, isNull);
      for (int i = 8; i < 14; i++) {
        r.observe(at(i), accuracy: 3, progress: progress, here: end);
      }
      expect(r.last, isNull);
      r.observe(at(14), accuracy: 3, progress: progress, here: end);
      expect(r.last!.arrived, isTrue);
      expect(r.last!.elapsed, 8);
      expect(r.last!.baseline, 100);
    },
  );

  test(
    'manual baseline survives updates once, aborts and reroutes exclude comparisons',
    () {
      final r = TripReports.memory();
      r.start(day, route: route());
      r.setManual(800);
      r.observe(day, accuracy: 3, kmh: 25);
      r.googleBaseline(430);
      r.start(at(12), route: route(), reroute: true);
      r.finish(at(120), arrived: true);
      expect(r.last!.comparable, isFalse);
      expect(r.last!.google, 800);
      r.start(at(130));
      expect(r.current!.google, isNull);
      r.googleBaseline(460);
      r.googleBaseline(450);
      expect(r.current!.google, 460);
      r.observe(at(130), accuracy: 3, kmh: 25);
      r.finish(at(140));
      expect(r.last!.comparable, isFalse);
    },
  );

  test(
    'explicit opt-out and matched journals, no Google values or geometry',
    () async {
      final db = <String, String>{};
      TripReports create() => TripReports(
        clock: () => at(5000),
        read: (key) async => db[key],
        write: (key, value) async {
          db[key] = value;
          return true;
        },
      );
      final r = create();
      await r.ready;
      void drive(
        int t,
        int duration, {
        bool live = false,
        TrafficLoad traffic = TrafficLoad.normal,
        double via = 10,
      }) {
        r.start(at(t), route: route(via), googleSeconds: 1729.125, live: live);
        r.setTraffic(traffic);
        for (int i = 0; i < duration; i += 20) {
          r.observe(at(t + i), accuracy: 3, kmh: 20, live: live);
        }
        r.finish(at(t + duration), arrived: true);
      }

      expect(r.comparisons, isTrue);
      r.setComparisons(false);
      drive(0, 140);
      await r.settled;
      expect((await r.history()), isEmpty);
      r.setComparisons(true);
      drive(150, 80, traffic: TrafficLoad.heavy);
      drive(240, 75, via: 10.01);
      drive(330, 120);
      drive(480, 130);
      drive(630, 110);
      drive(780, 100, live: true);
      await r.settled;
      expect(r.last!.comparison?.count, 3);
      expect(r.last!.comparison?.median, 120);
      expect(r.etaRange(route(), day), isNotNull);
      expect(r.etaRange(route(), day.add(const Duration(days: 5))), isNull);
      await r.settled;
      expect(db.values.join(), isNot(contains('1729.125')));
      expect(db.values.join().toLowerCase(), isNot(contains('google')));
      expect(db.values.join(), isNot(contains('53.505')));
      final loaded = create();
      await loaded.ready;
      expect(loaded.comparisonCount, 6);
      loaded.clearComparisons();
      await loaded.settled;
      final fresh = create();
      await fresh.ready;
      expect(fresh.comparisonCount, 0);
    },
  );

  testWidgets(
    'reports omit empty forecast sections and retain the privacy notice in both themes',
    (tester) async {
      final r = TripReports.memory(clock: () => at(20));
      await r.ready;
      r.observe(day, accuracy: 3, kmh: 12);
      r.observe(at(20), accuracy: 3);
      r.finish(at(20), arrived: true);
      final page = ReportsPage(r);
      for (final mode in [Brightness.light, Brightness.dark]) {
        final theme = driveTheme(mode);
        await tester.pumpWidget(MaterialApp(theme: theme, home: page));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.text('20 s')).style?.color,
          theme.colorScheme.primary,
        );
        expect(find.textContaining('180 Tage'), findsNothing);
        expect(
          find.textContaining('Ohne Zeit- oder Mengenlimit'),
          findsOneWidget,
        );
        expect(r.comparisons, isTrue);
        final privacy = find.text('Speicherung & Löschen');
        expect(
          tester.getSemantics(privacy).rect.height,
          lessThanOrEqualTo(
            tester
                    .getRect(
                      find.widgetWithText(
                        ExpansionTile,
                        'Speicherung & Löschen',
                      ),
                    )
                    .height +
                1,
          ),
        );
        await tester.tap(privacy);
        await tester.pumpAndSettle();
        expect(find.textContaining('Keine GPS-Spur'), findsOneWidget);
        await tester.ensureVisible(find.text('20 s'));
        await tester.tap(find.text('20 s'));
        await tester.pumpAndSettle();
        expect(find.text('Fahrtdetails'), findsOneWidget);
        expect(find.text('Ampelprognosen'), findsNothing);
        await tester.scrollUntilVisible(find.text('Diese Fahrt löschen'), 240);
        expect(find.text('Diese Fahrt löschen'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets(
    'large text keeps summary, detail and retention controls accessible',
    (tester) async {
      final r = TripReports.memory(clock: () => at(20));
      await r.ready;
      r.start(day, route: route(), googleSeconds: 30, baselineSeconds: 25);
      r.observe(day, accuracy: 3, kmh: 12);
      r.current!.checks.addAll([
        SignalCheck('Am Hafen', Phase.green, 0, at(2), at(4)),
        SignalCheck('Baumwall', Phase.red, 1, at(10), at(18)),
      ]);
      r.observe(at(20), accuracy: 3);
      r.finish(at(20), arrived: true);
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(theme: driveTheme(), home: ReportsPage(r)),
      );
      await tester.pumpAndSettle();
      final line = find.text('20 s');
      await tester.scrollUntilVisible(line, 180);
      await tester.pumpAndSettle();
      await tester.tap(line);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('1 von 2'), 200);
      expect(find.text('1 von 2'), findsOneWidget);
      expect(find.text('5,0 s'), findsOneWidget);
      expect(find.textContaining('Baumwall'), findsNothing);
      final details = find.text('Prognosen im Detail');
      await tester.scrollUntilVisible(details, 180);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(details).rect.height,
        lessThanOrEqualTo(
          tester
                  .getRect(
                    find.widgetWithText(ExpansionTile, 'Prognosen im Detail'),
                  )
                  .height +
              1,
        ),
      );
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.textContaining('Baumwall'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Google Maps'), 230);
      expect(find.text('Google Maps'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final storage = find.text('Fahrzeiten lokal speichern');
      await tester.scrollUntilVisible(storage, -180);
      await tester.pumpAndSettle();
      expect(r.comparisons, isTrue);
      await tester.tap(storage);
      await tester.pumpAndSettle();
      expect(r.comparisons, isFalse);
      expect(find.text('Verkehr bei Abfahrt'), findsNothing);
      expect(find.text('Google-Fahrzeit eintragen'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a free drive ends without a manual entry on a small phone', (
    tester,
  ) async {
    final r = TripReports.memory();
    tester.view.physicalSize = const Size(300, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ReportsPage(r)));
    await tester.pumpAndSettle();
    expect(find.text('Google-Fahrzeit eintragen'), findsNothing);
    final finish = DateTime.now();
    for (int elapsed = 1500; elapsed >= 0; elapsed -= 10) {
      r.observe(
        finish.subtract(Duration(seconds: elapsed)),
        kmh: 12,
        accuracy: 3,
      );
    }
    await tester.pumpAndSettle();
    final end = find.text('Rückblick abschließen');
    await tester.ensureVisible(end);
    await tester.tap(end);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ankunft bestätigen'));
    await tester.pumpAndSettle();
    expect(r.last!.arrived, isTrue);
    expect(r.last!.google, isNull);
    expect(r.last!.motion.meters, closeTo(5000, .1));
    expect(r.tripCount, 1);
    expect(find.textContaining('Freie Fahrt'), findsOneWidget);
  });

  test(
    'all dates and pages migrate once, survive a restart and honor opt-out',
    () async {
      final db = <String, String>{
        'tripComparisons.v1': jsonEncode({
          'enabled': false,
          'rows': [
            for (int i = 0; i < 303; i++)
              ['a1', 14000 + i, 4, false, 1, 120 + i, 110],
          ],
        }),
      };
      Future<TripReports> open() async {
        final r = TripReports(
          read: (k) async => db[k],
          write: (k, v) async {
            db[k] = v;
            return true;
          },
        );
        await r.ready;
        return r;
      }

      final r = await open();
      expect(r.comparisons, isFalse);
      expect(r.tripCount, 303);
      r.observe(day, accuracy: 3, kmh: 12);
      r.finish(at(60));
      await r.settled;
      expect(r.tripCount, 303);
      r.setComparisons(true);
      for (int i = 0; i < 8; i++) {
        r.observe(at(i * 120), accuracy: 3, kmh: 12);
        r.finish(at(i * 120 + 15));
      }
      await r.settled;
      r.dispose();
      final restored = await open();
      expect(restored.comparisons, isTrue);
      expect(restored.tripCount, 311);
      final all = <TripReport>[];
      while (true) {
        final items = await restored.history(
          before: all.isEmpty ? null : all.last.id,
        );
        if (items.isEmpty) break;
        all.addAll(items);
      }
      expect(all.length, 311);
      expect(all.map((e) => e.id).toSet().length, 311);
      expect(all.first.free, isTrue);
      expect(all.first.elapsed, 15);
      expect(all.last.legacy, isTrue);
      expect(all.last.elapsed, 120);
      expect(all.last.traffic, TrafficLoad.normal);
      expect(all.last.departure!.year, lessThan(2010));
      restored.rename(all.first, ' Heimweg ');
      await restored.settled;
      expect((await (await open()).history()).first.title, 'Heimweg');
      expect((await (await open()).history())[1].title, isNull);
      restored.remove(all.last);
      await restored.settled;
      final after = await open();
      expect(after.tripCount, 310);
      expect(after.comparisonCount, 302);
      after.clearComparisons();
      await after.settled;
      expect((await open()).tripCount, 0);
    },
  );

  test(
    'observations give the first trip speed, stops, coverage and forecast quality',
    () async {
      final db = <String, String>{};
      TripReports open() => TripReports(
        read: (k) async => db[k],
        write: (k, v) async {
          db[k] = v;
          return true;
        },
      );
      final r = open();
      await r.ready;
      r.start(day, route: route(), googleSeconds: 1739);
      for (int i = 0; i <= 20; i++) {
        r.observe(at(i), kmh: i >= 7 && i <= 13 ? 0 : 36, accuracy: 5);
        r.observe(at(i), fix: at(i), kmh: 112, accuracy: 5);
      }
      r.current!.checks.addAll([
        SignalCheck('Privater Ort', Phase.green, 0, at(5), at(7)),
        SignalCheck('Hafen', Phase.red, 0, at(7), at(12)),
        SignalCheck('Test', Phase.red, 0, null, at(15)),
      ]);
      r.current!.greenHits = 1;
      r.observe(at(52), accuracy: 5, kmh: 54);
      r.finish(at(52), arrived: true);
      await r.settled;
      expect(r.last!.comparison, isNull);
      expect(r.comparisonCount, 0);
      expect(r.tripCount, 1);
      expect(db.values.join(), isNot(contains('Privater Ort')));
      expect(db.values.join(), isNot(contains('1739')));
      final loaded = open();
      await loaded.ready;
      final trip = (await loaded.history()).single;
      expect(trip.elapsed, 52);
      expect(trip.interrupted, isTrue);
      expect(trip.motion.fixes, 22);
      expect(trip.motion.gaps, 1);
      expect(trip.motion.observedMs, 20000);
      expect(trip.motion.stops, 1);
      expect(trip.motion.stoppedMs, 6000);
      expect(trip.motion.longestStopMs, 6000);
      expect(trip.motion.meters, closeTo(130, .01));
      expect(trip.motion.peak, 54);
      expect(trip.motion.meanKmh, closeTo(23.4, .001));
      expect(trip.stats.correct, 1);
      expect(trip.stats.paired, 2);
      expect(trip.stats.noForecast, 1);
      expect(trip.stats.totalError, 7);
      expect(trip.stats.green, 1);
      expect(trip.google, isNull);
      expect(trip.baseline, 100);
    },
  );

  test(
    'first and second comparison with no traffic or no hints-off drives',
    () async {
      final r = TripReports.memory();
      await r.ready;
      for (int k = 0; k < 4; k++) {
        final t = k * 180;
        r.start(at(t), route: route());
        for (int i = 0; i <= 120; i += 15) {
          r.observe(at(t + i), accuracy: 3, kmh: 28);
        }
        r.finish(at(t + 120), arrived: true);
        await r.settled;
        expect(r.last!.traffic, isNull);
        expect(r.last!.comparison?.count, k == 0 ? null : k);
        if (k > 0) {
          expect(r.last!.comparison!.withoutHints, isFalse);
          expect(r.last!.comparison!.matchedTraffic, isFalse);
          expect(r.last!.comparison!.median, 120);
        }
      }
      final trips = await r.history();
      expect(r.compareWithPast(trips.last), isNull);
      expect(r.compareWithPast(trips[2])!.count, 1);
      expect(r.compareWithPast(trips.first)!.count, 3);
    },
  );

  test(
    'traffic is scoped to the chosen line with voluntary override and a pace fallback',
    () async {
      final r = TripReports.memory();
      await r.ready;
      final path = route();
      RouteTraffic data(DriveRoute road, double elapsed) => RouteTraffic(
        route: road,
        at: day,
        start: 0,
        seconds: elapsed,
        reference: 100,
        sections: [RoadSection(0, road.totalMeters, 0)],
        source: 'Stadt',
      );
      r.start(day, route: path);
      r.departureTraffic(data(route(10.03), 153));
      expect(r.current!.traffic, isNull);
      r.departureTraffic(data(path, 139));
      expect(r.current!.traffic, TrafficLoad.heavy);
      expect(r.current!.trafficSource, TrafficSource.city);
      r.setTraffic(TrafficLoad.light);
      r.departureTraffic(data(path, 118));
      expect(r.current!.traffic, TrafficLoad.light);
      r.setTraffic(null);
      expect(r.current!.traffic, TrafficLoad.normal);
      r.observe(day, kmh: 30, accuracy: 3);
      r.setTraffic(TrafficLoad.light);
      expect(r.current!.traffic, TrafficLoad.normal);
      r.finish(at(15));
      r.start(at(30), route: path);
      expect(r.current!.traffic, isNull);
      for (int i = 30; i <= 160; i += 5) {
        r.observe(at(i), kmh: 30, accuracy: 3);
      }
      r.finish(at(160), arrived: true);
      expect(r.last!.traffic, TrafficLoad.heavy);
      expect(r.last!.trafficSource, TrafficSource.pace);
      await r.settled;
      expect(r.tripCount, 2);
    },
  );

  test(
    'interrupted trip recovers once, never resurrects after clear or opt-out',
    () async {
      final db = <String, String>{};
      Future<TripReports> open() async {
        final r = TripReports(
          read: (k) async => db[k],
          write: (k, v) async {
            db[k] = v;
            return true;
          },
        );
        await r.ready;
        return r;
      }

      final r = await open();
      r.observe(day, kmh: 15, accuracy: 5);
      r.observe(at(31), kmh: 12, accuracy: 5);
      r.checkpoint(force: true);
      await r.settled;
      final second = await open();
      final previous = (await second.history()).single;
      expect(previous.recovered, isTrue);
      expect(previous.elapsed, 31);
      expect(previous.comparable, isFalse);
      expect((await open()).tripCount, 1);
      second.observe(at(60), kmh: 20, accuracy: 3);
      await second.settled;
      second.setComparisons(false);
      second.finish(at(70));
      await second.settled;
      final stopped = await open();
      expect(stopped.comparisons, isFalse);
      expect(stopped.tripCount, 1);
      stopped.setComparisons(true);
      stopped.observe(at(100), kmh: 22, accuracy: 3);
      await stopped.settled;
      stopped.clearComparisons();
      stopped.finish(at(130));
      await stopped.settled;
      expect((await open()).tripCount, 0);
    },
  );
  testWidgets(
    'more than two pages of history can be browsed, opened and deleted',
    (tester) async {
      final r = TripReports.memory(clock: () => at(5000));
      await r.ready;
      for (int i = 0; i < 88; i++) {
        r.observe(at(100 * i), kmh: 12, accuracy: 4);
        r.finish(at(100 * i + (i == 0 ? 37 : 11)));
      }
      await r.settled;
      await tester.pumpWidget(
        MaterialApp(theme: driveTheme(), home: ReportsPage(r)),
      );
      await tester.pumpAndSettle();
      expect(find.text('88 Fahrten'), findsOneWidget);
      final target = find.text('37 s');
      await tester.scrollUntilVisible(target, 430, maxScrolls: 60);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.text('Fahrtdetails'), findsOneWidget);
      await tester.tap(find.byTooltip('Fahrt benennen'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Zum Hafen');
      await tester.tap(find.text('Speichern'));
      await tester.pumpAndSettle();
      expect(find.text('Zum Hafen'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('Zum Hafen'), findsOneWidget);
      await tester.tap(target);
      await tester.pumpAndSettle();
      final deletion = find.text('Diese Fahrt löschen');
      await tester.scrollUntilVisible(deletion, 260);
      await tester.pumpAndSettle();
      await tester.tap(deletion);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(r.tripCount, 87);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'late restoration does not record an opted-out trip or delay preview',
    () async {
      final pending = Completer<String?>();
      final values = <String, String>{};
      final r = TripReports(
        read: (key) async =>
            key == 'tripComparisons.v1' ? pending.future : null,
        write: (k, v) async {
          values[k] = v;
          return true;
        },
      );
      r.observe(day, kmh: 22, accuracy: 7);
      r.finish(at(6));
      expect(r.last!.elapsed, 6);
      pending.complete('{"enabled":false,"rows":[]}');
      await r.settled;
      expect(r.comparisons, isFalse);
      expect((await r.history()), isEmpty);
      expect(values.values.join(), isNot(contains('start')));
    },
  );

  test(
    'no arrival wait or repeated GPS fix inflates the speed profile',
    () async {
      final r = TripReports.memory();
      final road = route();
      r.start(day, route: road);
      r.observe(
        day,
        kmh: 7,
        accuracy: 3,
        progress: road.progress(road.points.first),
        here: road.points.first,
      );
      for (int i = 1; i <= 7; i++) {
        r.observe(
          at(i),
          accuracy: 3,
          progress: road.progress(road.points.last),
          here: road.points.last,
        );
      }
      await r.settled;
      expect(r.last!.elapsed, 1);
      expect(r.last!.motion.observedMs, 1000);
      expect(r.last!.motion.stops, 0);
      expect(r.tripCount, 1);
    },
  );
}
