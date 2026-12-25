import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/routes_api.dart';

const _origin = LatLng(53.5, 10.1);
const _goal = LatLng(53.6, 10.2);
const _direct = [_origin, _goal];
const _stops = [_origin, LatLng(53.55, 10.13), LatLng(53.56, 10.12), _goal];
const _route = {
  'duration': '90.125s',
  'staticDuration': '84s',
  'distanceMeters': 1234,
  'polyline': {'encodedPolyline': '??A?A?A?'},
};

Matcher _failure(String code) =>
    throwsA(isA<RoutesFailure>().having((e) => e.code, 'code', code));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const api = RoutesApi();
  const channel = MethodChannel('priocar/routes');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  late Object response;

  void reply(Object payload) {
    response = {'json': jsonEncode(payload)};
  }

  Map body() => calls.last.arguments as Map;

  setUp(() {
    calls.clear();
    reply({
      'routes': [_route],
    });
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return response;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('automatic use has distinct consent, status and cancellation', () async {
    response = true;
    expect(await api.legacy(), isTrue);
    expect(body(), {'legacy': true});
    response = false;
    expect(await api.saved(), isFalse);
    expect(body(), {'automatic': true});
    response = 'saved';
    expect(await api.setup(), 'saved');
    expect(calls.last.arguments, isNull);
    await api.cancel();
    expect(body(), {'automatic': true});
    response = 'deleted';
    expect(await api.delete(), isTrue);
    expect(body(), {'automatic': true});
    expect(calls.map((c) => c.method), [
      'saved',
      'saved',
      'setup',
      'cancel',
      'delete',
    ]);
  });

  test(
    'minimal traffic-aware request and high quality delta decoding',
    () async {
      reply({
        'routes': [
          {
            ..._route,
            'polyline': {'encodedPolyline': r'_p~iF~ps|U_ulLnnqC_mqNvxq`@'},
          },
        ],
      });
      final trip = (await api.compute(_direct)).single;
      expect(calls.single.method, 'computeRoutes');
      expect(body(), {
        'origin': {
          'location': {
            'latLng': {'latitude': 53.5, 'longitude': 10.1},
          },
        },
        'destination': {
          'location': {
            'latLng': {'latitude': 53.6, 'longitude': 10.2},
          },
        },
        'travelMode': 'DRIVE',
        'languageCode': 'de',
        'routingPreference': 'TRAFFIC_AWARE_OPTIMAL',
        'polylineQuality': 'HIGH_QUALITY',
      });
      expect(trip.points, const [
        LatLng(38.5, -120.2),
        LatLng(40.7, -120.95),
        LatLng(43.252, -126.453),
      ]);
      expect(trip.seconds, 90.125);
      expect(trip.referenceSeconds, 84);
      expect(trip.meters, 1234);
      expect(trip.traffic, isEmpty);
      expect(trip.toll, isNull);
    },
  );

  test(
    'traffic and tunnels share original indices, fuel and tolls remain per route',
    () async {
      const preferences = RoutePreferences(
        avoidTolls: true,
        avoidFerries: true,
        avoidHighways: true,
      );
      final departure = DateTime.now().add(const Duration(days: 1));
      reply({
        'routes': [
          {
            ..._route,
            'warnings': ['Baustelle'],
            'legs': [
              {'duration': '90.125s'},
            ],
            'routeLabels': ['DEFAULT_ROUTE', 'FUEL_EFFICIENT'],
            'travelAdvisory': {
              'speedReadingIntervals': [
                {'endPolylinePointIndex': 1, 'speed': 'NORMAL'},
                {
                  'startPolylinePointIndex': 1,
                  'endPolylinePointIndex': 2,
                  'speed': 'SLOW',
                },
                {
                  'startPolylinePointIndex': 2,
                  'endPolylinePointIndex': 3,
                  'speed': 'TRAFFIC_JAM',
                },
              ],
              'fuelConsumptionMicroliters': '1200300',
              'tollInfo': {
                'estimatedPrice': [
                  {'currencyCode': 'EUR', 'units': '7', 'nanos': 500000000},
                  {'currencyCode': 'CHF', 'units': '4'},
                ],
              },
            },
            'polylineDetails': {
              'tunnelInfo': [
                {
                  'tunnelPresence': 'EXISTS',
                  'polylinePointIndex': {'endIndex': 2},
                },
                {
                  'tunnelPresence': 'DOES_NOT_EXIST',
                  'polylinePointIndex': {'startIndex': 2, 'endIndex': 3},
                },
              ],
            },
          },
          {
            ..._route,
            'travelAdvisory': {'tollInfo': {}},
          },
        ],
      });
      final trips = await api.compute(
        _direct,
        preferences: preferences,
        alternatives: true,
        details: true,
        eco: true,
        engine: 'HYBRID',
        tolls: true,
        avoidTunnels: true,
        heading: 84.9,
        pickup: true,
        sideOfRoad: true,
        departure: departure,
        trafficModel: 'OPTIMISTIC',
      );
      expect(calls, hasLength(1));
      expect(body()['origin']['location']['heading'], 85);
      expect(body()['destination']['vehicleStopover'], isTrue);
      expect(body()['destination']['sideOfRoad'], isTrue);
      expect(body()['computeAlternativeRoutes'], isTrue);
      expect(body()['routeModifiers'], {
        'avoidTolls': true,
        'avoidFerries': true,
        'avoidHighways': true,
        'avoidTunnels': true,
        'vehicleInfo': {'emissionType': 'HYBRID'},
      });
      expect(body()['requestedReferenceRoutes'], ['FUEL_EFFICIENT']);
      expect(body()['extraComputations'], [
        'TRAFFIC_ON_POLYLINE',
        'TUNNEL_INFO_ON_POLYLINE',
        'FUEL_CONSUMPTION',
        'TOLLS',
      ]);
      expect(body()['departureTime'], departure.toUtc().toIso8601String());
      expect(body()['trafficModel'], 'OPTIMISTIC');
      final first = trips.first;
      expect(first.warnings, ['Baustelle']);
      expect(first.traffic.map((s) => (s.start, s.end, s.level)), [
        (0, 1, 0),
        (1, 2, 1),
        (2, 3, 2),
      ]);
      expect(first.tunnels.single.start, 0);
      expect(first.tunnels.single.end, 2);
      expect(first.eco, isTrue);
      expect(first.legSeconds, [90.125]);
      expect(first.toll, '7,50 EUR + 4,00 CHF');
      expect(first.fuelLitres, 1.2003);
      expect(trips.last.eco, isFalse);
      expect(trips.last.toll, 'Preis unbekannt');
      expect(trips.last.fuelLitres, isNull);
    },
  );

  test('optimization checks the whole permutation and leg count', () async {
    final candidate = {
      ..._route,
      'legs': [
        {'duration': '30s'},
        {'duration': '10s'},
        {'duration': '50.125s'},
      ],
      'optimizedIntermediateWaypointIndex': [1, 0],
    };
    reply({
      'routes': [candidate],
    });
    final trip = (await api.compute(
      _stops,
      alternatives: true,
      optimize: true,
      eco: true,
    )).single;
    expect(body()['routingPreference'], 'TRAFFIC_AWARE');
    expect(body()['optimizeWaypointOrder'], isTrue);
    expect(body()['computeAlternativeRoutes'], isNull);
    expect(body()['extraComputations'], isNull);
    expect(body()['requestedReferenceRoutes'], isNull);
    expect(body()['intermediates'], hasLength(2));
    expect(trip.order, [1, 0]);
    expect(trip.legSeconds, [30, 10, 50.125]);
    for (final patch in [
      {
        'optimizedIntermediateWaypointIndex': [1, 1],
      },
      {
        'optimizedIntermediateWaypointIndex': [0, 2],
      },
      {
        'optimizedIntermediateWaypointIndex': [0],
      },
      {'legs': []},
    ]) {
      reply({
        'routes': [
          {...candidate, ...patch},
        ],
      });
      await expectLater(
        api.compute(_stops, optimize: true),
        _failure('unavailable'),
      );
    }
  });

  test('send only recognized pass types with a toll price request', () async {
    const passes = ['JP_ETC', 'US_CA_FASTRAK', 'JP_ETC'];
    await api.compute(_direct, tollPasses: passes);
    expect(body()['routeModifiers'], isNull);
    await api.compute(_direct, tolls: true, tollPasses: passes);
    expect(body()['routeModifiers']['tollPasses'], ['JP_ETC', 'US_CA_FASTRAK']);
    await expectLater(
      api.compute(_direct, tolls: true, tollPasses: ['private account']),
      _failure('invalid'),
    );
    expect(calls, hasLength(2));
  });

  test(
    'shaping points do not create visits or incompatible reference routes',
    () async {
      reply({
        'routes': [
          {
            ..._route,
            'legs': [
              {'duration': '90s'},
            ],
          },
        ],
      });
      const prefs = RoutePreferences(shortest: true);
      final trip = (await api.compute(
        _stops,
        via: true,
        eco: true,
        preferences: prefs,
      )).single;
      expect(body()['requestedReferenceRoutes'], isNull);
      expect(body()['intermediates'][0]['via'], isTrue);
      expect(trip.legSeconds, [90]);
      reply({
        'routes': [
          _route,
          {..._route, 'distanceMeters': 1000},
        ],
      });
      expect(
        (await api.compute(_direct, preferences: prefs)).first.meters,
        1000,
      );
      expect(body()['requestedReferenceRoutes'], ['SHORTER_DISTANCE']);
    },
  );

  test('illegal requests never reach the bridge', () async {
    for (final request in [
      () => api.compute([]),
      () => api.compute([_origin, const LatLng(91, 0)]),
      () => api.compute([_origin, const LatLng(0, double.nan)]),
      () => api.compute(List.filled(28, _origin)),
      () => api.compute(_direct, heading: double.infinity),
      () => api.compute(_direct, trafficModel: 'INVALID'),
      () => api.compute(_direct, eco: true, engine: 'unsupported'),
      () => api.compute(_direct, departure: DateTime.utc(2000)),
      () => api.compute(_stops, optimize: true, via: true),
      () => api.compute(_stops, optimize: true, avoidTunnels: true),
      () => api.compute(_stops, optimize: true, trafficModel: 'OPTIMISTIC'),
    ]) {
      await expectLater(request(), _failure('invalid'));
    }
    await expectLater(
      api.matrix(_origin, List.filled(26, _goal)),
      _failure('invalid'),
    );
    expect(await api.matrix(_origin, []), isEmpty);
    expect(calls, isEmpty);
  });

  test(
    'matrix uses per-origin preferences and preserves unusable rows as gaps',
    () async {
      const valid = {
        'condition': 'ROUTE_EXISTS',
        'status': {},
        'duration': '34.5s',
      };
      reply([
        {...valid, 'destinationIndex': 3, 'duration': '60s'},
        {...valid, 'destinationIndex': 1, 'condition': 'ROUTE_NOT_FOUND'},
        valid,
        {
          ...valid,
          'destinationIndex': 2,
          'status': {'code': 3},
        },
        {
          ...valid,
          'destinationIndex': 4,
          'fallbackInfo': {'routingMode': 'FALLBACK_TRAFFIC_UNAWARE'},
        },
      ]);
      final results = await api.matrix(
        _origin,
        List.filled(6, _goal),
        preferences: const RoutePreferences(avoidTolls: true),
      );
      expect(calls.single.method, 'computeRouteMatrix');
      expect(body()['origins'].single['routeModifiers'], {'avoidTolls': true});
      expect(body()['destinations'], hasLength(6));
      expect(results, [34.5, null, null, 60, null, null]);
      reply([valid, valid]);
      await expectLater(api.matrix(_origin, _direct), _failure('unavailable'));
    },
  );

  test('reject malformed or traffic-unaware route responses', () async {
    for (final item in [
      {..._route, 'duration': '1234'},
      {..._route, 'duration': '-1s'},
      {..._route, 'distanceMeters': 0},
      for (final line in ['???', '??', '~~~~~~~?', '?? ??', '~~~~~??'])
        {
          ..._route,
          'polyline': {'encodedPolyline': line},
        },
    ]) {
      reply({
        'routes': [item],
      });
      await expectLater(api.compute(_direct), _failure('unavailable'));
    }
    reply({
      'routes': [_route],
      'fallbackInfo': {'routingMode': 'FALLBACK_TRAFFIC_UNAWARE'},
    });
    await expectLater(api.compute(_direct), _failure('unavailable'));
    response = {'json': '{'};
    await expectLater(api.compute(_direct), _failure('unavailable'));
  });

  test(
    'suppress bad optional annotations without inventing route information',
    () async {
      reply({
        'routes': [
          {
            ..._route,
            'travelAdvisory': {
              'tollInfo': {
                'estimatedPrice': [
                  {'currencyCode': 'EUR', 'units': '-3'},
                ],
              },
              'fuelConsumptionMicroliters': 'NaN',
              'speedReadingIntervals': [
                {'endPolylinePointIndex': 4, 'speed': 'TRAFFIC_JAM'},
              ],
            },
            'polylineDetails': {
              'tunnelInfo': [
                {
                  'tunnelPresence': 'EXISTS',
                  'polylinePointIndex': {'startIndex': 1, 'endIndex': 4},
                },
              ],
            },
          },
        ],
      });
      final trip = (await api.compute(_direct, details: true)).single;
      expect(trip.fuelLitres, isNull);
      expect(trip.toll, 'Preis unbekannt');
      expect(trip.traffic, isEmpty);
      expect(trip.tunnels, isEmpty);
    },
  );

  test(
    'only stable failure codes leave the client and no request is retried',
    () async {
      const statuses = {
        'denied': 'denied',
        'quota': 'limit',
        'missing': 'missing',
        'offline': 'offline',
        'cancelled': 'cancelled',
        'sensitive server message': 'unavailable',
      };
      for (final entry in statuses.entries) {
        response = entry.key;
        await expectLater(api.compute(_direct), _failure(entry.value));
      }
      expect(calls, hasLength(statuses.length));
    },
  );
}
