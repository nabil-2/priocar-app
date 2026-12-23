import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/alternatives_page.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/stop_comparison.dart';

const start = LatLng(53, 10);
const target = Place('Im Test', LatLng(53.006, 10));
Map<String, dynamic> row(double east, int seconds) => {
  'duration': seconds,
  'geometry': {
    'coordinates': [
      [10, 53],
      [10 + east, 53.003],
      [10, 53.006],
    ],
  },
};
final response = {
  'code': 'Ok',
  'routes': [row(.001, 120), row(.001, 120), {}, row(-.002, 180)],
};
DriveRoute route(double east, int seconds) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'routes': [row(east, seconds)],
});

class TestService extends RouteService {
  int previews = 0, requests = 0;
  @override
  Future<List<DriveRoute>> alternatives(LatLng here, LatLng destination) async {
    previews++;
    return [route(.001, 120), route(-.002, 180)];
  }

  @override
  Future<DriveRoute> directions(LatLng here, LatLng destination) async {
    requests++;
    throw StateError('Must not silently reroute');
  }
}

class TestDrive extends Drive {
  TestDrive(RouteService service)
    : super(services: service, places: PlaceLibrary.memory()) {
    here = start;
    accuracy = 5;
  }
  @override
  bool get located => true;
  @override
  bool get canCompare => parked;
}

void main() {
  test(
    'uses the alternatives flag only on demand and deduplicates geometry',
    () async {
      final service = RouteService(
        client: MockClient((request) async {
          expect(request.url.queryParameters['alternatives'], 'true');
          return http.Response(jsonEncode(response), 200);
        }),
      );
      final roads = await service.alternatives(start, target.point);
      expect(roads.single.seconds, 120);
      service.dispose();
    },
  );
  test(
    'does not present a missing signal or poor coverage as no stops',
    () async {
      final catalog = LaneCatalog.fromJson({
        'names': <String, dynamic>{},
        'lanes': [
          for (int i = 1; i <= 12; i++)
            [i, '$i', 'id', 'in', 'out', 'K1', 10, 53, 10, 53, 10, 53, 10, 53],
        ],
      });
      final lights = [
        for (final l in catalog.lanes) (meters: l.stream * 50.0, lane: l),
      ];
      final choices = [lights, lights.reversed.toList()];
      final asked = <int>[];
      final result = await sampleForComparison(choices, (id) async {
        asked.add(id);
        throw const FormatException();
      }, () => true);
      expect(result, isEmpty);
      expect(asked, hasLength(8));
      expect(asked.take(4), [1, 12, 2, 11]);
      final r = route(.001, 120);
      final empty = estimateStops(r, [], DateTime.now(), (_, _) => null, {});
      final partial = estimateStops(
        r,
        lights,
        DateTime.now(),
        (lane, _) => lane.stream > 4 ? null : .5,
        {},
      );
      final full = estimateStops(r, lights, DateTime.now(), (_, _) => .5, {});
      expect(full.expected, 6);
      expect(full.known, 12);
      expect(StopEstimate.comparable([empty, full]), false);
      expect(StopEstimate.comparable([partial, full]), false);
      expect(StopEstimate.comparable([full, full]), true);
    },
  );

  test(
    'an irregular cycle or a stale snapshot cannot supply a route estimate',
    () {
      final t = DateTime.utc(2026, 1, 1);
      final history = History([
        for (int i = 3; i >= 0; i--)
          for (final e in [
            (0, Phase.green),
            (30, Phase.amber),
            (33, Phase.red),
            (58, Phase.prepare),
          ])
            if (i > 0 || e.$1 == 0)
              SignalEvent(t.subtract(Duration(seconds: i * 60 - e.$1)), e.$2),
      ], t);
      expect(observedStopShare(history, t), .5);
      expect(
        observedStopShare(history, t.add(const Duration(seconds: 11))),
        isNull,
      );
      expect(
        observedStopShare(History(history.events.skip(1).toList(), t), t),
        isNull,
      );
    },
  );
  testWidgets('wide route picker retains its selection through day and night', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = TestService(), d = TestDrive(service);
    addTearDown(d.dispose);
    final page = AlternativesPage(d, start, target);
    await tester.pumpWidget(MaterialApp(theme: driveTheme(), home: page));
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.text('Route 1')).dx,
      greaterThan(tester.getCenter(find.text(target.name)).dx),
    );
    await tester.tap(find.text('Route 2'));
    await tester.pumpAndSettle();
    for (final mode in [Brightness.light, Brightness.dark]) {
      final theme = driveTheme(mode);
      await tester.pumpWidget(MaterialApp(theme: theme, home: page));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('3 min')).style?.color,
        theme.colorScheme.primary,
      );
      expect(find.text('Route 2 starten'), findsOneWidget);
      // This northbound route ends at the top of the sketch. Leave the
      // pin inside the card and put its pointed tip on the route endpoint.
      final sketch = find.descendant(
        of: find.bySemanticsLabel(RegExp('Streckenverlauf von Route 2')),
        matching: find.byType(CustomPaint),
      );
      expect(
        tester.renderObject(sketch),
        paints
          ..circle()
          ..circle(color: Colors.white)
          ..circle(color: const Color(0xff146ef2))
          ..translate(y: 34)
          ..translate(x: -24, y: -48)
          ..path(
            color: const Color(0xffea4335),
            includes: [const Offset(24, 47.5)],
            excludes: [const Offset(26, 47.5), const Offset(24, 48.1)],
          )
          ..circle(x: 24, y: 18.5, radius: 6.1, color: const Color(0xffa50e0e)),
      );
    }
    expect(service.previews, 1);
    expect(d.destination, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'large text preserves selection and preview without starting navigation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final service = TestService(), d = TestDrive(service);
      addTearDown(d.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: AlternativesPage(d, start, target),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Route 1 starten'), findsOneWidget);
      final alt = find.text('Route 2');
      await tester.scrollUntilVisible(alt, 140);
      await tester.pumpAndSettle();
      await tester.tap(alt);
      await tester.pumpAndSettle();
      expect(find.text('Route 2 starten'), findsOneWidget);
      expect(d.destination, isNull);
      expect(service.requests, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'small-screen picker starts the selected geometry once and rejects a moved origin',
    (tester) async {
      tester.view.physicalSize = const Size(320, 530);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = TestService(), d = TestDrive(service);
      addTearDown(d.dispose);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const SizedBox()),
      );
      final future = navigator.currentState!.push<DriveRoute>(
        MaterialPageRoute(builder: (_) => AlternativesPage(d, start, target)),
      );
      await tester.pumpAndSettle();
      expect(service.previews, 1);
      expect(d.destination, isNull);
      await tester.ensureVisible(find.text('Route 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Route 2'));
      await tester.pump();
      await tester.tap(find.text('Route 2 starten'));
      await tester.pumpAndSettle();
      final selected = (await future)!;
      expect(selected.seconds, 180);
      d.here = const LatLng(53.002, 10);
      expect(
        await d.takeAlternative(target, selected, start, countStart: true),
        isNotNull,
      );
      expect(d.destination, isNull);
      d.here = start;
      expect(
        await d.takeAlternative(target, selected, start, countStart: true),
        isNull,
      );
      expect(d.route, same(selected));
      expect(service.requests, 0);
      expect(d.reports.current!.baseline, 180);
      await tester.pump();
    },
  );
}
