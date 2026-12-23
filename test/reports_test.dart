import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/reports_page.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/signals.dart';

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
    expect(r.last!.elapsed, 8);
    expect(r.last!.arrived, isFalse);
    r.start(next, route: route());
    expect(r.current!.google, 1670);
  });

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
      r.setManual(800);
      r.start(day, route: route());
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
    'only opt-in matched journals count and are erasable without retaining Google values or geometry',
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
        r.setTraffic(traffic);
        r.start(at(t), route: route(via), googleSeconds: 1729, live: live);
        for (int i = 0; i < duration; i += 20) {
          r.observe(at(t + i), accuracy: 3, kmh: 20, live: live);
        }
        r.finish(at(t + duration), arrived: true);
      }

      drive(0, 140);
      expect(db, isEmpty);
      r.setComparisons(true);
      drive(150, 80, traffic: TrafficLoad.heavy);
      drive(240, 75, via: 10.01);
      drive(330, 120);
      drive(480, 130);
      drive(630, 110);
      drive(780, 100, live: true);
      expect(r.last!.comparison?.count, 3);
      expect(r.last!.comparison?.median, 120);
      expect(r.etaRange(route(), day), isNotNull);
      expect(r.etaRange(route(), day.add(const Duration(days: 5))), isNull);
      await r.settled;
      expect(db.values.join(), isNot(contains('1729')));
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
        expect(find.text('Ampelprognosen'), findsNothing);
        expect(find.text('Rückblick verwerfen'), findsOneWidget);
        expect(find.textContaining('Arbeitsspeicher'), findsOneWidget);
        expect(find.textContaining('180 Tage'), findsOneWidget);
        expect(r.comparisons, isFalse);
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
      expect(find.text('Google Maps'), findsOneWidget);
      expect(find.text('1 von 2'), findsOneWidget);
      expect(find.text('5,0 s'), findsOneWidget);
      expect(find.textContaining('Baumwall'), findsNothing);
      final details = find.text('Prognosen im Detail');
      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.textContaining('Baumwall'), findsOneWidget);
      final storage = find.text('Fahrtzeiten lokal speichern');
      await tester.scrollUntilVisible(storage, 180);
      await tester.pumpAndSettle();
      expect(r.comparisons, isFalse);
      expect(find.textContaining('180 Tage'), findsOneWidget);
      await tester.tap(storage);
      await tester.pumpAndSettle();
      expect(r.comparisons, isTrue);
      expect(find.text('Verkehr bei Abfahrt'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a pending manual estimate cannot be added after departure', (
    tester,
  ) async {
    final r = TripReports.memory(clock: () => at(5));
    await r.ready;
    r.start(day, route: route());
    await tester.pumpWidget(MaterialApp(home: ReportsPage(r)));
    final tile = find.widgetWithText(ListTile, 'Google-Fahrzeit eintragen');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '28');
    r.observe(at(5), accuracy: 3, kmh: 12);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(r.current!.departure, at(5));
    expect(r.current!.google, isNull);
    expect(tester.widget<ListTile>(tile).enabled, isFalse);
    expect(find.text('Nur vor der Abfahrt änderbar'), findsOneWidget);
  });

  testWidgets('manual time and free drive end work on a small phone', (
    tester,
  ) async {
    final r = TripReports.memory();
    tester.view.physicalSize = const Size(300, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: ReportsPage(r)));
    final button = find.text('Google-Fahrzeit eintragen');
    await tester.scrollUntilVisible(button, 150);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '28');
    await tester.tap(find.text('Übernehmen'));
    await tester.pumpAndSettle();
    expect(r.manualSeconds, 1680);
    // A real comparison needs continuous fixes up to the confirmation.
    final finish = DateTime.now();
    for (int elapsed = 1500; elapsed >= 0; elapsed -= 20) {
      r.observe(
        finish.subtract(Duration(seconds: elapsed)),
        kmh: 12,
        accuracy: 3,
      );
    }
    await tester.pumpAndSettle();
    final end = find.text('Rückblick abschließen');
    await tester.scrollUntilVisible(end, -150);
    await tester.pumpAndSettle();
    await tester.tap(end);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ankunft bestätigen'));
    await tester.pumpAndSettle();
    expect(r.last!.arrived, isTrue);
    expect(r.last!.google, 1680);
    await tester.scrollUntilVisible(find.text('Google Maps'), -100);
    await tester.pumpAndSettle();
    expect(find.text('Google Maps'), findsOneWidget);
  });
}
