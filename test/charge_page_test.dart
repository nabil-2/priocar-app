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

class _Local implements LocalDirections {
  bool fails = false;
  @override
  Future<LocalPolicy> policy() async {
    if (fails) throw StateError('unavailable');
    return LocalPolicy.local;
  }

  @override
  Future<List<Place>> search(String query, LatLng? near) async =>
      throw StateError('unexpected');
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async =>
      throw StateError('unexpected');
}

void main() {
  test(
    'access to prior and final chargers is checked at the actual road positions',
    () async {
      final local = _Local();
      final d = Drive(
        services: RouteService(offline: local),
        places: PlaceLibrary.memory(),
      );
      addTearDown(d.dispose);
      const station = Place('Anschluss', LatLng(53.55, 10), chargingStop: true);
      const next = Place('Ziel', LatLng(53.56, 10), chargingStop: true);
      PlannedTrip plan({
        double side = 0,
        bool demo = false,
        bool fuel = false,
      }) {
        final route = DriveRoute.fromOsrm({
          'code': 'Ok',
          'routes': [
            {
              'duration': 90,
              'geometry': {
                'coordinates': [
                  [10, 53.54],
                  [10 + side, 53.55],
                  [10, 53.56],
                ],
              },
            },
          ],
        });
        return PlannedTrip(
          route: route,
          arrivals: [route.offsetAtVertex(1), route.totalMeters],
          stops: [fuel ? station.asFuelStop() : station, next],
          origin: route.points.first,
          customOrigin: true,
          preferences: d.routePreferences,
          demo: demo,
        );
      }

      final fresh = plan();
      expect(d.restChecks.verify(fresh).preserveGeometry, isTrue);
      expect(
        () => d.restChecks.verify(plan(side: .001)),
        throwsA(isA<RouteException>()),
      );
      expect(
        () => d.restChecks.checkChargingAccess(
          next,
          fresh.route,
          fresh.arrivals.first,
        ),
        throwsA(isA<RouteException>()),
      );
      expect(
        () => d.restChecks.checkChargingAccess(next, fresh.route, double.nan),
        throwsA(isA<RouteException>()),
      );
      CityVisit session(PlannedTrip p) => CityVisit(
        d,
        p,
        JourneyDraft([for (final stop in p.stops) JourneyVisit(stop)]),
        d.routing.revision,
      );
      final checked = session(fresh);
      expect(checked.available, isTrue);
      expect(checked.canReplace(0), isTrue);
      expect(session(plan(fuel: true)).canReplace(0), isFalse);
      expect(session(plan(demo: true)).available, isFalse);
      expect(await checked.online(() => true), isFalse);
      local.fails = true;
      expect(await checked.online(() => true), isFalse);
      await expectLater(
        checked.roads(1, next, next.point, () => true),
        throwsA(isA<RouteException>()),
      );
    },
  );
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
