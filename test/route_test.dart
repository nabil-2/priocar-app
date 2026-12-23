import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:priobike/drive/route.dart';

const start = LatLng(53.5, 10);
const end = LatLng(53.501, 10.002);
const intersection = LatLng(53.501, 10);

Map<String, dynamic> _route({List? coordinates, List? steps}) => {
  'code': 'Ok',
  'routes': [
    {
      'geometry': {
        'type': 'LineString',
        'coordinates':
            coordinates ??
            [
              [10, 53.5000],
              [10, 53.5005],
              [10, 53.5010],
              [10.002, 53.5010],
            ],
      },
      'legs': [
        {
          'steps':
              steps ??
              [
                _step('depart', 'Lange Straße', [10, 53.5]),
                _step('new name', 'Alte Straße', [10, 53.5005], 'straight'),
                _step('turn', 'Markt', [10, 53.501], 'right'),
                _step('arrive', '', [10.002, 53.501]),
              ],
        },
      ],
    },
  ],
};

Map _step(
  String type,
  String street,
  List location, [
  String? modifier,
  int? exit,
]) => {
  'name': street,
  'maneuver': {
    'type': type,
    'location': location,
    'modifier': ?modifier,
    'exit': ?exit,
  },
};

http.Response _json(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

void main() {
  test('a projected route snapshot stays valid after a distant GPS jump', () {
    final route = DriveRoute.fromOsrm(
      _route(
        coordinates: List.generate(1000, (i) => [10, 53.5 + i * .0001]),
        steps: [],
      ),
    );
    final first = route.progress(const LatLng(53.50005, 10));
    final later = route.progress(route.points[850]);
    expect(later.offRoute, isFalse);
    expect(later.remaining, route.points.skip(850));
    expect(first.remaining.first.latitude, closeTo(53.50005, 1e-8));
    expect(first.remaining.skip(1), route.points.skip(1));
    expect(first.remaining.last, route.points.last);
  });

  test('a collection of separate points is not a drivable line', () {
    final response = _route();
    response['routes'][0]['geometry']['type'] = 'MultiPoint';
    expect(() => DriveRoute.fromOsrm(response), throwsA(isA<RouteException>()));
  });

  test('missing or inconsistent distances use the full overview geometry', () {
    for (final total in [double.minPositive, 1, 200000, double.infinity]) {
      final response = _route();
      response['routes'][0]['distance'] = total;
      final first = DriveRoute.fromOsrm(response).progress(start);
      expect(first.meters, closeTo(244, 2));
      expect(first.turnMeters, closeTo(111, 1));
    }
  });

  test('travel times use only valid OSRM durations and on-route progress', () {
    for (final duration in [null, 0, -1, double.nan, double.infinity, '60']) {
      final response = _route();
      if (duration != null) response['routes'][0]['duration'] = duration;
      final progress = DriveRoute.fromOsrm(response).progress(start);
      expect(progress.remainingSeconds, isNull);
      expect(progress.turnSeconds, isNull);
    }
    final response = _route();
    response['routes'][0]['duration'] = 60;
    final route = DriveRoute.fromOsrm(response);
    final before = route.progress(start);
    final after = route.progress(intersection);
    expect(before.remainingSeconds, 60);
    expect(after.remainingSeconds, closeTo(60 - before.turnSeconds!, .001));
    expect(after.type, 'arrive');
    final lost = route.progress(const LatLng(53.6, 10));
    expect(lost.offRoute, isTrue);
    expect(lost.remainingSeconds, isNull);
    expect(lost.turnSeconds, isNull);
    expect(lost.type, isEmpty);
  });

  test(
    'Photon search is explicit, coarse, UTF-8, deduplicated and cached',
    () async {
      var count = 0;
      final service = RouteService(
        client: MockClient((req) async {
          count++;
          expect(req.headers['User-Agent'], contains('de.nabil.priocar'));
          expect(
            req.headers['User-Agent'],
            contains('https://github.com/nabil-2/priocar-app'),
          );
          expect(req.url.host, 'photon.komoot.io');
          expect(req.url.queryParameters, containsPair('q', 'Bücherei & Café'));
          expect(req.url.queryParameters, containsPair('lat', '53.5'));
          expect(req.url.queryParameters, containsPair('lon', '10.0'));
          const feature = {
            'geometry': {
              'coordinates': [10.002, 53.501],
            },
            'properties': {
              'name': 'Bücherei',
              'street': 'Mühlenstraße',
              'housenumber': '15a',
              'city': 'Hamburg',
              'postcode': '20000',
              'countrycode': 'DE',
            },
          };
          return _json({
            'features': [
              null,
              {},
              {
                'geometry': {
                  'coordinates': [10, 200],
                },
                'properties': {'name': 'Fehler'},
              },
              feature,
              feature,
            ],
          });
        }),
      );
      addTearDown(service.dispose);
      expect(await service.search(' ', null), isEmpty);
      expect(count, 0);
      final calls = await Future.wait([
        service.search(' Bücherei  & Café  ', end),
        service.search('Bücherei & Café', start),
      ]);
      final results = await service.search('Bücherei & Café', end);
      expect(count, 1);
      expect(calls.first, same(results));
      expect(results.single.name, 'Bücherei, Mühlenstraße 15a, 20000 Hamburg');
      expect(results.single.point, end);
    },
  );

  test(
    'invalid HTTP response does not stick and repeat requests are paced',
    () async {
      final timer = Stopwatch();
      final service = RouteService(
        client: MockClient((req) async {
          if (!timer.isRunning) {
            timer.start();
            return http.Response('<html>bad gateway</html>', 200);
          }
          expect(timer.elapsedMilliseconds, greaterThanOrEqualTo(1000));
          return _json({'features': []});
        }),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.search('Hamburg', null),
        throwsA(isA<RouteException>()),
      );
      expect(await service.search('Hamburg', null), isEmpty);
    },
  );

  test(
    'requests full OSRM driving geometry in longitude,latitude order',
    () async {
      final service = RouteService(
        client: MockClient((req) async {
          expect(req.url.host, 'routing.openstreetmap.de');
          expect(
            req.url.path,
            '/routed-car/route/v1/driving/10.000000,53.500000;10.002000,53.501000',
          );
          expect(req.url.queryParameters, {
            'steps': 'true',
            'geometries': 'geojson',
            'overview': 'full',
          });
          final data = _route();
          data['routes'][0]['distance'] = 243.0;
          return _json(data);
        }),
      );
      addTearDown(service.dispose);
      final route = await service.directions(start, end);
      expect(route.points.first, start);
      expect(route.points.last, end);
      expect(route.progress(start).meters, closeTo(243, 0.1));
    },
  );

  test(
    'errors are localized and do not expose the requested location',
    () async {
      final service = RouteService(
        client: MockClient((req) async {
          throw http.ClientException('Network error', req.url);
        }),
      );
      await expectLater(
        service.directions(start, end),
        throwsA(
          isA<RouteException>().having(
            (e) => e.message,
            'error',
            startsWith('Verbindung'),
          ),
        ),
      );
      await expectLater(
        service.directions(const LatLng(double.nan, 0), end),
        throwsA(isA<RouteException>()),
      );
      service.dispose();
      await expectLater(service.search('Berlin', null), throwsStateError);
    },
  );

  test('progress projects onto the current road and skips name changes', () {
    final route = DriveRoute.fromOsrm(_route());
    final first = route.progress(const LatLng(53.50025, 10.00005));
    expect(first.remaining.first.latitude, closeTo(53.50025, 1e-8));
    expect(first.remaining.first.longitude, 10);
    expect(first.street, 'Lange Straße');
    expect(first.instruction, 'Rechts abbiegen · Markt');
    expect(first.turnMeters, closeTo(83.5, 1));
    expect(first.offRoute, isFalse);
    final next = route.progress(const LatLng(53.5007, 10));
    expect(next.street, 'Alte Straße');
    expect(next.turnMeters, closeTo(33.4, 1));
    final corner = route.progress(intersection);
    expect(corner.remaining, [intersection, end]);
    expect(corner.street, 'Markt');
    expect(corner.instruction, 'Ziel voraus');
    expect(corner.turnMeters, closeTo(132.4, 1));
    final last = route.progress(end);
    expect(last.meters, closeTo(0, 0.01));
    expect(last.instruction, 'Ziel erreicht');
    expect(last.remaining, [end]);
  });

  test(
    'jitter cannot reverse progress and off-route fixes do not advance it',
    () {
      final route = DriveRoute.fromOsrm(_route());
      final near = route.progress(const LatLng(53.50075, 10));
      final drift = route.progress(const LatLng(53.50069, 10));
      expect(drift.meters, closeTo(near.meters, 0.01));
      expect(drift.offRoute, isFalse);
      final missed = route.progress(const LatLng(53.502, 10.002));
      expect(missed.offRoute, isTrue);
      expect(missed.instruction, 'Route verlassen');
      final back = route.progress(const LatLng(53.5008, 10));
      expect(back.offRoute, isFalse);
      expect(back.turnMeters, closeTo(22.26, 1));
    },
  );

  test(
    'measured course disambiguates a close return path without guessing at rest',
    () {
      DriveRoute loop() => DriveRoute.fromOsrm(
        _route(
          coordinates: [
            [10, 53.5000],
            [10, 53.5005],
            [10.0001, 53.5005],
            [10.0001, 53.5000],
          ],
          steps: [],
        ),
      );
      // The GPS fix is six metres east of our northbound leg, almost on
      // top of the southbound return leg. A wrong snap cannot be undone.
      const fix = LatLng(53.50015, 10.00009);
      final north = loop();
      expect(north.progress(fix, course: 359).meters, greaterThan(90));
      expect(
        north.progress(const LatLng(53.50025, 10), course: 2).meters,
        greaterThan(80),
      );
      expect(loop().progress(fix, course: 180).meters, lessThan(20));
      expect(loop().progress(fix).meters, lessThan(20));
      expect(loop().progress(fix, course: double.nan).meters, lessThan(20));
      expect(
        loop().progress(fix, course: 0).remaining.first.longitude,
        closeTo(10, .000001),
      );
    },
  );

  test('a second pass through a junction retains its own turn', () {
    final route = DriveRoute.fromOsrm(
      _route(
        coordinates: [
          [10, 53.5],
          [10, 53.501],
          [10.002, 53.501],
          [10.002, 53.502],
          [10, 53.502],
          [10, 53.501],
          [9.998, 53.501],
        ],
        steps: [
          _step('depart', 'A', [10, 53.5]),
          _step('turn', 'B', [10, 53.501], 'right'),
          _step('roundabout', 'C', [10, 53.501], 'right', 2),
        ],
      ),
    );
    expect(route.progress(start).instruction, 'Rechts abbiegen · B');
    final first = route.progress(intersection);
    expect(first.instruction, 'Im Kreisverkehr die 2. Ausfahrt nehmen · C');
    expect(first.turnMeters, greaterThan(450));
    route.progress(end);
    route.progress(const LatLng(53.502, 10.002));
    route.progress(const LatLng(53.502, 10));
    final second = route.progress(intersection);
    expect(second.street, 'C');
    expect(second.meters, closeTo(132, 2));
  });

  test('unusable routes fail while missing instructions remain usable', () {
    for (final data in [
      <String, dynamic>{'code': 'NoRoute'},
      <String, dynamic>{'code': 'Ok', 'routes': []},
      _route(
        coordinates: [
          [10, 53.5],
          [10, 53.5],
        ],
      ),
      _route(
        coordinates: [
          [10, 53.5],
          null,
          [10, 53.501],
        ],
      ),
      _route(
        coordinates: [
          [10, 53.5],
          [10, 91],
        ],
      ),
    ]) {
      expect(() => DriveRoute.fromOsrm(data), throwsA(isA<RouteException>()));
    }
    final route = DriveRoute.fromOsrm(
      _route(
        steps: [
          null,
          {},
          {
            'maneuver': {'type': 'turn'},
          },
        ],
      ),
    );
    final progress = route.progress(start);
    expect(progress.street, isEmpty);
    expect(progress.turnMeters, progress.meters);
    expect(progress.meters, greaterThan(200));
  });

  test('longitude wrap follows the short path across the date line', () {
    final route = DriveRoute.fromOsrm(
      _route(
        coordinates: [
          [179.999, 0],
          [179.999, 0],
          [-179.999, 0],
        ],
        steps: [],
      ),
    );
    final midpoint = route.progress(const LatLng(0, 180));
    expect(midpoint.offRoute, isFalse);
    expect(midpoint.remaining.first.longitude.abs(), closeTo(180, 0.00001));
    expect(midpoint.meters, closeTo(111.3, 0.1));
    expect(route.points, hasLength(2));
  });

  test('a 429 response is surfaced without automatic retries', () async {
    var count = 0;
    final service = RouteService(
      client: MockClient((req) async {
        count++;
        return http.Response('', 429);
      }),
    );
    addTearDown(service.dispose);
    await expectLater(
      service.directions(start, end),
      throwsA(
        isA<RouteException>().having(
          (e) => e.message,
          'error',
          contains('später'),
        ),
      ),
    );
    expect(count, 1);
  });

  test(
    'the turn at the second visit is matched to its own geometry and time',
    () {
      final path = [
        [10, 53.5],
        [10, 53.501],
        [10, 53.502],
        [10.002, 53.502],
        [10.002, 53.501],
        [10, 53.501],
        [9.998, 53.501],
      ];
      final route = DriveRoute.fromOsrm(
        _route(
          coordinates: path,
          steps: [
            _step('depart', 'A', path.first)
              ..['duration'] = 60
              ..['geometry'] = {
                'type': 'LineString',
                'coordinates': path.take(6).toList(),
              },
            _step('turn', 'B', path[5], 'left')..['duration'] = 30,
          ],
        )..['routes'][0]['duration'] = 90,
      );
      final first = route.progress(intersection);
      expect(first.street, 'A');
      expect(first.instruction, 'Links abbiegen · B');
      expect(first.turnMeters, greaterThan(450));
      expect(first.turnSeconds, greaterThan(40));
      expect(route.projectionSteps.last.first, greaterThan(560));
    },
  );

  test(
    'a valid line in the wrong city cannot become the requested route',
    () async {
      final service = RouteService(
        client: MockClient((_) async => _json(_route())),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.directions(start, const LatLng(53.6, 10.22)),
        throwsA(isA<RouteException>()),
      );
      await expectLater(
        service.directions(const LatLng(53.6, 10.22), end),
        throwsA(isA<RouteException>()),
      );
    },
  );

  test('a displaced first alternative leaves valid offers available', () async {
    final data = _route();
    final lost = _route(
      coordinates: [
        [10, 53.5],
        [10, 54.0],
      ],
      steps: [],
    );
    data['routes'].insert(0, lost['routes'].first);
    final service = RouteService(client: MockClient((_) async => _json(data)));
    addTearDown(service.dispose);
    final choices = await service.alternatives(start, end);
    expect(choices.single.points.last, end);
  });

  test(
    'a completed empty suggestion can be retried on explicit submit',
    () async {
      var count = 0;
      final service = RouteService(
        client: MockClient(
          (_) async => _json({
            'features': [
              if (count++ > 0)
                {
                  'properties': {'name': 'Hafen'},
                  'geometry': {
                    'coordinates': [10, 53.5],
                  },
                },
            ],
          }),
        ),
      );
      addTearDown(service.dispose);
      expect(
        await service.suggest('Hafen', start, isCurrent: () => true),
        isEmpty,
      );
      expect((await service.search('Hafen', start)).single.name, 'Hafen');
      expect(count, 2);
    },
  );
}
