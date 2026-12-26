import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/charge_page.dart';
import 'package:priobike/drive/charge_ports.dart';
import 'package:priobike/drive/city_visit.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

void main() {
  testWidgets(
    'a blocked port never becomes an offer and stale observations are excluded by filter',
    (t) async {
      final d = Drive(services: RouteService(), places: PlaceLibrary.memory());
      addTearDown(d.dispose);
      const target = Place('Laden', LatLng(53.55, 10));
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
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: ChargePage(
            s,
            load: (point, {required current}) async {
              expect(current(), isTrue);
              calls++;
              return [
                ChargePort(1, target, 'CCS', 'CHARGING', DateTime.now(), 15),
                ChargePort(
                  2,
                  target,
                  'CCS',
                  'AVAILABLE',
                  DateTime.utc(2020),
                  19,
                ),
              ];
            },
          ),
        ),
      );
      expect(calls, 0);
      await t.tap(find.text('Ladepunkte suchen'));
      await t.pumpAndSettle();
      expect(find.textContaining('Zuletzt belegt'), findsOneWidget);
      expect(find.text('Zum Laden dort parken'), findsNothing);
      await t.tap(find.text('Frei gemeldet'));
      await t.pumpAndSettle();
      expect(find.text('Keine passenden Ladepunkte.'), findsOneWidget);
      expect(calls, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
}
