import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/itinerary_page.dart';
import 'package:priobike/drive/visit_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/city_visit.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/parking_choice.dart';
import 'package:priobike/drive/parking_facility.dart';
import 'package:priobike/drive/parking_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

import 'door_page_test.dart' show sampleChoice;
import 'preview_platform.dart';

class _Local implements LocalDirections {
  LocalPolicy mode = LocalPolicy.local;
  @override
  Future<LocalPolicy> policy() async => mode;
  @override
  Future<List<Place>> search(String query, LatLng? near) async =>
      fail('search');
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async =>
      fail('route');
}

class _Routes extends RouteService {
  _Routes(http.Client client) : super(client: client);
  final requests = <List<Place>>[];
  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    expect(active?.call(), isTrue);
    requests.add(stops);
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'duration': 240,
          'geometry': {
            'coordinates': [
              [here.longitude, here.latitude],
              for (final p in stops) [p.point.longitude, p.point.latitude],
            ],
          },
        },
      ],
    });
    return (
      route: route,
      arrivals: [
        for (var i = 1; i <= stops.length; i++) route.offsetAtVertex(i),
      ],
    );
  }
}

class _Drive extends Drive {
  _Drive.withRoutes(RouteService routes)
    : super(services: routes, places: PlaceLibrary.memory());
  @override
  bool get located => here != null;
  _Drive(_Local store)
    : super(
        services: RouteService(offline: store),
        places: PlaceLibrary.memory(),
      );
  bool moving = false;
  @override
  bool get parked => !moving;
}

CityVisit _session(Drive drive, {Place? target, int minutes = 0, int? base}) {
  final sample = sampleChoice().roads.plan;
  final goal = target ?? sample.stops.last;
  final plan = PlannedTrip(
    route: sample.route,
    arrivals: sample.arrivals,
    stops: [goal],
    origin: sample.origin,
    customOrigin: true,
    preferences: drive.routePreferences,
  );
  return CityVisit(
    drive,
    plan,
    JourneyDraft([
      JourneyVisit(goal, minutes: minutes, basePause: base, locked: true),
    ]),
    drive.routing.revision,
  );
}

void main() {
  // Keep both routed walks on one fake clock. The routing pacer is shared
  // across requests, so this scenario runs apart from the charger tests.
  testWidgets(
    'parking reuses the verified route, visits and original door with both timed walks',
    (t) async {
      t.view.physicalSize = const Size(600, 1550);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      const original = Place(
        'Mein Termin',
        LatLng(53.5199, 10),
        originalName: 'Bibliothek',
        addressPoint: LatLng(53.52, 10),
      );
      const gate = LatLng(53.519, 10);
      const exit = LatLng(53.5192, 10);
      final platform = PreviewPlatform()..install();
      addTearDown(platform.remove);
      final fuel = const Place('Tankstelle', LatLng(53.51, 10)).asFuelStop();
      Future<void> tap(WidgetTester t, Finder item) async {
        await Scrollable.ensureVisible(t.element(item), alignment: .5);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      var walks = 0;
      final service = _Routes(
        MockClient((req) async {
          final outward = walks++ == 0;
          final line = [
            [10.0, exit.latitude],
            [10.0, 53.52],
          ];
          expect(req.url.host, 'routing.openstreetmap.de');
          expect(
            req.url.path,
            endsWith(
              outward
                  ? '10.000000,53.519200;10.000000,53.520000'
                  : '10.000000,53.520000;10.000000,53.519200',
            ),
          );
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'duration': outward ? 180 : 290,
                  'distance': 150,
                  'geometry': {
                    'coordinates': outward ? line : line.reversed.toList(),
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      final drive = _Drive.withRoutes(service)
        ..here = const LatLng(53.5, 10)
        ..accuracy = 4;
      addTearDown(drive.dispose);
      await t.pumpWidget(
        MaterialApp(theme: driveTheme(), home: const Scaffold()),
      );
      final result = Navigator.of(t.element(find.byType(Scaffold)))
          .push<PlannedTrip>(
            MaterialPageRoute(
              builder: (_) => ItineraryPage(drive, [fuel, original]),
            ),
          );
      await t.pumpAndSettle();
      Future<VisitTools> preview() async {
        await tap(t, find.text('Route ansehen'));
        await tap(t, find.byTooltip('Details anzeigen'));
        return t.widget<VisitTools>(find.byType(VisitTools));
      }

      final tools = await preview();
      expect(find.text('Parken am Ziel'), findsOneWidget);
      final nav = Navigator.of(t.element(find.byType(VisitTools)));
      final pending = nav.push<VisitChange>(
        MaterialPageRoute(
          builder: (_) => ParkingPage(
            tools.session,
            load: (p, {required current, parkRide = false}) async {
              expect(p, original.addressPoint);
              expect(current(), isTrue);
              return [
                ParkFacility(
                  const CityFeature(
                    'test',
                    {'name': 'Testgarage'},
                    {'position': gate},
                  ),
                  p,
                ),
              ];
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, '60');
      await tap(t, find.text('Parkhäuser suchen'));
      await tap(t, find.text('Zugänge und Kosten prüfen'));
      Future<void> point(String label, LatLng p) async {
        await tap(t, find.textContaining(label));
        await platform.send('loaded');
        platform.centre = [p.latitude, p.longitude];
        await t.pumpAndSettle();
        await tap(t, find.text('Punkt übernehmen'));
      }

      await point('Einfahrt ·', gate);
      await tap(t, find.text('Barrierefreien Weg selbst geprüft'));
      final accessible = find.widgetWithText(
        CheckboxListTile,
        'Barrierefreien Weg selbst geprüft',
      );
      expect(t.widget<CheckboxListTile>(accessible).value, isTrue);
      await point('Fußgängerausgang ·', exit);
      expect(t.widget<CheckboxListTile>(accessible).value, isFalse);
      await tap(
        t,
        find.text('Zugänge, Höhe sowie Ein- und Ausfahrtzeiten geprüft'),
      );
      final check = find.text('Straßen und Wege prüfen');
      await t.ensureVisible(check);
      await t.pumpAndSettle();
      await t.tap(check);
      await t.pump();
      await t.pump(const Duration(seconds: 2));
      await t.pump(const Duration(seconds: 2));
      expect(service.requests.length, 2);
      expect(
        walks,
        2,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data)
            .join(' '),
      );
      await t.pumpAndSettle();
      await tap(t, find.text('In die Auswahl aufnehmen'));
      expect(find.text('Testgarage'), findsOneWidget);
      await tap(t, find.text('Barrierefreier Weg bestätigt'));
      expect(find.text('Testgarage'), findsNothing);
      expect(find.text('Einfahrt als Autoziel übernehmen'), findsNothing);
      expect(find.text('Parkplätze vergleichen (0)'), findsOneWidget);
      await tap(t, find.text('1 ausgeblendet · Filter zurücksetzen'));
      expect(find.text('Parkplätze vergleichen (1)'), findsOneWidget);
      await tap(t, find.text('Einfahrt als Autoziel übernehmen'));
      final inputs = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      expect(t.widget<TextField>(inputs.at(1)).controller!.text, '3');
      expect(t.widget<TextField>(inputs.at(2)).controller!.text, '5');
      await t.enterText(inputs.first, '55');
      await tap(t, find.text('In die Planung übernehmen'));
      expect(find.textContaining('mindestens 63 Min.'), findsOneWidget);
      await t.enterText(inputs.first, '4');
      await tap(t, find.text('In die Planung übernehmen'));
      expect(find.byType(ParkingPage), findsNothing);
      final change = (await pending)!;
      expect(change.minutes, 12);
      expect(change.basePause, 0);
      expect(change.plan.stops.first, same(fuel));
      expect(change.plan.stops.first.fuelStop, isTrue);
      expect(change.plan.stops.last.addressPoint, original.addressPoint);
      expect(change.plan.stops.last.originalName, original.originalName);
      expect(change.plan.stops.last.point, gate);
      expect(change.plan.stops.last.parkingStop, isTrue);
      expect(change.plan.stops.last.chargingStop, isFalse);
      final checks = tools.session.drive.restChecks;
      expect(
        () => checks.checkVisitAccess(
          change.plan.stops.last,
          change.plan.route,
          0,
        ),
        throwsA(isA<RouteException>()),
      );
      checks.checkVisitAccess(Place('Manuell', gate), change.plan.route, 0);
      expect(
        () => checks.verify(
          PlannedTrip(
            route: change.plan.route,
            stops: change.plan.stops,
            origin: change.plan.origin,
            preferences: change.plan.preferences,
            arrivals: [change.plan.arrivals.first, 0],
          ),
        ),
        throwsA(isA<RouteException>()),
      );
      expect(change.plan.preserveGeometry, isTrue);
      tools.onChange(change);
      await t.pumpAndSettle();
      final planned = (await preview()).session;
      expect(planned.draft.extras, (parking: 4, walking: 3, reserve: 0));
      expect(planned.draft.visits.last.minutes, 12);
      expect(planned.draft.visits.last.basePause, 0);
      expect(planned.plan.route, same(change.plan.route));
      await tap(t, find.text('Starten'));
      expect(find.byType(ItineraryPage), findsNothing);
      final accepted = await result;
      expect(accepted!.route, same(change.plan.route));
      expect(accepted.stops.first, same(fuel));
      expect(service.requests, hasLength(2));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );

  test(
    'parking preserves base pause, rejects stale, special or mismatched visits and incomplete P+R legs',
    () {
      final drive = _Drive(_Local());
      addTearDown(drive.dispose);
      final sample = sampleChoice();
      final s = _session(drive, minutes: 57, base: 20);
      final now = DateTime.utc(2026, 1, 1);
      ParkingChoice candidate({bool rail = false, int stay = 120}) =>
          ParkingChoice(
            garage: ParkFacility(
              sample.garage.data,
              sample.garage.goal,
              parkRide: rail,
            ),
            entry: sample.entry,
            exit: sample.exit,
            checked: now,
            arrival: now.add(const Duration(minutes: 10)),
            station: rail ? sample.exit : null,
            stay: stay,
            roads: sample.roads,
            accessible: false,
            charger: false,
            userPrice: 500,
          );
      final offer = candidate();
      final change = offer.change(
        s,
        parking: 2,
        outbound: 6,
        back: 5,
        now: now,
      );
      expect(change.minutes, 33);
      expect(change.basePause, 20);
      expect(change.walking, 6);
      final stay = JourneyVisit(
        change.plan.stops.single,
        minutes: change.minutes,
        basePause: change.basePause,
      );
      final later = JourneySlot.fromLegs(
        JourneyDraft([
          stay,
          JourneyVisit(const Place('Danach', LatLng(53.56, 10))),
        ]),
        now,
        [60, 120],
      )!;
      expect(later.ready, now.add(const Duration(minutes: 36)));
      final rail = candidate(rail: true);
      expect(
        () => rail.change(s, parking: 2, outbound: 5, back: 5, now: now),
        throwsFormatException,
      );
      expect(
        rail.change(s, parking: 2, outbound: 14, back: 18, now: now).minutes,
        54,
      );
      expect(
        () => offer.change(s, parking: 2, outbound: 6, back: 4, now: now),
        throwsFormatException,
      );
      expect(
        () => candidate(
          stay: 32,
        ).change(s, parking: 2, outbound: 6, back: 5, now: now),
        throwsFormatException,
      );
      expect(
        () => offer.change(
          s,
          parking: 2,
          outbound: 6,
          back: 5,
          now: now.add(const Duration(seconds: 901)),
        ),
        throwsFormatException,
      );
      for (final goal in [
        Place('Tank', sample.entry, fuelStop: true),
        Place('Laden', sample.entry, chargingStop: true),
        Place('Rast', sample.entry, restStop: true),
      ]) {
        expect(_session(drive, target: goal).canPark, isFalse);
      }
      final other = _session(
        drive,
        target: const Place('Anderer Ort', LatLng(53.56, 10)),
      );
      expect(
        () => offer.change(other, parking: 2, outbound: 6, back: 5, now: now),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'a local-only policy suppresses network calls and movement expires all nested parking controls',
    (t) async {
      final store = _Local();
      final drive = _Drive(store);
      addTearDown(drive.dispose);
      final s = _session(drive);
      var calls = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: ParkingPage(
            s,
            load: (point, {required current, parkRide = false}) async {
              calls++;
              return [sampleChoice().garage];
            },
          ),
        ),
      );
      Future<void> tap(String label) async {
        final item = find.text(label);
        if (item.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            item,
            180,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await t.enterText(find.byType(TextField).first, '60');
      await tap('Parkhäuser suchen');
      expect(calls, 0);
      expect(find.textContaining('Offline.'), findsOneWidget);
      store.mode = LocalPolicy.none;
      await tap('Parkhäuser suchen');
      expect(calls, 1);
      await tap('Zugänge und Kosten prüfen');
      await t.scrollUntilVisible(
        find.text('Straßen und Wege prüfen'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Straßen und Wege prüfen'), findsOneWidget);
      drive.moving = true;
      drive.notifyListeners();
      drive.moving = false;
      drive.notifyListeners();
      await t.pumpAndSettle();
      expect(s.canPark, isFalse);
      expect(find.text('Straßen und Wege prüfen'), findsNothing);
      expect(find.textContaining('Bitte im Stand neu öffnen.'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Parkhäuser suchen'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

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
