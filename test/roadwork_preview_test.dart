import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/maneuver.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/roadwork_preview.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'roadwork_fixture.dart';

class _Drive extends Drive {
  _Drive({required super.roadworkLoader})
    : super(places: PlaceLibrary.memory());
  @override
  DateTime now = workNow;
  @override
  bool get located => here != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Drive drive;
  late DriveRoute route;
  late int calls;
  late bool fail;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    route = workRoute();
    calls = 0;
    fail = false;
    drive = _Drive(
      roadworkLoader: (_, now) async {
        calls++;
        if (fail) throw const FormatException('test');
        return snapshot(member(), stamp: now());
      },
    );
    await drive.routing.restore(await SharedPreferences.getInstance());
  });
  tearDown(() => drive.dispose());

  for (final (theme, size) in [
    (Brightness.dark, const Size(320, 480)),
    (Brightness.light, const Size(720, 360)),
  ]) {
    testWidgets(
      'Hamburg preview at large scale, source and alternatives $theme',
      (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        var picked = 0;
        final routes = [route, workRoute(street: 'Nebenstraße')];
        late StateSetter update;
        await t.pumpWidget(
          MaterialApp(
            theme: driveTheme(theme),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(1.7),
              ),
              child: Scaffold(
                body: SingleChildScrollView(
                  child: StatefulBuilder(
                    builder: (_, set) {
                      update = set;
                      return RoadworkPreview(
                        drive,
                        routes,
                        picked,
                        onSelected: (i) => update(() => picked = i),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(calls, 1);
        expect(find.textContaining('Musterstraße · nach'), findsOneWidget);
        await t.tap(find.text('Baustellen in Hamburg'));
        await t.pumpAndSettle();
        expect(find.textContaining('Geschätzte Durchfahrt'), findsOneWidget);
        expect(find.textContaining('Fahrtrichtung passt'), findsOneWidget);
        expect(
          find.textContaining('Testbetrieb · Geändert 25.12.2026 · 10:00'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Freie und Hansestadt Hamburg'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Ein Fahrstreifen gesperrt'),
          findsOneWidget,
        );
        final alternative = find.text('Route 2 prüfen');
        await t.ensureVisible(alternative);
        await t.pumpAndSettle();
        await t.tap(alternative);
        await t.pumpAndSettle();
        expect(picked, 1);
        expect(find.textContaining('Keine Meldung zugeordnet'), findsOneWidget);
        expect(calls, 1);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'navigation shows the next hint, hides it for poor fixes or opt-out',
    (t) async {
      drive
        ..route = route
        ..progress = route.progress(route.points.first)
        ..accuracy = 5
        ..here = route.points.first
        ..destination = Place('Ziel', route.points.last);
      await drive.routing.roadworks.refresh(route);
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(Brightness.dark),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: drive,
              builder: (_, _) => NavigationSummary(
                drive,
                onSearch: () {},
                onSettings: () {},
                onMaps: () {},
                onGps: () {},
                onRetry: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Baustelle in 560 m möglich'), findsOneWidget);
      expect(drive.eta!.remaining, 100);
      drive.accuracy = 25;
      expect(drive.routing.roadworkAhead, isNull);
      drive.accuracy = 5;
      expect(drive.routing.roadworkAhead, isNotNull);
      drive.routing.setMunicipal(false);
      await t.pumpAndSettle();
      expect(drive.routing.roadworks.snapshot, isNull);
      expect(find.textContaining('Baustelle'), findsNothing);
    },
  );

  testWidgets(
    'preview skips demo, offline and disabled sources and reports failures',
    (t) async {
      Future<void> render(DriveRoute path) async {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RoadworkPreview(drive, [path], 0, key: UniqueKey()),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      drive.demo = true;
      await render(route);
      drive.demo = false;
      await render(workRoute(offline: true));
      await render(workRoute(lon: 12));
      drive.routing.setMunicipal(false);
      await render(route);
      expect(calls, 0);
      expect(find.textContaining('Abruf pausiert'), findsOneWidget);
      fail = true;
      drive.routing.setMunicipal(true);
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.textContaining('Kein aktueller Datenstand'), findsOneWidget);
    },
  );
}
