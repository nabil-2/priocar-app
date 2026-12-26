import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/city_visit.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/parking_facility.dart';
import 'package:priobike/drive/parking_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

void main() {
  testWidgets('height and verified amenities do not assume available spaces', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = Drive(services: RouteService(), places: PlaceLibrary.memory());
    addTearDown(d.dispose);
    const target = Place('Museum', LatLng(53.55, 10));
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
      stops: const [target],
      origin: route.points.first,
      customOrigin: true,
      preferences: d.routePreferences,
    );
    final s = CityVisit(
      d,
      plan,
      JourneyDraft([JourneyVisit(target)]),
      d.routing.revision,
    );
    var count = 0;
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: ParkingPage(
          s,
          load: (point, {required current, parkRide = false}) async {
            count++;
            expect(current(), isTrue);
            return [
              for (final h in ['1.8', '2.1', ''])
                ParkFacility(
                  CityFeature(
                    h,
                    {'name': 'Ort $h', 'einfahrtshoehe_in_meter': h},
                    const {'position': LatLng(53.55, 10)},
                  ),
                  point,
                ),
            ];
          },
        ),
      ),
    );
    Future<void> tap(String label) async {
      final finder = find.text(label);
      await t.ensureVisible(finder);
      await t.pumpAndSettle();
      await t.tap(finder);
      await t.pumpAndSettle();
    }

    expect(count, 0);
    await t.enterText(find.byType(TextField).first, '120');
    await t.enterText(find.byType(TextField).last, '1,95');
    await tap('Parkhäuser suchen');
    expect(find.text('Ort 1.8'), findsNothing);
    expect(find.text('Ort 2.1'), findsOneWidget);
    expect(find.text('Ort '), findsOneWidget);
    await tap('Nur bekannte Höhe');
    expect(find.text('Ort '), findsNothing);
    await tap('Ladepunkt bestätigt');
    expect(find.textContaining('Keine passenden Anlagen'), findsOneWidget);
    expect(count, 1);
    await t.pumpWidget(const SizedBox());
  });
}
