import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/fuel_trip.dart';
import 'package:priobike/drive/itinerary_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/rest_access.dart';
import 'package:priobike/drive/rest_data.dart';
import 'package:priobike/drive/rest_search.dart';
import 'package:priobike/drive/route.dart';

const start = LatLng(53, 10);
const stops = [
  Place('Museum', LatLng(53.01, 10)),
  Place('Ziel', LatLng(53.05, 10)),
];
const site = Place('Wiese Ost', LatLng(53.03, 10.0015), restStop: true);
const area = RestArea(
  site,
  'Norden',
  18,
  {'Spielplatz'},
  [LatLng(53.03, 9.9985)],
);

class _Roads extends RouteService {
  int calls = 0;
  bool snap = false, useOffline = false, timed = true;
  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    calls++;
    final via = stops.contains(site);
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'offline': useOffline,
      'routes': [
        {
          if (timed) 'duration': via ? 400 : 350,
          'legs': [
            {
              'steps': [
                {
                  'maneuver': {
                    'type': 'depart',
                    'location': [10, 53],
                  },
                  'ref': via && !snap ? 'Rastplatz' : 'A 7',
                  'name': 'Stadtring',
                  if (timed) 'duration': via ? 400 : 350,
                },
              ],
            },
          ],
          'geometry': {
            'coordinates': [
              [10, 53],
              [10, 53.01],
              [10, 53.027],
              [via && !snap ? 10.0015 : 10, 53.03],
              [10, 53.033],
              [10, 53.05],
            ],
          },
        },
      ],
    });
    return (
      route: route,
      arrivals: [
        route.offsetAtVertex(1),
        if (via) route.offsetAtVertex(3),
        route.totalMeters,
      ],
    );
  }
}

class _Drive extends Drive {
  _Drive(_Roads service)
    : super(services: service, places: PlaceLibrary.memory()) {
    here = start;
  }
  @override
  bool get located => true;
}

void main() {
  test('an offline or untimed baseline is retried after recovery', () async {
    final roads = _Roads()..useOffline = true;
    final d = _Drive(roads);
    addTearDown(d.dispose);
    final journey = FuelJourney(d, stops);
    expect((await journey.baseline(() => true)).route.offline, isTrue);
    roads
      ..useOffline = false
      ..timed = false;
    expect((await journey.baseline(() => true)).route.seconds, isNull);
    roads.timed = true;
    final direct = await journey.baseline(() => true);
    expect(direct.route.seconds, isNotNull);
    expect((await journey.baseline(() => true)).route, same(direct.route));
    expect(roads.calls, 3);
  });

  test('a second plan must retain the checked access at the visit', () async {
    final roads = _Roads();
    final d = _Drive(roads);
    addTearDown(d.dispose);
    final journey = FuelJourney(d, stops);
    final trip = await journey.check(site, 1, () => true, rest: true);
    final checks = d.restChecks
      ..remember(trip.plan, trip.index, RestPass(trip.plan.route, trip.toStop));
    final revised = await journey.check(site, 1, () => true);
    expect(checks.verify(revised.plan).route, same(revised.plan.route));
    expect(checks.verify(revised.plan).preserveGeometry, isTrue);
    roads.snap = true;
    final changed = await journey.check(site, 1, () => true);
    expect(() => checks.verify(changed.plan), throwsA(isA<RouteException>()));
  });

  test(
    'a rest does not refuel and a reroute cannot replace its verified exit',
    () async {
      final roads = _Roads();
      final d = _Drive(roads);
      addTearDown(d.dispose);
      final initial = await d.planTrip(stops);
      expect(await d.startPlan(initial), isNull);
      final journey = FuelJourney(d, d.remainingStops, navigating: true);
      final trip = await journey.check(site, 1, () => true, rest: true);
      d.restChecks.remember(
        trip.plan,
        trip.index,
        RestPass(trip.plan.route, trip.toStop),
      );
      expect(trip.plan.route.station, isNull);
      expect(trip.plan.stops[1].fuelStop, isFalse);
      expect(await d.startPlan(trip.plan, countStart: false), isNull);
      expect(d.remainingStops, [stops.first, site, stops.last]);
      roads.snap = true;
      expect(await d.rerouteStops(), contains('Zufahrt'));
      expect(d.route, same(trip.plan.route));
      expect(d.remainingStops, [stops.first, site, stops.last]);
    },
  );

  testWidgets('the planner starts exactly the checked detour', (tester) async {
    final roads = _Roads();
    final d = _Drive(roads);
    addTearDown(d.dispose);
    PlannedTrip? accepted;
    await tester.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              child: const Text('Open'),
              onPressed: () async {
                accepted = await Navigator.push<PlannedTrip>(
                  context,
                  MaterialPageRoute(builder: (_) => ItineraryPage(d, stops)),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final entry = find.text('Rastplatz suchen');
    await tester.ensureVisible(entry);
    await tester.pumpAndSettle();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final ctx = tester.element(find.byType(RestSearch));
    final trip = await FuelJourney(
      d,
      stops,
    ).check(site, 1, () => true, rest: true);
    expect(roads.calls, 2);
    if (!ctx.mounted) fail('Search unexpectedly closed');
    d.restChecks.remember(
      trip.plan,
      trip.index,
      RestPass(trip.plan.route, trip.toStop),
    );
    Navigator.pop(ctx, trip);
    await tester.pumpAndSettle();
    expect(find.text('Wiese Ost'), findsOneWidget);
    expect(find.textContaining('Zufahrt wird erneut geprüft'), findsNothing);
    await tester.tap(find.text('Starten'));
    await tester.pumpAndSettle();
    expect(accepted, same(trip.plan));
    expect(roads.calls, 2);
  });

  for (final scenario in ['valid', 'snapped', 'expired', 'refresh', 'nearby']) {
    final snap = scenario == 'snapped';
    testWidgets('only a verified road detour can become a stop ($scenario)', (
      tester,
    ) async {
      final roads = _Roads()..snap = snap;
      final d = _Drive(roads);
      addTearDown(d.dispose);
      final navigating = scenario == 'nearby';
      if (navigating) {
        expect(await d.startPlan(await d.planTrip(stops)), isNull);
        roads.calls = 0;
      }
      int requests = 0;
      FuelTrip? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async {
                  result = await Navigator.push<FuelTrip>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RestSearch(
                        FuelJourney(d, stops, navigating: navigating),
                        load: (road, {required current}) async {
                          requests++;
                          expect(road, 'A7');
                          expect(current(), isTrue);
                          return RestData([area], true, d.now);
                        },
                      ),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        final finder = find.text(text);
        await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap('Open');
      await tester.enterText(find.byType(TextField), 'a 7');
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(roads.calls, 0);
      await tap('Rastplätze suchen');
      expect(roads.calls, 1);
      expect(requests, 1);
      expect(find.textContaining('Keine passende Anlage'), findsNothing);
      if (navigating) {
        await tester.drag(find.byType(ListView), const Offset(0, -180));
        await tester.pumpAndSettle();
      }
      expect(find.text('Wiese Ost'), findsOneWidget);
      await tap('Ladepunkt');
      expect(find.text('Wiese Ost'), findsNothing);
      await tap('Ladepunkt');
      expect(requests, 1);
      if (navigating) {
        await tester.drag(find.byType(ListView), const Offset(0, -250));
        await tester.pumpAndSettle();
      }
      await tap('Zufahrt und Umweg prüfen');
      expect(roads.calls, 2);
      if (navigating) {
        expect(find.text('Route mit Rast übernehmen'), findsOneWidget);
        d.progress = d.route!.progress(const LatLng(53.029, 10));
        d.notifyListeners();
        await tester.pumpAndSettle();
        expect(find.text('Route mit Rast übernehmen'), findsNothing);
        expect(find.textContaining('Position geändert'), findsOneWidget);
        expect(requests, 1);
        return;
      }
      expect(d.route, isNull);
      expect(result, isNull);
      if (scenario == 'expired' || scenario == 'refresh') {
        expect(find.text('Als Rast einfügen'), findsOneWidget);
        await tester.pump(const Duration(minutes: 10));
        await tester.pumpAndSettle();
        expect(find.text('Als Rast einfügen'), findsNothing);
        expect(find.textContaining('veraltet'), findsOneWidget);
        expect(requests, 1);
        if (scenario == 'expired') return;
        await tap('Rastplätze suchen');
        await tap('Zufahrt und Umweg prüfen');
        expect(requests, 2);
        expect(roads.calls, 4);
      }
      if (snap) {
        expect(find.textContaining('nicht eindeutig'), findsOneWidget);
        expect(find.text('Als Rast einfügen'), findsNothing);
      } else {
        await tap('Als Rast einfügen');
        expect(result!.plan.stops, [stops.first, site, stops.last]);
        expect(result!.index, 1);
        expect(result!.plan.preserveGeometry, isTrue);
      }
    });
  }
}
