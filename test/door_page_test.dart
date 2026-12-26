import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/door_page.dart';
import 'package:priobike/drive/drive.dart' show PlannedTrip;
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/parking_choice.dart';
import 'package:priobike/drive/places.dart';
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
  test(
    'only an accurate, recent and nearby entrance offers a time hint',
    () async {
      final choice = sampleChoice(), now = DateTime.utc(2026, 1, 1);
      final places = PlaceLibrary.memory(clock: () => now);
      addTearDown(places.dispose);
      DateTime? suggested() => suggestedEntry(places, choice, now);
      await places.parkAt(choice.entry);
      expect(suggested(), isNull);
      await places.parkAt(
        choice.entry,
        note: const ParkingNote(entrance: true, accuracy: 55),
      );
      expect(suggested(), isNull);
      const entrance = ParkingNote(entrance: true, accuracy: 5);
      await places.parkAt(const LatLng(53.551, 10), note: entrance);
      expect(suggested(), isNull);
      await places.parkAt(choice.entry, note: entrance);
      expect(suggested(), now);
      expect(
        suggestedEntry(places, choice, now.add(const Duration(days: 8))),
        isNull,
      );
      await places.clearHistory();
      expect(suggested(), isNull);
    },
  );
  testWidgets(
    'a prior reference opens the date selector and never writes a visit',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(920, 1900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final choice = sampleChoice(), places = PlaceLibrary.memory();
      addTearDown(places.dispose);
      await places.parkAt(
        choice.entry,
        note: const ParkingNote(entrance: true, accuracy: 8),
      );
      await t.pumpWidget(
        MaterialApp(home: DoorPage(choice, 'Hof', places: places)),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Früheren Besuch bestätigen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Zeit aus Parkdeck prüfen'));
      await t.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      Navigator.of(t.element(find.byType(DatePickerDialog))).pop();
      await t.pumpAndSettle();
      expect(find.text('Einfahrt in Hamburg wählen'), findsOneWidget);
      expect(find.textContaining('0 bestätigte Besuche'), findsOneWidget);
    },
  );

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
