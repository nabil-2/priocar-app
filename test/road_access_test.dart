import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route.dart';

const _home = LatLng(53.5, 10.0);
const _road = LatLng(53.5, 10.003);
const _end = LatLng(53.513, 10.003);
const _park = LatLng(53.513, 10.006);

List<double> _point(LatLng p) => [p.longitude, p.latitude];
Map<String, dynamic> _response({
  LatLng a = _road,
  LatLng b = _end,
  LatLng? snappedA = _road,
  LatLng? snappedB = _end,
}) => {
  'code': 'Ok',
  'routes': [
    {
      'geometry': {
        'type': 'LineString',
        'coordinates': [_point(a), _point(b)],
      },
    },
  ],
  'waypoints': [
    if (snappedA != null) {'location': _point(snappedA)},
    if (snappedB != null) {'location': _point(snappedB)},
  ],
};
http.Response _reply(Map<String, dynamic> value, [int code = 200]) =>
    http.Response(
      jsonEncode(value),
      code,
      headers: {'Content-Type': 'application/json'},
    );

class _Storage implements LocalDirections {
  LocalPolicy mode = LocalPolicy.local;
  int reads = 0;
  @override
  Future<LocalPolicy> policy() async => mode;
  @override
  Future<List<Place>> search(String query, LatLng? near) async => const [];
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async {
    reads++;
    return _response();
  }
}

void main() {
  test(
    'two gaps use the actual road endpoints, neither affects route length',
    () async {
      final network = RouteService(
        client: MockClient((_) async => _reply(_response())),
      );
      addTearDown(network.dispose);
      final route = await network.directions(_home, _park);
      expect(route.points, [_road, _end]);
      expect(route.totalMeters, inInclusiveRange(1440, 1450));
      final gaps = route.access(_home, _park);
      expect(gaps.start, (point: _home, road: _road));
      expect(gaps.end, (point: _park, road: _end));
      expect(gaps.wire.first, [53.5, 10.0, 53.5, 10.003]);
      expect(gaps.wire.last, [53.513, 10.006, 53.513, 10.003]);
      expect(route.access(_road, _end).wire, isEmpty);
      expect(route.access(null, const LatLng(52, 12)).wire, isEmpty);
    },
  );

  test(
    'NoSegment retries nearest same-provider roads in order and validates each drive',
    () async {
      final sent = <Uri>[];
      final network = RouteService(
        client: MockClient((request) async {
          final url = request.url;
          sent.add(url);
          expect(url.host, 'routing.openstreetmap.de');
          switch (sent.length) {
            case 1:
              return _reply({
                'code': 'NoSegment',
                'message': 'Could not find a matching segment for coordinate 0',
              }, 400);
            case 2:
              expect(
                url.path,
                '/routed-car/nearest/v1/driving/10.000000,53.500000',
              );
              expect(url.queryParameters['number'], '4');
              return _reply({
                'code': 'Ok',
                'waypoints': [
                  {'location': _point(_road)},
                  {
                    'location': [10.0007, 53.5],
                  },
                  {
                    'location': [10.0007, 53.5],
                  },
                  {
                    'location': [10.037, 53.5],
                  },
                ],
              });
            case 3:
              expect(
                url.path,
                contains('10.000700,53.500000;10.003000,53.513000'),
              );
              return _reply({'code': 'NoRoute'}, 400);
            default:
              expect(
                url.path,
                contains('10.003000,53.500000;10.003000,53.513000'),
              );
              return _reply(_response());
          }
        }),
      );
      addTearDown(network.dispose);
      final route = (await network.alternatives(_home, _end)).first;
      expect(route.points, [_road, _end]);
      expect(sent, hasLength(4));
      expect(sent.last.queryParameters['alternatives'], 'true');
    },
  );

  test(
    'a broken caller cannot poison the pacing queue of the next trip',
    () async {
      var sent = 0;
      final service = RouteService(
        client: MockClient((req) async {
          sent++;
          return _reply(_response());
        }),
      );
      addTearDown(service.dispose);
      await expectLater(
        service.directions(
          _home,
          _park,
          active: () => throw StateError('disposed'),
        ),
        throwsStateError,
      );
      expect((await service.directions(_home, _park)).points.first, _road);
      expect(sent, 1);
    },
  );

  for (final cancelAt in [1, 2]) {
    test(
      'abandoning a comparison at dispatch $cancelAt stops all pending lookups',
      () async {
        var active = true;
        final sent = <Uri>[];
        final network = RouteService(
          client: MockClient((req) async {
            sent.add(req.url);
            if (sent.length == cancelAt) active = false;
            if (sent.length == 1) {
              return _reply({
                'code': 'NoSegment',
                'message': 'coordinate 0',
              }, 400);
            }
            return _reply({
              'code': 'Ok',
              'waypoints': [
                {'location': _point(_road)},
              ],
            });
          }),
        );
        addTearDown(network.dispose);
        await expectLater(
          network.tripChoices(_home, [
            const Place('Wiese', _park),
          ], current: () => active),
          throwsA(isA<RouteException>()),
        );
        expect(sent, hasLength(cancelAt));
      },
    );
  }

  for (final first in [0, 1]) {
    test(
      'two unmatched endpoints in succession keep both matches (first $first)',
      () async {
        final calls = <Uri>[];
        final network = RouteService(
          client: MockClient((req) async {
            calls.add(req.url);
            final index = calls.length <= 2 ? first : 1 - first;
            if (calls.length == 1 || calls.length == 3) {
              expect(req.url.path, contains('/route/'));
              return _reply({
                'code': 'NoSegment',
                'message':
                    'Could not find a matching segment for coordinate $index',
              }, 400);
            }
            if (calls.length == 2 || calls.length == 4) {
              expect(req.url.path, contains('/nearest/'));
              expect(
                req.url.path,
                endsWith(
                  index == 0 ? '/10.000000,53.500000' : '/10.006000,53.513000',
                ),
              );
              return _reply({
                'code': 'Ok',
                'waypoints': [
                  {'location': _point(index == 0 ? _road : _end)},
                  {
                    'location': [10.010, 53.501],
                  },
                ],
              });
            }
            expect(
              req.url.path,
              endsWith('10.003000,53.500000;10.003000,53.513000'),
            );
            return _reply(_response());
          }),
        );
        addTearDown(network.dispose);
        final result = await network.directions(_home, _park);
        expect(result.points, [_road, _end]);
        expect(result.access(_home, _park).wire, hasLength(2));
        expect(calls, hasLength(5));
      },
    );
  }

  test(
    'a displaced destination triggers only its own nearest request',
    () async {
      final calls = <Uri>[];
      final network = RouteService(
        client: MockClient((request) async {
          calls.add(request.url);
          if (calls.length == 1) {
            return _reply({
              'code': 'NoSegment',
              'message': 'coordinate 1',
            }, 400);
          }
          if (calls.length == 2) {
            expect(request.url.path, endsWith('/10.006000,53.513000'));
            return _reply({
              'code': 'Ok',
              'waypoints': [
                {'location': _point(_end)},
              ],
            });
          }
          return _reply(_response());
        }),
      );
      addTearDown(network.dispose);
      expect((await network.directions(_road, _park)).points.last, _end);
      expect(calls, hasLength(3));
    },
  );

  test(
    'a remote segment without matching evidence cannot claim a distant address',
    () async {
      final invalid = [
        _response(snappedA: null),
        _response(snappedA: _home),
        _response(
          a: const LatLng(53.5, 10.04),
          snappedA: const LatLng(53.5, 10.04),
        ),
        _response(snappedB: _park),
      ];
      final network = RouteService(
        client: MockClient((_) async => _reply(invalid.removeLast())),
      );
      addTearDown(network.dispose);
      while (invalid.isNotEmpty) {
        await expectLater(
          network.directions(_home, _park),
          throwsA(isA<RouteException>()),
        );
      }
    },
  );

  test(
    'an unreachable intermediate stop or a service error cannot widen the search',
    () async {
      var calls = 0;
      final network = RouteService(
        client: MockClient((_) async {
          calls++;
          if (calls == 1) {
            return _reply({
              'code': 'NoSegment',
              'message': 'coordinate 1',
            }, 400);
          }
          return _reply({'code': 'NoSegment', 'message': 'coordinate 0'}, 429);
        }),
      );
      addTearDown(network.dispose);
      await expectLater(
        network.itinerary(_home, [
          const Place('Stopp', _road),
          const Place('Ziel', _park),
        ]),
        throwsA(isA<RouteException>()),
      );
      await expectLater(
        network.directions(_home, _park),
        throwsA(isA<RouteException>()),
      );
      expect(calls, 2);
    },
  );

  test(
    'Valhalla permits wider matching on outer endpoints only, preserving preferences',
    () async {
      final seen = <Map>[];
      final network = RouteService(
        client: MockClient((request) async {
          expect(request.url.host, 'valhalla1.openstreetmap.de');
          final options =
              jsonDecode(request.url.queryParameters['json']!) as Map;
          seen.add(options);
          if (seen.length == 1) {
            return _reply({'code': 'NoSegment', 'error_code': 171}, 400);
          }
          return _reply(_response());
        }),
      )..preferences = const RoutePreferences(avoidTolls: true);
      addTearDown(network.dispose);
      final route = await network.directions(_home, _park);
      expect(route.points, [_road, _end]);
      expect(seen, hasLength(2));
      expect(seen.first['costing_options'], seen.last['costing_options']);
      for (final point in seen.last['locations'] as List) {
        expect(point['radius'], 200);
      }
      final uri = network.preferences.directions(
        [_home, _road, _home, _park],
        false,
        widen: true,
      );
      final stops =
          jsonDecode(uri.queryParameters['json']!)['locations'] as List;
      expect(stops.map((p) => p['radius']), [200, null, null, 200]);
    },
  );

  test('a switch to local mode also prevents queued nearest calls', () async {
    final store = _Storage();
    var calls = 0;
    final network = RouteService(
      offline: store,
      client: MockClient((_) async {
        calls++;
        store.mode = LocalPolicy.local;
        return _reply({'code': 'NoSegment', 'message': 'coordinate 0'}, 400);
      }),
    );
    addTearDown(network.dispose);
    expect((await network.directions(_home, _park)).offline, isTrue);
    expect(calls, 0);
    store.mode = LocalPolicy.fallback;
    expect((await network.directions(_home, _park)).offline, isTrue);
    expect(calls, 1);
    expect(store.reads, 2);
  });

  test('changing the driving profile supersedes road lookups', () async {
    var calls = 0;
    late RouteService network;
    network = RouteService(
      client: MockClient((_) async {
        calls++;
        network.preferences = const RoutePreferences(shortest: true);
        return _reply({'code': 'NoSegment', 'message': 'coordinate 0'}, 400);
      }),
    );
    addTearDown(network.dispose);
    await expectLater(
      network.directions(_home, _park),
      throwsA(isA<RouteException>()),
    );
    expect(calls, 1);
  });
}
