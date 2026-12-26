import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:priobike/drive/route_reliability.dart';
import 'package:priobike/drive/reliability_preview.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/route.dart';
import 'roadwork_fixture.dart';

void main() {
  final now = DateTime(2026, 3, 2, 8, 7);
  testWidgets(
    'local preview works offline, with a plan and no prior journeys',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final d = Drive(places: PlaceLibrary.memory())..offlineMode = true;
      addTearDown(d.dispose);
      await tester.pump();
      await d.reports.ready;
      final route = workRoute(offline: true);
      final draft = JourneyDraft(
        [JourneyVisit(Place('Ziel', route.points.last))],
        extras: (parking: 2, walking: 5, reserve: 3),
        deadline: d.now.toLocal().add(const Duration(hours: 1)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReliabilityPreview(d, [route], 0, draft, null),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Zuverlässig zum Termin'));
      await tester.pumpAndSettle();
      expect(find.textContaining('10 Min. für Stopps'), findsOneWidget);
      await tester.tap(find.text('Jetzt prüfen'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Keine verlässliche Obergrenze'),
        findsOneWidget,
      );
      expect(find.textContaining('Zielwert'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  JourneyError row(int day, int error, {int slot = 4, int? id}) => (
    day: day,
    slot: slot,
    baseline: 1000.0,
    elapsed: 1000 + error,
    id: id ?? day,
  );
  RouteReliability series(List<int> errors, {int slot = 4}) => RouteReliability(
    [for (final (i, n) in errors.indexed) row(40 + i, n, slot: slot)],
    100,
  );
  test('cold start, single trip and eight cannot produce a finite bound', () {
    for (final n in [0, 1, 8]) {
      final plan = series(List.filled(n, 80)).plan(
        baseline: 1000,
        now: now,
        deadline: now.add(const Duration(hours: 1)),
      )!;
      expect(plan.current.mean, n == 0 ? 1000 : 1080);
      expect(plan.current.upper, isNull);
      expect(plan.current.hits, isNull);
      expect(plan.latest, isNull);
    }
  });
  test(
    'exact rank, independent rolling checks and duplicate day protection',
    () {
      final model = RouteReliability(
        [
          for (var i = 1; i <= 9; i++) row(i, i * 10),
          row(10, 100),
          row(11, 30),
          row(10, 800, id: 22),
          row(100, 300),
          row(-82, 1000),
          row(101, 400),
        ].reversed,
        100,
      );
      final out = model.plan(
        baseline: 1000,
        now: now,
        deadline: now.add(const Duration(seconds: 1050)),
      )!;
      expect(out.current.count, 11);
      expect(out.current.upper, 1100);
      expect(out.current.hits, 6);
      expect(out.validation.total, 2);
      expect(out.validation.hits, 1);
      expect(out.validation.width, 85);
      final more = series([for (var i = 1; i <= 19; i++) i]);
      expect(more.plan(baseline: 1000, now: now)!.current.upper, 1018);
      expect(
        more.plan(baseline: 1000, now: DateTime(2026, 3, 7, 8))!.current.count,
        0,
      );
    },
  );
  test(
    'scan a later non-monotone window, include extras and exclude present traffic',
    () {
      final plan =
          RouteReliability([
            for (var i = 1; i <= 9; i++) ...[row(i, 300), row(i, 0, slot: 6)],
          ], 100).plan(
            baseline: 900,
            now: now,
            deadline: DateTime(2026, 3, 2, 13, 1),
            extra: const Duration(minutes: 10),
            traffic: 1500,
          )!;
      expect(plan.current.upper, 1500);
      expect(plan.current.mean, 1500);
      expect(plan.latest, DateTime(2026, 3, 2, 12, 32));
      expect(plan.later!.upper, 900);
      expect(plan.later!.traffic, isFalse);
      final place = Place('Ziel', workRoute().points.last);
      expect(
        reliabilityExtras(
          JourneyDraft(
            [JourneyVisit(place, minutes: 3), JourneyVisit(place, minutes: 9)],
            extras: (walking: 4, parking: 5, reserve: 2),
          ),
        ),
        const Duration(minutes: 14),
      );
    },
  );
  test('choose the smaller upper time and expose the mean cost', () {
    final fast = series([
      ...List.filled(8, 0),
      180,
    ]).plan(baseline: 1000, now: now);
    final calm = series(List.filled(9, 60)).plan(baseline: 1000, now: now);
    expect(reliableAlternative([fast, calm]), (index: 1, cost: 40.0));
    expect(reliableAlternative([fast, null]), isNull);
  });
  test(
    'TripReports index excludes detour, other route and disabled comparisons',
    () async {
      final r = TripReports.memory();
      addTearDown(r.dispose);
      final route = workRoute();
      final earlier = now.subtract(const Duration(days: 7));
      r.start(earlier, route: route);
      for (var i = 0; i <= 120; i += 10) {
        r.observe(earlier.add(Duration(seconds: i)), kmh: 20, accuracy: 4);
      }
      r.finish(earlier.add(const Duration(seconds: 120)), arrived: true);
      final later = earlier.add(const Duration(days: 1));
      r.start(later, route: route);
      r.observe(later, kmh: 20, accuracy: 4);
      r.current!.detour = true;
      r.finish(later.add(const Duration(seconds: 20)), arrived: true);
      await r.history();
      ReliableTime current(DriveRoute path) =>
          r.reliability(path, now).plan(baseline: 100, now: now)!.current;
      expect(current(route).mean, 120);
      expect(current(workRoute(lon: 10.1)).count, 0);
      r.setComparisons(false);
      expect(current(route).count, 0);
    },
  );
}
