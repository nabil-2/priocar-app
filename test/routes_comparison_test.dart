import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/reports_page.dart';
import 'package:priobike/drive/reports.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/routes_comparison.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Drive extends Drive {
  _Drive() : super(places: PlaceLibrary.memory()) {
    here = const LatLng(53.5, 10);
    destination = const Place('Privater Spitzname', LatLng(53.51, 10));
    route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [10, 53.5],
              [10, 53.51],
            ],
          },
          'distance': 1100,
          'duration': 95,
        },
      ],
    });
    reports.start(now, route: route);
  }
  @override
  DateTime now = DateTime.utc(2026, 12, 22, 12);
  @override
  bool get readyForRoute => true;
  @override
  bool readyForComparison = true;
  void publish() => notifyListeners();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/routes');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const ask = 'Google-Fahrzeit mit Verkehr';
  const confirm = 'Einmal abrufen';
  const valid = {'meters': 1090, 'seconds': 102.5};
  final calls = <MethodCall>[];
  Iterable<MethodCall> sent() =>
      calls.where((call) => call.method == 'compare');
  late _Drive d;
  late Completer<Object> response;

  Future<void> start(
    WidgetTester tester, {
    bool saved = true,
    bool report = false,
  }) async {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    d = _Drive();
    response = Completer<Object>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'saved' => saved,
        'setup' => 'saved',
        'compare' => await response.future,
        'delete' => 'deleted',
        _ => null,
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      d.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: driveTheme(report ? Brightness.dark : Brightness.light),
        home: report
            ? DepartureOptions(d)
            : Scaffold(body: RoutesComparison(d)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'optional note is clearly bound to a route and never leaks on rerouting',
    (tester) async {
      await start(tester, report: true);
      expect(find.textContaining('Privater Spitzname'), findsOneWidget);
      expect(find.text('Automatisch'), findsOneWidget);
      await tap(tester, 'Dicht');
      expect(d.reports.current!.traffic, TrafficLoad.heavy);
      await tap(tester, 'Google-Fahrzeit eintragen');
      await tester.enterText(find.byType(TextField), '28');
      await tap(tester, 'Übernehmen');
      expect(d.reports.manualSeconds, 1680);
      expect(sent(), isEmpty);
      d.reports.start(d.now, route: d.route);
      await tester.pumpAndSettle();
      expect(d.reports.manualSeconds, isNull);
      expect(d.reports.current!.traffic, isNull);
      expect(find.textContaining('Angaben sind nur vor'), findsOneWidget);
    },
  );

  testWidgets(
    'local notes work when GPS is not precise enough for an API comparison',
    (tester) async {
      await start(tester, report: true);
      d.readyForComparison = false;
      d.publish();
      await tester.pumpAndSettle();
      expect(DepartureOptions.available(d), isTrue);
      await tap(tester, 'Wenig');
      expect(d.reports.current!.traffic, TrafficLoad.light);
      await tap(tester, 'Google-Fahrzeit eintragen');
      await tester.enterText(find.byType(TextField), '5');
      await tap(tester, 'Übernehmen');
      expect(d.reports.current!.google, 300);
      expect(sent(), isEmpty);
    },
  );

  testWidgets('a pending manual estimate cannot be added after departure', (
    tester,
  ) async {
    await start(tester, report: true);
    await tap(tester, 'Google-Fahrzeit eintragen');
    await tester.enterText(find.byType(TextField), '28');
    d.reports.observe(d.now, accuracy: 3, kmh: 12);
    await tester.pumpAndSettle();
    await tap(tester, 'Übernehmen');
    expect(d.reports.current!.departure, d.now);
    expect(d.reports.current!.google, isNull);
    expect(find.textContaining('Angaben sind nur vor'), findsOneWidget);
    expect(sent(), isEmpty);
  });

  testWidgets('large-text report asks before requesting paid route data', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, report: true);
    await tester.scrollUntilVisible(find.text(ask), 150);
    await tester.pumpAndSettle();
    await tap(tester, ask);
    expect(find.textContaining('genauen Standort'), findsOneWidget);
    expect(find.textContaining('Kosten'), findsOneWidget);
    expect(sent(), isEmpty);
    await tap(tester, 'Abbrechen');
    expect(sent(), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'automatic setup activates routing and retires the legacy button',
    (tester) async {
      await start(tester, saved: false);
      await tap(tester, 'Routes API einrichten');
      expect(calls.map((e) => e.method), ['saved', 'setup']);
      expect(d.routing.saved, isTrue);
      expect(find.text(ask), findsNothing);
      expect(sent(), isEmpty);
      expect(d.reports.current!.google, isNull);
    },
  );
  testWidgets('legacy one-off consent and deletion do not request directions', (
    tester,
  ) async {
    await start(tester);
    await tap(tester, ask);
    expect(find.textContaining('genauen Standort'), findsOneWidget);
    expect(find.textContaining('Kosten'), findsOneWidget);
    await tap(tester, 'Abbrechen');
    await tap(tester, 'Routes-Schlüssel löschen');
    await tap(tester, 'Löschen');
    expect(sent(), isEmpty);
    expect(find.text('Routes API einrichten'), findsOneWidget);
    expect(d.reports.current!.google, isNull);
  });

  testWidgets('a direct paid estimate cannot compare a multi-stop plan', (
    tester,
  ) async {
    await start(tester);
    final plan = PlannedTrip(
      route: d.route!,
      arrivals: const [550, 1100],
      stops: [const Place('Stopp', LatLng(53.505, 10)), d.destination!],
      origin: d.here!,
      preferences: d.routePreferences,
    );
    d.destination = null;
    d.route = null;
    expect(await d.startPlan(plan), isNull);
    await tester.pumpAndSettle();
    expect(d.viaPoints, hasLength(1));
    expect(d.reports.current!.detour, isFalse);
    expect(find.text(ask), findsNothing);
    expect(find.text('Routes-Schlüssel löschen'), findsOneWidget);
    expect(sent(), isEmpty);
  });

  testWidgets(
    'one request for coordinates only and never overwrites the baseline',
    (tester) async {
      await start(tester);
      await tap(tester, ask);
      expect(sent(), isEmpty);
      await tap(tester, confirm);
      expect(sent().single.arguments, {
        'lat': 53.5,
        'lon': 10.0,
        'endLat': 53.51,
        'endLon': 10.0,
      });
      response.complete(valid);
      await tester.pumpAndSettle();
      expect(d.reports.current!.google, 102.5);
      expect(d.reports.current!.manual, isFalse);
      d.publish();
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);
      expect(sent(), hasLength(1));
    },
  );

  testWidgets(
    'loss of location, manual entry and detour invalidate an open confirmation',
    (tester) async {
      await start(tester);
      await tap(tester, ask);
      d.readyForComparison = false;
      d.publish();
      d.readyForComparison = true;
      d.publish();
      await tap(tester, confirm);
      expect(sent(), isEmpty);
      await tap(tester, ask);
      d.reports.setManual(85);
      await tap(tester, confirm);
      expect(sent(), isEmpty);
      expect(d.reports.current!.google, 85);
      d.reports.setManual(null);
      d.reports.current!.detour = true;
      d.publish();
      await tester.pumpAndSettle();
      expect(find.text(ask), findsNothing);
    },
  );

  for (final change in [
    'manual',
    'new trip',
    'departure',
    'late',
    'displaced',
    'detour',
    'dismissed',
  ]) {
    testWidgets('ignore delayed response after $change', (tester) async {
      await start(tester);
      await tap(tester, ask);
      await tap(tester, confirm);
      final trip = d.reports.current!;
      switch (change) {
        case 'manual':
          d.reports.setManual(90);
        case 'new trip':
          d.reports.start(d.now, route: d.route);
        case 'departure':
          trip.departure = d.now;
        case 'late':
          d.now = d.now.add(const Duration(seconds: 13));
        case 'displaced':
          d.here = const LatLng(53.5003, 10);
        case 'detour':
          trip.detour = true;
        case 'dismissed':
          await tester.pumpWidget(const SizedBox());
      }
      response.complete(valid);
      await tester.pumpAndSettle();
      expect(d.reports.current!.google, change == 'manual' ? 90 : null);
      expect(sent(), hasLength(1));
    });
  }

  for (final bad in <Object>[
    'denied',
    'quota',
    'unavailable',
    {'seconds': 42, 'meters': 2000},
    {'seconds': double.nan, 'meters': 1100},
  ]) {
    testWidgets('manual fallback after $bad without retry', (tester) async {
      await start(tester);
      await tap(tester, ask);
      await tap(tester, confirm);
      response.complete(bad);
      await tester.pumpAndSettle();
      expect(d.reports.current!.google, isNull);
      d.reports.setManual(140);
      await tester.pumpAndSettle();
      expect(d.reports.current!.google, 140);
      expect(find.text(ask), findsNothing);
      expect(sent(), hasLength(1));
    });
  }
}
