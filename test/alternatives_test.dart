import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/alternatives_page.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_preview.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/drive/stop_comparison.dart';

import 'preview_platform.dart';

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
  Future<List<DriveRoute>> alternatives(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    previews++;
    return [route(.001, 120), route(-.002, 180)];
  }

  @override
  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    requests++;
    throw StateError('Must not silently reroute');
  }
}

class LegService extends RouteService {
  final visits = <LatLng>[];
  bool failLeg = false;
  @override
  Future<List<DriveRoute>> alternatives(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    visits.add(destination);
    if (failLeg) throw const RouteException('Keine Route.');
    final mid = (here.latitude + destination.latitude) / 2;
    return [
      for (final lon in [10.001, 9.999])
        DriveRoute.fromOsrm({
          'code': 'Ok',
          'routes': [
            {
              'duration': lon > 10 ? 60 : 120,
              'geometry': {
                'coordinates': [
                  [here.longitude, here.latitude],
                  [lon, mid],
                  [destination.longitude, destination.latitude],
                ],
              },
              'legs': [
                {
                  'steps': [
                    {
                      'name': 'Startstraße',
                      'maneuver': {
                        'type': 'depart',
                        'location': [here.longitude, here.latitude],
                      },
                    },
                    {
                      'name': 'Hafenstraße',
                      'maneuver': {
                        'type': 'turn',
                        'modifier': 'right',
                        'location': [lon, mid],
                      },
                    },
                  ],
                },
              ],
            },
          ],
        }),
    ];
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
  Completer<RouteCameraData?>? lookup;
  @override
  bool get warnings => lookup != null;
  @override
  CameraMode get cameraMode => CameraMode.direct;
  @override
  Future<RouteCameraData?> routeCameraLookup(
    List<double> bounds, {
    required bool refresh,
  }) => lookup!.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = PreviewPlatform();
  final frames = platform.frames;
  setUp(platform.install);
  tearDown(platform.remove);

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
    await platform.send('loaded');
    expect(tester.getSize(find.byType(AndroidView)), const Size(800, 360));
    final initial = frames.first;
    expect(initial['path'], isA<Float64List>());
    expect(initial['buildings3d'], d.buildings3d);
    expect(initial['path'][3], 10.001);
    expect(initial['alternatives'].single[3], 9.998);
    expect((initial['pins'] as List).last, ['goal', 53.006, 10, 'goal', 4, 0]);
    await platform.send('alternative', 0);
    await tester.pumpAndSettle();
    expect(frames.last['path'][3], 9.998);
    expect(frames.last['alternatives'].single[3], 10.001);
    expect(frames.last.containsKey('camera'), isFalse);
    await platform.send('alternative', -1);
    await platform.send('alternative', 1);
    await tester.pumpAndSettle();
    for (final mode in [Brightness.light, Brightness.dark]) {
      final theme = driveTheme(mode);
      await tester.pumpWidget(MaterialApp(theme: theme, home: page));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.text('3 min').first).style?.color,
        theme.colorScheme.primary,
      );
      expect(find.text('Route 2 starten'), findsOneWidget);
    }
    expect(service.previews, 1);
    expect(platform.night.last, isTrue);
    expect(platform.channels, hasLength(1));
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
      await platform.send('loaded');
      await tester.dragFrom(
        tester.getCenter(find.byTooltip('Details anzeigen')),
        const Offset(0, -400),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Details ausblenden'), findsOneWidget);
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
      await tester.tap(find.text('3 min').first);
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

  testWidgets(
    'both routes receive camera updates independently of selection and fit',
    (tester) async {
      final service = TestService(), d = TestDrive(service);
      d.lookup = Completer<RouteCameraData?>();
      addTearDown(d.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: AlternativesPage(d, start, target),
        ),
      );
      await tester.pumpAndSettle();
      await platform.send('loaded');
      expect(find.text('Blitzer werden geladen …'), findsOneWidget);
      await platform.send('alternative', 0);
      await tester.pumpAndSettle();
      expect(find.text('Route 2 starten'), findsOneWidget);
      await platform.send('gesture');
      d.lookup!.complete(
        RouteCameraData([
          const Camera(LatLng(53.003, 10.001), 'Fest'),
          const Camera(LatLng(53.003, 9.998), 'Mobil', mobile: true),
          Camera(target.point, 'Duplicate of goal'),
        ], mobile: d.now),
      );
      await tester.pumpAndSettle();
      expect(find.text('Blitzer werden geladen …'), findsNothing);
      expect(frames.last.keys.single, 'pins');
      final pins = frames.last['pins'] as List;
      expect(
        pins.map((p) => p[3]),
        unorderedEquals(['dot', 'camera', 'mobile', 'goal']),
      );
      await tester.tap(find.byTooltip('Gesamte Route'));
      await tester.pumpAndSettle();
      expect(frames.last.keys.single, 'camera');
      expect(frames.last['camera'].last, isTrue);
      await platform.send('alternative', 0);
      await tester.pumpAndSettle();
      expect(find.text('Route 1 starten'), findsOneWidget);
      expect(frames.last['path'][3], 10.001);
      expect(service.previews, 1);
    },
  );

  testWidgets(
    'moving before navigation offers a refresh and binds the fresh origin',
    (tester) async {
      final service = TestService(), d = TestDrive(service);
      addTearDown(d.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: AlternativesPage(d, start, target),
        ),
      );
      await tester.pumpAndSettle();
      await platform.send('loaded');
      d.here = const LatLng(53.003, 10.001);
      d.notifyListeners();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Routen aktualisieren'));
      await tester.pumpAndSettle();
      await platform.send('loaded');
      expect(find.text('Route 1 starten'), findsOneWidget);
      expect(service.previews, 2);
      expect(frames.last['pins'].first[1], 53.003);
      expect(frames.last['pins'].first[2], 10.001);
    },
  );

  for (final failLeg in [false, true]) {
    test(
      'cancelled comparison stops before another request (failed leg: $failLeg)',
      () async {
        final service = LegService()..failLeg = failLeg;
        final d = TestDrive(service);
        addTearDown(d.dispose);
        final request = d.compareRoutes(start, const [
          Place('A', LatLng(53.002, 10)),
          target,
        ], current: () => service.visits.isEmpty);
        await expectLater(
          request,
          throwsA(
            isA<RouteException>().having(
              (error) => error.message,
              'message',
              contains('abgebrochen'),
            ),
          ),
        );
        expect(service.visits, [const LatLng(53.002, 10)]);
      },
    );
  }

  testWidgets(
    'multi-stop alternatives preserve via pins and reveal the selected maneuvers',
    (tester) async {
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final service = LegService(), d = TestDrive(service);
      addTearDown(d.dispose);
      const via = [
        Place('A', LatLng(53.002, 10)),
        Place('B', LatLng(53.004, 10)),
      ];
      final draft = JourneyDraft(
        [
          for (final p in via) JourneyVisit(p, minutes: 25),
          JourneyVisit(target),
        ],
        deadline: DateTime(2030, 3, 5, 12),
        extras: (parking: 5, walking: 15, reserve: 10),
        cautious: true,
      );
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: driveTheme(),
          home: const SizedBox(),
        ),
      );
      final future = navigator.currentState!.push<DriveRoute>(
        MaterialPageRoute(
          builder: (_) =>
              AlternativesPage(d, start, target, via: via, draft: draft),
        ),
      );
      await tester.pumpAndSettle();
      await platform.send('loaded');
      expect(service.visits, [for (final p in via) p.point, target.point]);
      expect((frames.first['pins'] as List).map((p) => p[3]), [
        'dot',
        'via1',
        'via2',
        'goal',
      ]);
      expect(frames.first['alternatives'], hasLength(3));
      await platform.send('alternative', 2);
      await tester.pumpAndSettle();
      expect(find.text('Route 4 starten'), findsOneWidget);
      expect(
        tester.widget<RoutePreview>(find.byType(RoutePreview)).draft,
        same(draft),
      );
      expect(frames.last['path'][11], 9.999);
      expect(frames.last.keys, unorderedEquals(['path', 'alternatives']));
      final strip = tester.widget<SingleChildScrollView>(
        find.byType(SingleChildScrollView),
      );
      expect(strip.controller!.offset, greaterThan(0));
      await tester.tap(find.byTooltip('Details anzeigen'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Wegbeschreibung'),
        180,
        scrollable: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rechts abbiegen · Hafenstraße'), findsWidgets);
      expect(find.text('Hafenstraße'), findsNothing);
      expect(find.text('Zwischenstopp · A'), findsOneWidget);
      await tester.tap(find.text('Route 4 starten'));
      await tester.pumpAndSettle();
      final selected = await future;
      final plan = d.planForChoice(selected!);
      expect(plan!.stops, [...via, target]);
      expect(plan.route, same(selected));
      expect(plan.arrivals, hasLength(3));
      expect(service.visits, hasLength(3));
    },
  );

  testWidgets(
    'active navigation keeps on-route alternatives selectable after moving',
    (tester) async {
      final service = TestService(), d = TestDrive(service);
      addTearDown(d.dispose);
      expect(
        await d.takeAlternative(
          target,
          route(.001, 120),
          start,
          countStart: true,
        ),
        isNull,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: AlternativesPage(d, start, target),
        ),
      );
      await tester.pumpAndSettle();
      await platform.send('loaded');
      d.here = const LatLng(53.003, 10.001);
      d.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Route 1 starten'), findsOneWidget);
      await platform.send('alternative', 0);
      await tester.pumpAndSettle();
      expect(find.text('Routen aktualisieren'), findsOneWidget);
      await platform.send('alternative', 0);
      await tester.pumpAndSettle();
      expect(find.text('Route 1 starten'), findsOneWidget);
      expect(service.previews, 1);
    },
  );
}
