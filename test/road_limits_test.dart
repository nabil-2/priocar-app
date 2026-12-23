import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:priobike/drive/route.dart';

const center = LatLng(53.547504, 9.987369);
const line = r'{bhceBcjp`Rr@{KzC__@`Hiy@^mE';
Map<String, dynamic> edge(
  int? limit, {
  bool forward = true,
  String shape = line,
  bool conditional = false,
}) => {
  'distance': 18.2,
  'edge': {
    'forward': forward,
    'access': {'car': true},
    'speeds': {'default': 26},
  },
  'edge_info': {
    'shape': shape,
    'speed_limit': limit,
    if (conditional) 'conditional_speed_limits': [30],
  },
};

SpeedRoads roads(List<Map> list) => SpeedRoads.fromLocate([
  {'edges': list},
]);

void main() {
  test(
    'directed polyline6 edges keep posted speed separate from routing speeds',
    () {
      final hh = roads([edge(50), edge(30, forward: false)]);
      expect(hh.match(center, 5, 104), 50);
      expect(hh.match(center, 5, 280), 30);
      expect(hh.match(center, 5, null), isNull);
      expect(hh.match(center, 5, 198), isNull);
      expect(hh.match(center, 17, 104), isNull);
      expect(hh.match(const LatLng(53.548, 9.987), 5, 104), isNull);
      expect(roads([edge(50), edge(null)]).match(center, 4, 104), isNull);
      expect(
        roads([edge(50), edge(50, forward: false)]).match(center, 4, null),
        50,
      );
    },
  );

  test('bad, unlimited, conditional, and missing limits produce no sign', () {
    for (final value in [
      edge(0),
      edge(null),
      edge(255),
      edge(20, conditional: true),
      edge(50, shape: '???'),
      edge(50, shape: '~'),
    ]) {
      expect(roads([value]).match(center, 5, 104), isNull);
    }
  });

  test(
    'grid stays coarse and bounded across headings, long legs and repeated points',
    () {
      for (final course in [0.0, 90.0, 180.0, 270.0, 359.9]) {
        for (final path in [
          null,
          [center, center, const LatLng(53.65, 10)],
        ]) {
          final grid = RoadLimits.grid(center, path, course);
          expect(grid.length, inInclusiveRange(4, 14));
          expect(grid.toSet().length, grid.length);
          for (final p in grid) {
            expect(
              p.latitude * 1000,
              closeTo((p.latitude * 1000).round(), .00001),
            );
            expect(
              p.longitude * 1000,
              closeTo((p.longitude * 1000).round(), .00001),
            );
          }
        }
      }
    },
  );

  test('invalid GPS cannot initiate a route or nearby limit lookup', () {
    const bad = LatLng(double.nan, 10);
    expect(RoadLimits.grid(bad, null, null), isEmpty);
    expect(
      RoadLimits.grid(bad, [center, const LatLng(53.6, 10)], 104),
      isEmpty,
    );
  });

  test(
    'one request per patch, in-flight resets discard stale replies and limits expire',
    () async {
      final now = DateTime.utc(2026, 1, 1);
      var calls = 0;
      final requested = Completer<void>();
      final proceed = Completer<void>();
      final service = RouteService(
        client: MockClient((req) async {
          calls++;
          expect(req.url.path, '/locate');
          final args = jsonDecode(req.url.queryParameters['json']!) as Map;
          final rows = args['locations'] as List;
          expect(
            (rows.first as Map).keys,
            unorderedEquals(['lat', 'lon', 'radius']),
          );
          if (calls == 1) {
            requested.complete();
            await proceed.future;
          }
          return http.Response(
            jsonEncode([
              for (final _ in rows)
                {
                  'edges': [edge(50)],
                },
            ]),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      final cache = RoadLimits(service);
      final abandoned = cache.refresh(center, null, 104, now);
      await requested.future;
      expect(await cache.refresh(center, null, 104, now), isFalse);
      cache.reset();
      proceed.complete();
      expect(await abandoned, isFalse);
      expect(cache.match(center, 4, 104, now), isNull);
      expect(await cache.refresh(center, null, 104, now), isTrue);
      expect(cache.match(center, 4, 104, now), 50);
      expect(
        await cache.refresh(
          center,
          null,
          104,
          now.add(const Duration(minutes: 10)),
        ),
        isFalse,
      );
      expect(
        cache.match(center, 4, 104, now.add(const Duration(minutes: 15))),
        isNull,
      );
      expect(calls, 2);
      final before = now.subtract(const Duration(hours: 1));
      expect(cache.match(center, 4, 104, before), isNull);
      expect(await cache.refresh(center, null, 104, before), isTrue);
      expect(cache.match(center, 4, 104, before), 50);
      expect(calls, 3);
    },
  );
}
