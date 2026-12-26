import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/route.dart';

const _origin = LatLng(53.5, 10);
const _a = Place('Museum', LatLng(53.51, 10));
const _b = Place('Kiosk', LatLng(53.52, 10));
const _c = Place('Termin', LatLng(53.53, 10));
const _d = Place('Ziel', LatLng(53.54, 10));

void main() {
  final now = DateTime(2026, 12, 25, 7, 30);
  DateTime after(int minutes) => now.add(Duration(minutes: minutes));

  test(
    'a later trip can have the least driving but still arrive later',
    () async {
      final departures = <DateTime>[];
      final result = await sampleDepartures(
        JourneyDraft([JourneyVisit(_d)]),
        now,
        (at) async {
          departures.add(at);
          return [
            at == now
                ? 2100
                : at == after(15)
                ? 1560
                : 1800,
          ];
        },
      );
      expect(departures, [now, after(15), after(30)]);
      expect(result!.earliest.ready, after(35));
      expect(result.shortest.ready, after(41));
      expect(result.latest, isNull);
    },
  );

  test(
    'work backwards from a deadline with at most two actual refinements',
    () async {
      final times = <DateTime>[];
      final result = await sampleDepartures(
        JourneyDraft(
          [JourneyVisit(_a, minutes: 5), JourneyVisit(_b)],
          extras: (parking: 5, walking: 10, reserve: 15),
          deadline: after(120),
        ),
        now,
        (at) async {
          times.add(at);
          return [600, at == after(55) ? 1500 : 1200];
        },
      );
      expect(times, [now, after(15), after(30), after(55), after(50)]);
      expect(result!.latest?.departure, after(50));
      expect(result.latest?.arrivals, [after(60), after(85)]);
      expect(result.latest?.ready, after(100));
      expect(result.fits(result.slots.last), isFalse);
    },
  );

  test(
    'no past departure or invented time when an appointment is at risk',
    () async {
      final draft = JourneyDraft([JourneyVisit(_a)], deadline: after(10));
      final result = await sampleDepartures(draft, now, (at) async => [900]);
      expect(result!.slots, hasLength(3));
      expect(result.latest, isNull);
      var calls = 0;
      expect(
        await sampleDepartures(
          draft,
          now,
          (at) async => ++calls == 1 ? [900] : null,
        ),
        isNull,
      );
      expect(calls, 2);
      for (final invalid in <List<double>>[
        [],
        [double.infinity],
        [-1],
        [0],
        [1, 2],
      ]) {
        expect(JourneySlot.fromLegs(draft, now, invalid), isNull);
      }
    },
  );

  test('arrivals cross midnight and add dwell once per intermediate visit', () {
    final start = DateTime(2026, 12, 31, 23, 55);
    final visits = JourneyDraft([
      JourneyVisit(_a, minutes: 5),
      JourneyVisit(_b, minutes: 10),
      JourneyVisit(_a, minutes: 50),
    ]);
    final slot = JourneySlot.fromLegs(visits, start, [300.1, 299.8, 60.1])!;
    expect(slot.arrivals, [
      DateTime(2027, 1, 1, 0, 0, 1),
      DateTime(2027, 1, 1, 0, 10),
      DateTime(2027, 1, 1, 0, 21),
    ]);
    expect(slot.ready, slot.arrivals.last);
    expect(slot.driving, const Duration(minutes: 11));
  });

  test(
    'optimize independent groups between locks, preserving repeat visits',
    () async {
      final visits = [
        JourneyVisit(_b, minutes: 2),
        JourneyVisit(_a),
        JourneyVisit(_c, locked: true),
        JourneyVisit(_b, minutes: 10),
        JourneyVisit(_a),
        JourneyVisit(_d),
      ];
      final calls = <List<LatLng>>[];
      final next = await proposeVisitOrder(_origin, visits, (points) async {
        calls.add(points);
        return [1, 0];
      });
      expect(calls, [
        [_origin, _b.point, _a.point, _c.point],
        [_c.point, _b.point, _a.point, _d.point],
      ]);
      expect(next, [
        visits[1],
        visits[0],
        visits[2],
        visits[4],
        visits[3],
        visits[5],
      ]);
      expect(next!.map((v) => v.minutes), [0, 2, 0, 0, 10, 0]);
      expect(visits.first.place, same(_b));
      visits[1] = visits[1].edit(locked: true);
      expect(flexibleGroups(visits), [(first: 3, end: 5)]);
    },
  );

  test('discard incomplete or invalid group permutations atomically', () async {
    final visits = [
      JourneyVisit(_a),
      JourneyVisit(_b),
      JourneyVisit(_c, locked: true),
      JourneyVisit(_a),
      JourneyVisit(_b),
      JourneyVisit(_d),
    ];
    for (final invalid in <List<int>?>[
      null,
      [],
      [0, 0],
      [1, -1],
      [0, 2],
      [0, 1, 2],
    ]) {
      final result = await proposeVisitOrder(
        _origin,
        visits,
        (points) async => points.first == _origin ? [1, 0] : invalid,
      );
      expect(result, isNull);
      expect(visits.first.place, same(_a));
    }
  });

  test(
    'keyless candidate generation respects the origin and terminal stop',
    () {
      expect(
        localVisitOrder([_origin, _c.point, _a.point, _b.point, _d.point]),
        [1, 2, 0],
      );
      expect(localVisitOrder([_origin, _a.point, _a.point, _d.point]), isNull);
      expect(localVisitOrder(List.filled(11, _origin)), isNull);
      final restored = [
        for (final i in [0, 9, 3, 7, 5, 6, 8, 2, 1, 4, 10])
          LatLng(53 + i / 1000, 10),
      ];
      expect(localVisitOrder(restored), [7, 6, 1, 8, 3, 4, 2, 5, 0]);
      expect(localVisitOrder([...restored, const LatLng(53.011, 10)]), isNull);
    },
  );

  test(
    'rank whole journeys by added elapsed time, preserving unpriced stops',
    () async {
      final calls = <Place?>[];
      final comparison = await compareDetours([_b, _a], (place) async {
        calls.add(place);
        return place == _b
            ? 1200
            : place == _a
            ? 1000
            : 1050;
      });
      expect(calls, [null, _b, _a]);
      expect(comparison!.extra(_a, 0), -50);
      expect(comparison.extra(_a, 5), 250);
      expect(comparison.extra(_c, 5), isNull);
      expect(comparison.ranked([_c, _b, _a], (p) => 0), [_a, _b, _c]);
      expect(comparison.ranked([_c, _b, _a], (p) => p == _a ? 5 : 0), [
        _b,
        _a,
        _c,
      ]);
      expect(
        await compareDetours([_b, _a], (p) async => p == _b ? null : 1050),
        isNull,
      );
    },
  );

  test(
    'parking uses coarse coordinates and only matching, accessible POIs',
    () async {
      final service = RouteService(
        client: MockClient((req) async {
          expect(req.url.queryParameters['include'], 'osm.amenity.parking');
          expect(req.url.queryParameters['lat'], '53.50');
          expect(req.url.queryParameters['lon'], '10.00');
          return http.Response(
            jsonEncode({
              'features': [
                for (final (kind, access, lon) in [
                  ('parking', 'private', 10.001),
                  ('parking', 'no', 10.002),
                  ('parking', 'yes', 10.003),
                  ('fuel', 'yes', 10.004),
                ])
                  {
                    'geometry': {
                      'type': 'Point',
                      'coordinates': [lon, 53.501],
                    },
                    'properties': {
                      'name': 'Parkhaus',
                      'osm_key': 'amenity',
                      'osm_value': kind,
                      'extra': {'access': access},
                    },
                  },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      final lots = await service.parking(const LatLng(53.5035, 10.0015));
      expect(lots.single.point, const LatLng(53.501, 10.003));
    },
  );
}
