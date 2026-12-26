import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/fuel.dart';
import 'package:priobike/drive/fuel_trip.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_fuel_stop.dart';
import 'package:shared_preferences/shared_preferences.dart';

const start = LatLng(53, 10);
const stop = Place('Station am Park', LatLng(53.03, 10));
const goal = Place('Endziel', LatLng(53.1, 10));

Map<String, dynamic> data({bool disconnected = false}) {
  Map<String, Object> step(String action, double lat, int seconds) => {
    'duration': seconds,
    'maneuver': {
      'type': action,
      'location': [10, lat],
    },
  };
  return {
    'code': 'Ok',
    'routes': [
      {
        'distance': 11100,
        'duration': 600,
        'geometry': {
          'coordinates': [
            [10, 53],
            [10, 53.03],
            [10, 53.1],
          ],
        },
        'legs': [
          {
            'distance': 3330,
            'steps': [step('depart', 53, 200), step('arrive', 53.03, 0)],
          },
          {
            'distance': 7770,
            'steps': [
              step('depart', disconnected ? 53.031 : 53.03, 400),
              step('arrive', 53.1, 0),
            ],
          },
        ],
      },
    ],
  };
}

class _Local implements LocalDirections {
  @override
  Future<LocalPolicy> policy() async => LocalPolicy.local;
  @override
  Future<List<Place>> search(String query, LatLng? near) =>
      throw StateError('No untyped place lookup');
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) =>
      throw StateError('No automatic route replacement');
}

class _Service extends RouteService {
  final direct = DriveRoute.fromOsrm(data());
  final via = DriveRoute.fromOsrm(data()..['routes'][0]['distance'] = 17100);
  int searches = 0, checks = 0, previews = 0;
  bool? requestedElectric;
  @override
  Future<List<Place>> stations(LatLng near, {required bool electric}) async {
    searches++;
    requestedElectric = electric;
    return [stop];
  }

  @override
  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    previews++;
    return direct;
  }

  @override
  Future<({DriveRoute route, double toStop})> viaStation(
    LatLng here,
    Place station,
    LatLng destination, {
    required bool electric,
    bool Function()? active,
  }) async {
    checks++;
    expect(station, stop);
    expect(destination, goal.point);
    return (route: via, toStop: 3330.0);
  }
}

class _Drive extends Drive {
  _Drive(RouteService service)
    : super(services: service, places: PlaceLibrary.memory()) {
    here = start;
  }
  @override
  bool get located => true;
  @override
  bool get speedKnown => true;
  @override
  bool get canCompare => parked && !working;
  @override
  double? vehicleRangeMeters = 8000;
  @override
  bool? vehicleElectric;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'only measured ranges and real roads trigger a warning, with a stated reserve',
    () {
      for (final range in [null, -1.0, double.nan, double.infinity]) {
        expect(needsFuelStop(range, 100000), isFalse);
      }
      expect(needsFuelStop(0, 0), isFalse);
      expect(needsFuelStop(0, 900), isTrue);
      expect(needsFuelStop(119999, 100000), isTrue);
      expect(needsFuelStop(120000, 100000), isFalse);
      expect(needsFuelStop(548000, 500000), isTrue);
    },
  );

  test(
    'a stop lies in the reachable route corridor, not just near the destination',
    () {
      final plan = FuelPlan([start, goal.point], 11100, 8000);
      expect(plan.center.latitude, closeTo(53.0346, .0001));
      expect(plan.center.longitude, closeTo(10, .00001));
      final hits = plan.nearby(const [
        Place('Other side', LatLng(53.03, 10.1)),
        Place('Too far', LatLng(53.07, 10)),
        stop,
        Place('Same forecourt', LatLng(53.03, 10.0001)),
      ]);
      expect(hits.single.place, stop);
      expect(hits.single.along, closeTo(3330, .1));
      expect(hits.single.offset, closeTo(0, .1));
      final dateline = FuelPlan(
        const [LatLng(0, 179.5), LatLng(0, -179.5)],
        110000,
        100000,
      );
      expect(dateline.center.longitude.abs(), greaterThan(179));
    },
  );

  test(
    'Photon receives one rounded point, results require actual matching public POI tags',
    () async {
      final calls = <Uri>[];
      final service = RouteService(
        client: MockClient((req) async {
          calls.add(req.url);
          Map<String, dynamic> feature(
            String kind,
            double lon, {
            String? access,
          }) => {
            'geometry': {
              'type': 'Point',
              'coordinates': [lon, 53.03],
            },
            'properties': {
              'osm_key': 'amenity',
              'osm_value': kind,
              'name': 'Park',
              'extra': {'access': access},
            },
          };
          return http.Response(
            jsonEncode({
              'features': [
                feature('restaurant', 10.001),
                feature('charging_station', 10.002),
                feature('fuel', 10.003, access: 'private'),
                feature('fuel', 10),
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      for (final _ in [0, 1]) {
        final result = await service.stations(
          const LatLng(53.034567, 10.00123),
          electric: false,
        );
        expect(result.single.point, stop.point);
      }
      final uri = calls.single;
      expect(uri.host, 'photon.komoot.io');
      expect(uri.path, '/reverse');
      expect(uri.queryParameters['include'], 'osm.amenity.fuel');
      expect(uri.queryParameters['lat'], '53.04');
      expect(uri.queryParameters['lon'], '10.00');
    },
  );

  test(
    'one OSRM request routes through the matching waypoint while keeping the final goal',
    () async {
      var broken = false;
      final service = RouteService(
        client: MockClient((req) async {
          expect(req.url.path.split(';'), hasLength(3));
          return http.Response(jsonEncode(data(disconnected: broken)), 200);
        }),
      );
      addTearDown(service.dispose);
      Future<({DriveRoute route, double toStop})> via() =>
          service.viaStation(start, stop, goal.point, electric: false);
      final result = await via();
      final route = result.route;
      expect(result.toStop, closeTo(3330, .1));
      expect(route.station, stop);
      expect(route.stationMeters, closeTo(3330, .1));
      expect(route.progress(start).instruction, 'Tankstopp · Station am Park');
      expect(route.progress(stop.point).meters, closeTo(7770, .1));
      expect(route.progress(goal.point).instruction, 'Ziel erreicht');
      broken = true;
      await expectLater(via(), throwsA(isA<RouteException>()));
    },
  );

  test(
    'a longer declared range never shifts the actual station maneuver',
    () async {
      final service = RouteService(
        client: MockClient((req) async {
          final response = data();
          final legs = response['routes'][0]['legs'];
          legs[0]['distance'] = 3430;
          legs[1]['distance'] = 7670;
          return http.Response(jsonEncode(response), 200);
        }),
      );
      final d = _Drive(service);
      addTearDown(d.dispose);
      final trip = await FuelJourney(d, [
        goal,
      ], preview: true).check(stop, 0, () => true);
      expect(trip.toStop, 3430);
      expect(trip.reachable(3400), isFalse);
      expect(trip.reachable(3500), isTrue);
      expect(trip.plan.arrivals.first, closeTo(3330, .1));
      expect(trip.plan.route.stationMeters, trip.plan.arrivals.first);
    },
  );

  test('offline mode never starts a station lookup or route request', () async {
    final service = RouteService(
      offline: _Local(),
      client: MockClient((_) async => throw StateError('Must stay offline')),
    );
    addTearDown(service.dispose);
    await expectLater(
      service.stations(start, electric: true),
      throwsA(isA<RouteException>()),
    );
    await expectLater(
      service.viaStation(start, stop, goal.point, electric: true),
      throwsA(isA<RouteException>()),
    );
  });

  for (final action in [
    'Direkt starten',
    'Route mit Stopp starten',
    'Abbrechen',
  ]) {
    testWidgets('a warning requires an explicit decision: $action', (t) async {
      final service = _Service();
      final drive = _Drive(service)
        ..working = true
        ..vehicleElectric = true;
      addTearDown(drive.dispose);
      await t.pumpWidget(
        MaterialApp(theme: driveTheme(), home: const Scaffold()),
      );
      final selected = showFuelStops(
        t.element(find.byType(Scaffold)),
        drive,
        start,
        goal,
        route: service.direct,
        warn: true,
      );
      await t.pumpAndSettle();
      expect(service.previews, 0);
      expect(service.searches, 0);
      expect(find.text('Tankstellen suchen'), findsNothing);
      Future<void> tap(String text) async {
        final finder = find.text(text);
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      if (action == 'Route mit Stopp starten') {
        await tap('Ladepunkte suchen');
        expect(service.requestedElectric, isTrue);
        expect(service.checks, 0);
        await tap(stop.name);
        expect(service.checks, 1);
        expect(find.text('6,0 km Umweg'), findsOneWidget);
        expect(drive.route, isNull);
      }
      await tap(action);
      expect(await selected, switch (action) {
        'Direkt starten' => same(service.direct),
        'Abbrechen' => isNull,
        _ => same(service.via),
      });
      expect(drive.destination, isNull);
      expect(drive.places.recent, isEmpty);
    });
  }
}
