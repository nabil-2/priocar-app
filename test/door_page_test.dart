import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/door_page.dart';
import 'package:priobike/drive/drive.dart' show PlannedTrip;
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/parking_choice.dart';
import 'package:priobike/drive/parking_facility.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

ParkingChoice sampleChoice() {
  const gate = LatLng(53.55, 10);
  const end = LatLng(53.5501, 10);
  const walk = StreetPath([gate, end], 325, 300, 0, 0);
  final route = DriveRoute.fromOsrm({
    'code': 'Ok',
    'routes': [
      {
        'duration': 90,
        'geometry': {
          'coordinates': [
            [10, 53.54],
            [10, 53.55],
          ],
        },
      },
    ],
  });
  final plan = PlannedTrip(
    route: route,
    arrivals: [route.totalMeters],
    stops: const [Place('Tor', gate, addressPoint: end)],
    origin: route.points.first,
    preferences: const RoutePreferences(),
    customOrigin: true,
  );
  return ParkingChoice(
    garage: ParkFacility(
      const CityFeature('test', {'name': 'Parken'}, {'position': gate}),
      end,
    ),
    entry: gate,
    exit: gate,
    checked: DateTime.utc(2026, 1, 1, 22, 50),
    arrival: DateTime.utc(2026, 1, 1, 22, 54, 30),
    stay: 12,
    roads: (plan: plan, there: walk, back: walk, extraSeconds: 20),
    accessible: false,
    charger: false,
    userPrice: 500,
  );
}

void main() {
  testWidgets('a date picker cannot outlive the arrival offer', (t) async {
    SharedPreferences.setMockInitialValues({});
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    t.view.physicalSize = const Size(920, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: active,
          builder: (_, _) => active.value
              ? DoorPage(
                  sampleChoice(),
                  'Hof',
                  guard: (changes: active, valid: () => active.value),
                )
              : const Scaffold(body: Text('Fahrt geändert')),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Früheren Besuch bestätigen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Einfahrt in Hamburg wählen'));
    await t.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    active.value = false;
    await t.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.text('Bitte Planung neu öffnen'), findsOneWidget);
    await t.tap(find.text('Schließen'));
    await t.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsNothing);
    expect(find.text('Fahrt geändert'), findsOneWidget);
  });

  testWidgets(
    'arrival includes previous pauses, crosses midnight and warns about return',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(920, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: DoorPage(sampleChoice(), 'Hof')));
      await t.pumpAndSettle();
      expect(find.textContaining('vorherige Pausen 3 Min.'), findsOneWidget);
      for (final entry in [2, 3, 4, 2, 2].asMap().entries) {
        await t.enterText(
          find.byType(TextField).at(entry.key),
          '${entry.value}',
        );
      }
      await t.tap(find.text('Zeitfenster berechnen'));
      await t.pumpAndSettle();
      expect(find.text('An der Tür etwa 02.01. 00:04'), findsOneWidget);
      expect(find.textContaining('für den Rückweg zu kurz'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '');
      await t.pump();
      expect(find.textContaining('An der Tür etwa'), findsNothing);
    },
  );
}
