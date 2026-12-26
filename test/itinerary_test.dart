import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route.dart';

const _start = LatLng(53, 10);
const _right = LatLng(53.001, 10);
const _middle = LatLng(53.002, 10);
const _left = LatLng(53.003, 10);
const _end = LatLng(53.004, 10);
const _stop = Place(
  'Büro, Nebenstraße 7',
  LatLng(53.0021, 10),
  originalName: 'Privater Ort',
  addressPoint: LatLng(53.005, 10.1),
);
const _goal = Place('Ziel', _end);
const _options = RoutePreferences(
  avoidHighways: true,
  avoidFerries: true,
  avoidTolls: true,
  shortest: true,
);

List<double> _xy(LatLng p) => [p.longitude, p.latitude];

Map<String, dynamic> _step(
  String type,
  LatLng at,
  int seconds, {
  String? side,
}) => {
  'duration': seconds,
  'name': 'Weg $seconds',
  'maneuver': {'type': type, 'location': _xy(at), 'modifier': ?side},
  if (side != null)
    'intersections': [
      {
        'location': _xy(at),
        'lanes': [
          for (final arrow in ['left', 'right'])
            {
              'indications': [arrow],
              'valid': arrow == side,
            },
        ],
      },
    ],
};

Map<String, dynamic> _leg(
  LatLng from,
  LatLng to, {
  LatLng? turn,
  bool second = false,
}) => {
  'distance': 220,
  'steps': [
    _step('depart', from, second ? 3 : 8),
    if (turn != null)
      _step('turn', turn, second ? 7 : 12, side: second ? 'left' : 'right'),
    _step('arrive', to, 0),
  ],
};

Map<String, dynamic> _data(
  List<LatLng> line,
  List<Map<String, dynamic>> legs, {
  required double meters,
  int? seconds,
}) => {
  'code': 'Ok',
  'routes': [
    {
      'geometry': {'type': 'LineString', 'coordinates': line.map(_xy).toList()},
      'distance': meters,
      'duration': seconds,
      'legs': legs,
    },
  ],
};

Map<String, dynamic> _online() => _data(
  [_start, _right, _middle, _left, _end],
  [
    _leg(_start, _middle, turn: _right),
    _leg(_middle, _end, turn: _left, second: true),
  ],
  meters: 440,
  seconds: 30,
);

Map<String, dynamic> _offline(int leg) {
  final second = leg == 1;
  final a = second ? _middle : _start;
  final turn = second ? _left : _right;
  final b = second ? _end : _middle;
  final steps = _leg(a, b, turn: turn, second: second)..remove('distance');
  return _data([a, turn, b], [steps], meters: 220, seconds: second ? 10 : 20);
}

class _Local implements ConfigurableDirections {
  LocalPolicy mode = LocalPolicy.local;
  final calls = <(LatLng, LatLng, RoutePreferences?)>[];
  Map<String, dynamic> Function(int) reply = _offline;
  @override
  Future<LocalPolicy> policy() async => mode;
  @override
  Future<List<Place>> search(String query, LatLng? near) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async {
    calls.add((here, destination, null));
    return reply(calls.length - 1);
  }

  @override
  Future<Map<String, dynamic>> configured(
    LatLng here,
    LatLng goal,
    RoutePreferences options,
  ) async {
    calls.add((here, goal, options));
    return reply(calls.length - 1);
  }
}

void _verify(
  ({DriveRoute route, List<double> arrivals}) trip, {
  required bool offline,
}) {
  final route = trip.route;
  expect(route.offline, offline);
  expect(route.points, [_start, _right, _middle, _left, _end]);
  expect(trip.arrivals, [closeTo(220, .001), route.totalMeters]);
  expect(() => trip.arrivals.clear(), throwsUnsupportedError);
  expect(route.totalMeters, closeTo(440, .001));
  expect(route.seconds, 30);
  expect(route.secondsAt(trip.arrivals.first), closeTo(20, .001));
  expect(route.projectionSteps.map((m) => m[3]), [
    'depart',
    'turn',
    'notification',
    'turn',
  ]);
  expect(route.projectionLanes.map((m) => m.first), [
    closeTo(110, .001),
    closeTo(330, .001),
  ]);
  final first = route.progress(_start);
  expect(first.type, 'turn');
  expect(first.guidance!.lanes.last.recommended, LaneArrow.right);
  expect(first.turnSeconds, closeTo(8, .001));
  final approaching = route.progress(_right);
  expect(approaching.instruction, 'Zwischenstopp · Büro');
  expect(approaching.turnMeters, closeTo(110, .001));
  expect(approaching.guidance, isNull);
  final leaving = route.progress(_middle);
  expect(leaving.street, 'Weg 3');
  expect(leaving.guidance!.lanes.first.recommended, LaneArrow.left);
  expect(leaving.remainingSeconds, closeTo(10, .001));
  expect(leaving.turnSeconds, closeTo(3, .001));
  expect(route.progress(_left).type, 'arrive');
  expect(route.progress(_end).instruction, 'Ziel erreicht');
}

void main() {
  RouteService service({
    LocalDirections? local,
    Map<String, dynamic> Function(Uri)? reply,
  }) {
    final routes = RouteService(
      offline: local,
      client: MockClient((req) async {
        if (reply == null) fail('Unexpected HTTP request');
        return http.Response(jsonEncode(reply(req.url)), 200);
      }),
    );
    addTearDown(routes.dispose);
    return routes;
  }

  test(
    'one ordered OSRM request, visits the selected entrance and does not send names',
    () async {
      final requests = <Uri>[];
      final routes = service(
        reply: (uri) {
          requests.add(uri);
          return _online();
        },
      );
      final goals = [_stop, _goal];
      final pending = routes.itinerary(_start, goals);
      goals.clear();
      _verify(await pending, offline: false);
      final uri = requests.single;
      expect(uri.host, 'routing.openstreetmap.de');
      expect(
        uri.path,
        endsWith('10.000000,53.000000;10.000000,53.002100;10.000000,53.004000'),
      );
      expect(uri.queryParameters, {
        'steps': 'true',
        'geometries': 'geojson',
        'overview': 'full',
      });
    },
  );

  test(
    'Valhalla receives all coordinates and avoidances without a waypoint lookup',
    () async {
      final requests = <Uri>[];
      final routes = service(
        reply: (uri) {
          requests.add(uri);
          return _online();
        },
      )..preferences = _options;
      _verify(await routes.itinerary(_start, [_stop, _goal]), offline: false);
      final uri = requests.single;
      expect(uri.host, 'valhalla1.openstreetmap.de');
      final args = jsonDecode(uri.queryParameters['json']!) as Map;
      expect(args['locations'], [
        for (final p in [_start, _stop.point, _end])
          {'lat': p.latitude, 'lon': p.longitude},
      ]);
      expect(args['costing_options'], {
        'auto': {'use_highways': 0, 'use_tolls': 0, 'use_ferry': 0},
      });
    },
  );

  test(
    'offline routes from snapped endpoint and preserves the original preferences throughout',
    () async {
      final local = _Local();
      final routes = service(local: local)..preferences = _options;
      local.reply = (leg) {
        routes.preferences = const RoutePreferences();
        return _offline(leg);
      };
      _verify(await routes.itinerary(_start, [_stop, _goal]), offline: true);
      expect(local.calls, [
        (_start, _stop.point, _options),
        (_middle, _end, _options),
      ]);
    },
  );

  test(
    'a sub-metre OSRM stop trim preserves the full road in both stop flows',
    () async {
      Map<String, dynamic> trimmed([String? mismatch]) {
        final data = _online();
        final row = data['routes'][0];
        final left = row['legs'][0]['steps'];
        final right = row['legs'][1]['steps'];
        final near = _xy(LatLng(mismatch == 'far' ? 53.00203 : 53.002004, 10));
        left[1]['geometry'] = {
          'coordinates': [_xy(mismatch == 'previous' ? _start : _right), near],
        };
        left[2]['maneuver']['location'] = near;
        right[0]['maneuver']['location'] = mismatch == 'joint'
            ? _xy(_middle)
            : near;
        right[0]['geometry'] = {
          'coordinates': [_xy(_middle), _xy(mismatch == 'next' ? _end : _left)],
        };
        if (mismatch == 'exact') {
          const x = LatLng(53.002, 10.0001);
          row['geometry']['coordinates'] = [
            _xy(_start),
            _xy(_right),
            _xy(x),
            near,
            _xy(x),
            _xy(_middle),
            _xy(_left),
            _xy(_end),
          ];
          left[1]['geometry'] = {
            'coordinates': [_xy(_right), _xy(x), near],
          };
        }
        if (mismatch == 'repeat') {
          const x = LatLng(53.002, 10.00025);
          row['geometry']['coordinates'] = [
            _start,
            _right,
            _middle,
            x,
            _middle,
            _left,
            _end,
          ].map(_xy).toList();
          left[1]['geometry'] = {
            'coordinates': [_xy(_right), _xy(x), near],
          };
        }
        data['waypoints'] = [
          {'location': _xy(_start)},
          {'location': mismatch == 'waypoint' ? _xy(_middle) : near},
          {'location': _xy(_end)},
        ];
        return data;
      }

      final payload = trimmed();
      final routes = service(reply: (_) => payload);
      final result = await routes.itinerary(_start, [_stop, _goal]);
      _verify(result, offline: false);
      expect(result.route.points[2], _middle);
      final via = await routes.viaStation(_start, _stop, _end, electric: false);
      expect(via.route.stationMeters, closeTo(220, .001));
      expect(via.route.points, result.route.points);
      final exact = service(reply: (_) => trimmed('exact'));
      final earlier = await exact.itinerary(_start, [_stop, _goal]);
      expect(earlier.arrivals.first, lessThan(220));
      for (final issue in [
        'far',
        'joint',
        'previous',
        'next',
        'waypoint',
        'repeat',
      ]) {
        final disconnected = service(reply: (_) => trimmed(issue));
        await expectLater(
          disconnected.itinerary(_start, [_stop, _goal]),
          throwsA(isA<RouteException>()),
          reason: issue,
        );
        if (issue == 'repeat') {
          await expectLater(
            disconnected.viaStation(_start, _stop, _end, electric: false),
            throwsA(isA<RouteException>()),
          );
        }
      }
    },
  );

  test(
    'disconnected online legs request a full offline itinerary, never a partial one',
    () async {
      final local = _Local()..mode = LocalPolicy.fallback;
      final routes = service(
        local: local,
        reply: (_) {
          final result = _online();
          result['routes'][0]['legs'][0]['steps'][2]['maneuver']['location'] =
              _xy(_right);
          return result;
        },
      );
      _verify(await routes.itinerary(_start, [_stop, _goal]), offline: true);
      expect(local.calls, [(_start, _stop.point, null), (_middle, _end, null)]);
    },
  );

  test(
    'an offline gap, badly snapped POI or remote final endpoint aborts the route',
    () async {
      for (final (leg, vertex, point) in [
        (1, 0, const LatLng(53.00203, 10)),
        (0, 2, const LatLng(53.0035, 10)),
        (1, 2, const LatLng(53.008, 10)),
        (0, 0, const LatLng(52.998, 10)),
      ]) {
        final local = _Local()
          ..reply = (i) {
            final data = _offline(i);
            if (leg == i) {
              data['routes'][0]['geometry']['coordinates'][vertex] = _xy(point);
            }
            return data;
          };
        await expectLater(
          service(local: local).itinerary(_start, [_stop, _goal]),
          throwsA(isA<RouteException>()),
        );
        expect(local.calls, hasLength(leg + 1));
      }
    },
  );

  test(
    'visits repeated stops in travel order and permits returning to the start',
    () async {
      const points = [_start, _middle, _end, _middle, _start];
      final routes = service(
        reply: (_) => _data(
          points,
          [
            for (int i = 1; i < points.length; i++)
              _leg(points[i - 1], points[i]),
          ],
          meters: 880,
          seconds: 32,
        ),
      );
      final trip = await routes.itinerary(_start, [
        for (final p in points.skip(1)) Place('Ziel', p),
      ]);
      expect(trip.arrivals, [
        for (var i = 1; i <= 4; i++) closeTo(220 * i, .001),
      ]);
      for (var i = 0; i < points.length; i++) {
        final status = trip.route.progress(points[i]);
        expect(status.meters, closeTo(880 - 220 * i, .001));
        expect(status.type, i < 3 ? 'notification' : 'arrive');
      }
    },
  );

  test(
    'one destination uses the normal route, nine keep all intermediate notices',
    () async {
      final local = _Local();
      final routes = service(local: local);
      final single = await routes.itinerary(_start, [_stop]);
      expect(single.arrivals, [single.route.totalMeters]);
      expect(single.route.projectionSteps, hasLength(2));
      local.calls.clear();
      final points = [for (int i = 0; i <= 9; i++) LatLng(53 + .002 * i, 10)];
      local.reply = (i) => _data(
        [points[i], points[i + 1]],
        [],
        meters: 220,
        seconds: i == 4 ? null : 10,
      );
      final full = await routes.itinerary(_start, [
        for (final p in points.skip(1)) Place('', p),
      ]);
      expect(full.arrivals, [
        for (int i = 1; i <= 9; i++) closeTo(220 * i, .001),
      ]);
      expect(full.route.projectionSteps, hasLength(8));
      expect(full.route.seconds, isNull);
      expect(full.route.secondsAt(110), isNull);
      expect(local.calls, hasLength(9));
    },
  );

  test(
    'invalid points and stop counts are rejected before contacting any provider',
    () async {
      final local = _Local();
      final routes = service(local: local);
      for (final goals in <List<Place>>[
        [],
        List.filled(10, _goal),
        [_goal, _goal],
        [const Place('Origin', _start)],
        [const Place('Invalid', LatLng(double.nan, 0)), _goal],
      ]) {
        await expectLater(
          routes.itinerary(_start, goals),
          throwsA(isA<RouteException>()),
        );
      }
      expect(local.calls, isEmpty);
    },
  );
}
