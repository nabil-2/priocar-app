import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/forecast.dart';
import 'package:priobike/drive/auto_panel.dart';
import 'package:priobike/drive/phone_estimate.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/reports_page.dart';
import 'package:priobike/drive/signals.dart';

final catalog = LaneCatalog.fromJson({
  'names': {'1': 'Synthetic Avenue', '2': 'Another Avenue'},
  'lanes': [
    for (final n in [1, 2, 3, 4])
      [
        n,
        n == 4 ? '2' : '1',
        '$n',
        '1',
        n == 3 ? '3' : '2',
        'A',
        10,
        53.51,
        10,
        53.50,
        10,
        53.52,
        10,
        53.53,
      ],
  ],
});
final lane = catalog.lanes.first;
DateTime day(int n) =>
    DateTime(2026, 1, 5, 8, 15).add(Duration(days: n + n ~/ 5 * 2)).toUtc();
History cycle(DateTime now, {bool green = false, int period = 70}) {
  final anchor = green ? -10 : -50;
  SignalEvent mark(int n, Phase phase) =>
      SignalEvent(now.add(Duration(seconds: n)), phase);
  return History([
    for (int i = 3; i >= 1; i--) ...[
      mark(anchor - i * period, Phase.green),
      mark(anchor - i * period + 30, Phase.amber),
      mark(anchor - i * period + 33, Phase.red),
      mark(anchor - (i - 1) * period - 1, Phase.prepare),
    ],
    mark(anchor, Phase.green),
    if (!green) ...[
      mark(anchor + 30, Phase.amber),
      mark(anchor + 33, Phase.red),
    ],
  ], now);
}

void observe(
  TripReports r,
  int n,
  int error, {
  bool green = false,
  Lane? movement,
  bool demo = false,
  bool gap = false,
  int period = 70,
  bool hidden = false,
}) {
  final now = day(n);
  final h = cycle(now, green: green, period: period);
  final estimate = forecast(h, now)!.transition!;
  final truth = estimate.add(Duration(seconds: error));
  for (int tick = 0; tick < 6; tick++) {
    final t = now.add(Duration(milliseconds: 500 * tick));
    r.observe(
      t,
      approach: Approach(
        movement ?? (tick.isEven ? lane : catalog.lanes[1]),
        85,
      ),
      kmh: 20,
      accuracy: 3,
      history: h,
      demo: demo,
      phone: !hidden,
    );
  }
  r.observe(
    truth,
    approach: Approach(movement ?? lane, 40),
    kmh: 20,
    accuracy: 3,
    demo: demo,
    history: History([
      ...h.events,
      if (gap)
        SignalEvent(truth.subtract(const Duration(seconds: 1)), Phase.dark),
      SignalEvent(truth, green ? Phase.amber : Phase.green),
    ], truth),
  );
  r.finish(truth);
}

class _Storage {
  final records = <String, String>{};

  Future<TripReports> open(int n) async {
    final reports = TripReports(
      clock: () => day(n),
      read: (key) async => records[key],
      write: (key, value) async {
        records[key] = value;
        return true;
      },
    );
    await reports.ready;
    return reports;
  }
}

void main() {
  test(
    'a new lead follows the actual movement sharing a signal group',
    () async {
      final storage = _Storage();
      final r = await storage.open(1);
      addTearDown(r.dispose);
      final t = day(0);
      final events = cycle(t).events;
      for (final (second, movement) in [
        (0, lane),
        (12, catalog.lanes[2]),
        (20, catalog.lanes[2]),
      ]) {
        final at = t.add(Duration(seconds: second));
        r.observe(
          at,
          kmh: 20,
          accuracy: 3,
          approach: Approach(movement, 80),
          history: History([
            ...events,
            if (second == 20) SignalEvent(at, Phase.green),
          ], at),
        );
      }
      await r.settled;
      final rows =
          (jsonDecode(storage.records['junctionLearning.v1']!)['rows'] as List)
              .cast<List>();
      expect(rows.map((row) => (row[3], row[6])), [('2', 1), ('3', 0)]);
    },
  );

  test(
    'display-only indicator ties cannot train a personal correction',
    () async {
      final t = day(1);
      final r = TripReports.memory(clock: () => t);
      addTearDown(r.dispose);
      await r.ready;
      final events = cycle(t).events;
      for (final second in [0, 20]) {
        final at = t.add(Duration(seconds: second));
        r.observe(
          at,
          kmh: 20,
          accuracy: 3,
          approach: Approach(lane, 80, usesIndicator: true),
          history: History([
            ...events,
            if (second == 20) SignalEvent(at, Phase.green),
          ], at),
        );
      }
      expect(r.learning.junctions, isEmpty);
    },
  );

  test(
    'validated shifts narrow phone and car windows and keep amber distinct from red',
    () async {
      final t = day(9);
      final red = cycle(t);
      final green = cycle(t, green: true);
      final reports = TripReports.memory(clock: () => t);
      await reports.ready;
      reports.learning.setEnabled(true);
      for (int i = 0; i < 9; i++) {
        observe(reports, i, 4);
        observe(reports, i, -4, green: true);
      }
      final later = reports.correction(lane, red, t);
      final earlier = reports.correction(lane, green, t);
      expect(later, const Duration(seconds: 4));
      expect(earlier, const Duration(seconds: -4));
      final r = forecast(red, t, correction: later)!;
      final g = forecast(green, t, correction: earlier)!;
      expect(r.transition, t.add(const Duration(seconds: 24)));
      expect(g.transition, t.add(const Duration(seconds: 16)));
      expect(r.window!.begin, forecast(red, t)!.window!.begin.add(later!));
      expect(r.window!.end, forecast(red, t)!.window!.end);
      expect(g.window!.begin, forecast(green, t)!.window!.begin);
      expect(g.window!.end, forecast(green, t)!.window!.end.add(earlier!));
      expect(
        forecast(red, t, correction: earlier)!.transition,
        forecast(red, t)!.transition,
      );
      expect(
        forecast(green, t, correction: later)!.transition,
        forecast(green, t)!.transition,
      );
      expect(
        forecast(red, t.add(const Duration(seconds: 10)), correction: later),
        isNull,
      );
      final phone = estimateForPhone(
        history: red,
        now: t,
        meters: 180,
        accuracy: 3,
        kmh: 30,
        cap: 30,
        freshFix: true,
        band: null,
        unavailable: '',
        correction: later,
      );
      expect(phone.uncertain, true);
      expect(phone.transition, r.transition);
      Map<String, Object> car(History h, Duration? shift) => autoPanel(
        h,
        t,
        meters: 100,
        accuracy: 3,
        kmh: 30,
        cap: 30,
        freshFix: true,
        correction: shift,
      );
      expect(car(red, later)['seconds'], 24);
      expect(car(green, earlier)['seconds'], car(green, null)['seconds']);
      expect(
        car(green, earlier)['kmh'] as int,
        greaterThan(car(green, null)['kmh'] as int),
      );
      expect(car(green, earlier)['uncertain'], isTrue);
    },
  );

  test(
    'learning defaults on, respects opt-out and requires real confirmed GPS',
    () async {
      final r = TripReports.memory(clock: () => day(9));
      await r.ready;
      expect(r.learning.enabled, isTrue);
      r.learning.setEnabled(false);
      observe(r, 0, 4);
      expect(r.learning.junctions, isEmpty);
      r.learning.setEnabled(true);
      observe(r, 1, 4, demo: true);
      observe(r, 2, 4, gap: true);
      expect(r.learning.junctions, isEmpty);
      observe(r, 3, 4, hidden: true);
      observe(r, 3, 4);
      final s = r.learning.junctions.single;
      expect(s.visits, 1);
      expect(s.measured, 1);
      expect(s.tested, 0);
      expect(r.correction(lane, cycle(day(4)), day(4)), isNull);
    },
  );

  test(
    'independent correction still needs validation, no spill across movements or stale data',
    () async {
      final r = TripReports.memory(clock: () => day(10));
      await r.ready;
      r.learning.setEnabled(true);
      for (int i = 0; i < 8; i++) {
        expect(r.correction(lane, cycle(day(i)), day(i)), isNull);
        observe(r, i, 4);
      }
      final now = day(8), h = cycle(day(8));
      final summary = r.learning.junctions.single;
      expect(summary.visits, 8);
      expect(summary.tested, 7);
      expect(summary.before, 4);
      expect(summary.after, closeTo(17.5 / 7, .001));
      expect(r.correction(lane, h, now), const Duration(seconds: 4));
      expect(r.correction(catalog.lanes[2], h, now), isNull);
      expect(r.correction(catalog.lanes[3], h, now), isNull);
      expect(
        r.correction(lane, h, now.add(const Duration(seconds: 9))),
        isNull,
      );
      expect(r.correction(lane, cycle(now, period: 90), now), isNull);
      final evening = now.add(const Duration(hours: 12));
      expect(r.correction(lane, cycle(evening), evening), isNull);
      final weekend = DateTime(2026, 1, 24, 8, 15).toUtc();
      expect(r.correction(lane, cycle(weekend), weekend), isNull);
      final later = now.add(const Duration(days: 364));
      expect(
        r.correction(lane, cycle(later), later),
        const Duration(seconds: 4),
      );
      observe(r, 8, -2);
      expect(r.correction(lane, cycle(day(9)), day(9)), isNull);
      observe(r, 9, -2);
      expect(r.correction(lane, cycle(day(10)), day(10)), isNull);
      expect(r.learning.junctions.single.visits, 10);
    },
  );

  test('adjustments never promise earlier green or later amber', () async {
    for (final green in [false, true]) {
      final r = TripReports.memory(clock: () => day(12));
      await r.ready;
      r.learning.setEnabled(true);
      for (int i = 0; i < 9; i++) {
        observe(r, i, green ? 3 : -3, green: green);
      }
      expect(r.correction(lane, cycle(day(9), green: green), day(9)), isNull);
    }
    final r = TripReports.memory(clock: () => day(10));
    await r.ready;
    r.learning.setEnabled(true);
    for (int i = 0; i < 9; i++) {
      observe(r, i, -4, green: true);
    }
    final t = day(9);
    expect(
      r.correction(lane, cycle(t, green: true), t),
      const Duration(seconds: -4),
    );
  });

  test(
    'large scatter signals uncertainty without applying a correction',
    () async {
      final r = TripReports.memory(clock: () => day(10));
      await r.ready;
      r.learning.setEnabled(true);
      for (int i = 0; i < 8; i++) {
        observe(r, i, i.isEven ? -5 : 5);
      }
      final t = day(8);
      expect(r.unstable(lane, cycle(t), t), isTrue);
      expect(r.correction(lane, cycle(t), t), isNull);
    },
  );

  test('slowing near the line on red does not count as a pass', () async {
    final r = TripReports.memory(clock: () => day(6));
    await r.ready;
    r.learning.setEnabled(true);
    for (int n = 0; n < 4; n++) {
      final t = day(n);
      for (int i = 0; i <= 6; i++) {
        final now = t.add(Duration(seconds: i));
        r.observe(
          now,
          accuracy: 3,
          kmh: i <= 3 ? 9 : 0,
          approach: Approach(lane, i < 3 ? 40 : 10),
          history: History([SignalEvent(t, Phase.red)], now),
        );
      }
      r.finish(t.add(const Duration(seconds: 7)));
    }
    expect(r.stopProbability(lane, day(4)), isNull);
  });
  void pass(TripReports r, int n, {required bool stopped}) {
    final t = day(n);
    for (int second = 0; second <= 6; second++) {
      final time = t.add(Duration(seconds: second));
      final h = History([
        SignalEvent(t, stopped ? Phase.red : Phase.green),
        if (stopped && second >= 4)
          SignalEvent(t.add(const Duration(seconds: 4)), Phase.green),
      ], time);
      r.observe(
        time,
        accuracy: 3,
        kmh: stopped && second >= 2 && second < 6 ? 0 : 20,
        approach: Approach(lane, second == 6 ? 9 : 50),
        history: h,
      );
    }
    r.finish(t.add(const Duration(seconds: 7)));
  }

  test(
    'stop probability includes no-stop trips, restart delay stays separate',
    () async {
      final r = TripReports.memory(clock: () => day(6));
      await r.ready;
      r.learning.setEnabled(true);
      for (int n = 0; n < 4; n++) {
        pass(r, n, stopped: n.isEven);
      }
      // Each four-second stop is one day older than its paired free pass.
      // With a 30-day half-life, the weighted share is 1 / (1 + 2^(1/30)).
      const share = .4942240304450829;
      expect(r.stopProbability(lane, day(4)), closeTo(share, 1e-8));
      expect(r.usualWait(lane, day(4)), closeTo(4 * share, 1e-8));
      expect(r.learning.junctions.single.restart, 2);
      r.learning.setEnabled(false);
      expect(r.stopProbability(lane, day(4)), isNull);
      expect(r.usualWait(lane, day(4)), isNull);
    },
  );

  test(
    'only new observations change stop estimates, lifetime counts stay raw',
    () async {
      final r = TripReports.memory(clock: () => day(261));
      await r.ready;
      r.learning.setEnabled(true);
      for (int n = 0; n < 4; n++) {
        pass(r, n, stopped: n.isEven);
      }
      final probability = r.stopProbability(lane, day(4))!;
      final wait = r.usualWait(lane, day(4))!;
      expect(r.stopProbability(lane, day(260)), closeTo(probability, 1e-10));
      expect(r.usualWait(lane, day(260)), closeTo(wait, 1e-10));

      pass(r, 260, stopped: true);
      expect(r.stopProbability(lane, day(260)), greaterThan(.99));
      expect(r.usualWait(lane, day(260)), greaterThan(3.96));
      final summary = r.learning.junctions.single;
      expect(summary.passed, 5);
      expect(summary.stops, 3);
      expect(summary.restart, 2);
    },
  );

  test(
    'local samples omit names and geometry and persist until individually or fully deleted',
    () async {
      final storage = _Storage();
      final r = await storage.open(10);
      r.learning.setEnabled(true);
      for (var i = 0; i < 8; i++) {
        observe(r, i, 4);
      }
      observe(r, 8, 4, movement: catalog.lanes.last);
      r.learning.setEnabled(false);
      await r.settled;
      final saved = storage.records['junctionLearning.v1']!;
      expect(saved, isNot(contains('Avenue')));
      expect(saved, isNot(contains('53.51')));
      expect(saved, isNot(contains('08:15')));
      final loaded = await storage.open(260);
      final now = day(260);
      expect(loaded.learning.enabled, isFalse);
      expect(loaded.learning.junctions, hasLength(2));
      expect(loaded.learning.junctions.first.visits, 8);
      expect(loaded.correction(lane, cycle(now), now), isNull);
      loaded.learning.setEnabled(true);
      expect(
        loaded.correction(lane, cycle(now), now),
        const Duration(seconds: 4),
      );
      loaded.learning.clear('1');
      expect(loaded.correction(lane, cycle(now), now), isNull);
      await loaded.settled;
      final after = await storage.open(520);
      expect(after.learning.junctions.single.id, '2');
      after.learning.clear();
      await after.settled;
      final empty = await storage.open(520);
      expect(empty.learning.junctions, isEmpty);
    },
  );

  test(
    'a changed cycle retains earlier measurements without reusing their validation',
    () async {
      final storage = _Storage();
      final r = await storage.open(9);
      r.learning.setEnabled(true);
      for (var i = 0; i < 8; i++) {
        observe(r, i, 4);
      }
      // Both cycles predict the switch in the same 10–30 second bucket.
      observe(r, 8, 4, period: 78);
      await r.settled;
      final loaded = await storage.open(9);
      final now = day(9);
      expect(loaded.learning.junctions.single.measured, 9);
      expect(loaded.correction(lane, cycle(now, period: 78), now), isNull);
    },
  );

  test(
    'one movement retains more than 18 days across a year-long gap',
    () async {
      final storage = _Storage();
      final r = await storage.open(25);
      r.learning.setEnabled(true);
      for (var i = 0; i < 25; i++) {
        observe(r, i, 4);
      }
      expect(r.learning.junctions.single.measured, 25);
      await r.settled;
      final next = await storage.open(285);
      expect(next.learning.junctions.single.visits, 25);
      observe(next, 285, 4);
      await next.settled;
      final after = await storage.open(286);
      expect(after.learning.junctions.single.measured, 26);
      expect(after.learning.junctions.single.visits, 26);
    },
  );

  test(
    'loading and appending preserve more than 1,800 local observations',
    () async {
      final storage = _Storage();
      final r = await storage.open(1);
      r.learning.setEnabled(true);
      observe(r, 0, 4);
      await r.settled;

      // Expand a real serialized observation to avoid thousands of disk writes.
      const key = 'junctionLearning.v1';
      final data = jsonDecode(storage.records[key]!) as Map<String, dynamic>;
      final first = (data['rows'] as List).single as List;
      data['rows'] = [
        for (int id = 1; id <= 1801; id++) [id.toString(), ...first.skip(1)],
      ];
      storage.records[key] = jsonEncode(data);
      final loaded = await storage.open(1);
      expect(loaded.learning.junctions, hasLength(1801));
      observe(loaded, 1, 4);
      await loaded.settled;
      final after = await storage.open(2);
      final junctions = after.learning.junctions;
      expect(junctions, hasLength(1801));
      expect(junctions.singleWhere((j) => j.id == '1').visits, 2);
      expect(junctions.fold<int>(0, (n, j) => n + j.measured), 1802);
    },
  );

  test(
    'a follow-up arriving after deletion cannot restore the removed observation',
    () async {
      final response = Completer<History>();
      final t = day(0);
      final r = TripReports.memory(
        clock: () => t,
        followUp: (_) => response.future,
      );
      await r.ready;
      r.learning.setEnabled(true);
      final h = cycle(t);
      r.observe(
        t,
        approach: Approach(lane, 60),
        kmh: 20,
        accuracy: 3,
        history: h,
      );
      for (final n in [1, 5]) {
        r.observe(t.add(Duration(seconds: n)), kmh: 20, accuracy: 3);
      }
      r.learning.clear();
      final actual = t.add(const Duration(seconds: 20));
      response.complete(
        History([...h.events, SignalEvent(actual, Phase.green)], actual),
      );
      await Future<void>.delayed(Duration.zero);
      expect(r.learning.junctions, isEmpty);
    },
  );

  testWidgets(
    'large text shows data retention and test results even when learning is paused',
    (tester) async {
      final r = TripReports.memory(clock: () => day(9));
      await r.ready;
      r.learning.setEnabled(true);
      for (int i = 0; i < 9; i++) {
        observe(r, i, 4);
      }
      r.learning.setEnabled(false);
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: LearningPage(r, catalog: catalog),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('bis du sie löschst'), findsOneWidget);
      expect(find.textContaining('90 Tage'), findsNothing);
      expect(find.textContaining('Lernen ist aus'), findsOneWidget);
      expect(find.textContaining('unverschlüsselt'), findsOneWidget);
      for (final label in ['Exportieren', 'Importieren']) {
        final action = find.text(label);
        await tester.scrollUntilVisible(action, 180);
        await tester.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
        final button = tester.widget<OutlinedButton>(
          find.ancestor(of: action, matching: find.bySubtype<OutlinedButton>()),
        );
        expect(button.onPressed, isNotNull);
      }
      await tester.scrollUntilVisible(find.text('Mit Korrektur'), 180);
      await tester.pumpAndSettle();
      expect(find.text('Live'), findsOneWidget);
      expect(r.learning.enabled, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'file picker locks conflicting edits, handles cancellation and hides private errors',
    (tester) async {
      tester.view.physicalSize = const Size(640, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const channel = MethodChannel('priocar/learning-files');
      final messenger = tester.binding.defaultBinaryMessenger;
      final file = Completer<String?>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'read');
        if (!file.isCompleted) return file.future;
        throw PlatformException(code: 'file_io', message: '/private/path.json');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final r = TripReports.memory(clock: () => day(6));
      await r.ready;
      observe(r, 1, 4);
      r.learning.setEnabled(false);
      await tester.pumpWidget(MaterialApp(home: LearningPage(r)));
      final action = find.text('Importieren');
      await tester.tap(action);
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
      for (final label in [
        'Importieren',
        'Exportieren',
        'Alle Lerndaten löschen',
        'Kreuzung vergessen',
      ]) {
        final button = tester.widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        );
        expect(button.onPressed, isNull, reason: label);
      }
      file.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.textContaining('Import fehlgeschlagen'), findsOneWidget);
      expect(find.textContaining('/private'), findsNothing);
      expect(r.learning.enabled, isFalse);
      expect(r.learning.junctions, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      r.dispose();
    },
  );

  testWidgets('small phone can enable learning and forget an intersection', (
    tester,
  ) async {
    final r = TripReports.memory(clock: () => day(6));
    await r.ready;
    tester.view.physicalSize = const Size(300, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = driveTheme(Brightness.dark);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: LearningPage(r, catalog: catalog),
      ),
    );
    final retention = find.textContaining('bis du sie löschst');
    expect(find.textContaining('90 Tage'), findsNothing);
    expect(
      tester.widget<Text>(retention).style?.color,
      theme.colorScheme.onSurfaceVariant,
    );
    expect(r.learning.enabled, isTrue);
    expect(find.textContaining('ersten Messwerte'), findsOneWidget);
    await tester.tap(find.text('Lernen auf diesem Gerät'));
    await tester.pumpAndSettle();
    expect(r.learning.enabled, isFalse);
    expect(find.textContaining('ersten Messwerte'), findsNothing);
    await tester.tap(find.text('Lernen auf diesem Gerät'));
    await tester.pumpAndSettle();
    expect(r.learning.enabled, isTrue);
    expect(find.textContaining('ersten Messwerte'), findsOneWidget);
    observe(r, 1, 4);
    await tester.pumpAndSettle();
    final remove = find.text('Kreuzung vergessen');
    await tester.scrollUntilVisible(remove, 150);
    await tester.pumpAndSettle();
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(r.learning.junctions, isEmpty);
  });
}
