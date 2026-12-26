import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart' show PlannedTrip;
import 'package:priobike/drive/energy_model.dart' show EnergyVehicle;
import 'package:priobike/drive/energy_tour.dart';
import 'package:priobike/drive/route.dart';

const _start = LatLng(53, 10);
const _visit = LatLng(53.0027, 10);
const _end = LatLng(53.0027, 10.009);

List<double> _xy(LatLng p) => [p.longitude, p.latitude];

DriveRoute _route(
  List<LatLng> points,
  int? seconds, {
  List<int> times = const [],
}) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'routes': [
    {
      'duration': seconds,
      'geometry': {'coordinates': points.map(_xy).toList()},
      if (times.isNotEmpty)
        'legs': [
          {
            'steps': [
              for (final (i, time) in times.indexed)
                {
                  'maneuver': {
                    'type': i == 0 ? 'depart' : 'turn',
                    'location': _xy(points[i]),
                  },
                  'duration': time,
                },
            ],
          },
        ],
    },
  ],
});

PlannedTrip _trip({bool closed = false}) {
  final goal = closed ? _start : _end;
  final route = _route([_start, _visit, goal], 75, times: [45, 30]);
  return PlannedTrip(
    route: route,
    origin: _start,
    customOrigin: true,
    stops: [const Place('Visit', _visit), Place('Goal', goal)],
    arrivals: [route.offsetAtVertex(1), route.totalMeters],
    preferences: const RoutePreferences(),
  );
}

// The return road heads south, then west, then north to reach the start.
DriveRoute _home() => _route(const [
  _end,
  LatLng(52.9973, 10.009),
  LatLng(52.9973, 10),
  _start,
], 170);

class _Roads extends RouteService {
  _Roads()
    : super(client: MockClient((_) => throw StateError('Unexpected HTTP')));

  final reply = Completer<DriveRoute>();
  int calls = 0;
  LatLng? from;
  List<Place>? goals;
  bool Function()? current;

  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    calls++;
    from = here;
    goals = stops;
    current = active;
    // Deliberately return late results even when the caller has moved on.
    final route = await reply.future;
    return (route: route, arrivals: [route.totalMeters]);
  }
}

void main() {
  group('roadHome', () {
    late _Roads roads;
    setUp(() {
      roads = _Roads();
    });
    tearDown(() => roads.dispose());

    test('requests a distinct return road from the last visit', () async {
      final plan = _trip();
      final bypass = _home();
      roads.reply.complete(bypass);
      final home = await roadHome(plan, roads, () => true);

      expect(roads.calls, 1);
      expect(roads.from, _end);
      expect(roads.goals!.single.point, plan.origin);
      expect(home, same(bypass));
      expect(home!.totalMeters, greaterThan(plan.route.totalMeters + 500));
      expect(home.points, isNot(contains(_visit)));
      final steps = EnergyPath(home, [home.totalMeters], [0]).steps(null);
      final seconds = steps.fold<double>(0, (sum, s) => sum + s.seconds);
      expect(seconds, closeTo(170, 1e-6));
      expect(steps.first.bearingDeg, closeTo(180, 0.1));
      expect(steps[2].bearingDeg, closeTo(270, 0.1));
      expect(plan.route.seconds, 75);
    });

    test(
      'uses reached road ends even when the pins form a closed trip',
      () async {
        final original = _trip();
        final plan = PlannedTrip(
          route: original.route,
          origin: _start,
          stops: const [Place('Start', _start)],
          arrivals: [original.route.totalMeters],
          preferences: original.preferences,
        );
        roads.reply.complete(_home());
        expect(await roadHome(plan, roads, () => true), isNotNull);
        expect(roads.from, _end);
      },
    );

    test('a different carriageway cannot silently close the tour', () async {
      roads.reply.complete(_route(const [LatLng(53.003, 10.009), _start], 130));
      await expectLater(
        roadHome(_trip(), roads, () => true),
        throwsA(isA<RouteException>()),
      );
    });

    test('a tour ending at its start needs no extra leg', () async {
      roads.reply.complete(_home());
      final plan = _trip(closed: true);
      expect(await roadHome(plan, roads, () => true), isNull);
      expect(roads.calls, 0);
    });

    for (final gap in [0.000003, 0.00003]) {
      for (final atStart in [false, true]) {
        test(
          'only a rounding gap may join the return road ($gap, $atStart)',
          () async {
            roads.reply.complete(
              _route([
                LatLng(_end.latitude + (atStart ? gap : 0), _end.longitude),
                LatLng(_start.latitude + (atStart ? 0 : gap), _start.longitude),
              ], 130),
            );
            final home = roadHome(_trip(), roads, () => true);
            if (gap < .00001) {
              expect(await home, isNotNull);
            } else {
              await expectLater(home, throwsA(isA<RouteException>()));
            }
          },
        );
      }
    }

    test('an obsolete plan never sends a routing request', () async {
      roads.reply.complete(_home());
      await expectLater(
        roadHome(_trip(), roads, () => false),
        throwsA(isA<RouteException>()),
      );
      expect(roads.calls, 0);
    });

    test('a late reply cannot replace a newer journey', () async {
      var active = true;
      final pending = roadHome(_trip(), roads, () => active);
      expect(roads.calls, 1);
      expect(roads.current!(), isTrue);
      active = false;
      expect(roads.current!(), isFalse);
      roads.reply.complete(_home());
      await expectLater(pending, throwsA(isA<RouteException>()));
    });
  });

  group('EnergyPath', () {
    test('a long route can be estimated away from the render thread', () async {
      final road = _route([
        for (int i = 0; i < 200; i++) LatLng(53 + i * .0005, 10),
      ], 960);
      final path = EnergyPath(road, [road.totalMeters], [0]);
      path.validateTiming();
      const car = EnergyVehicle(
        electric: true,
        massKg: 1600,
        available: 27,
        capacity: 56,
        auxiliaryKw: 1,
        batteryC: 18,
      );
      final separate = await estimateTour(
        car,
        path,
        null,
        null,
        windSpeedMps: 7,
        windFromDeg: 10,
      );
      final direct = tourScenarios(
        car,
        path.steps(null),
        [],
        windSpeedMps: 7,
        windFromDeg: 10,
      );
      expect(separate, direct);
    });
    test(
      'a hairpin retains both long opposing winds and rejects a two-point grade',
      () {
        final road = _route(const [
          _start,
          LatLng(53, 10.00216),
          LatLng(52.99991, 10.00216),
          LatLng(52.99991, 10),
        ], 45);
        final path = EnergyPath(road, [road.totalMeters], [0]);
        final steps = path.steps([10, 50]);
        expect(steps.single.riseMeters, isNull);
        final courses = steps.single.courses;
        expect(courses.first.bearingDeg, closeTo(90, .1));
        expect(courses.last.bearingDeg, closeTo(270, .1));
        expect(
          courses.fold<double>(0, (value, p) => value + p.meters),
          closeTo(road.totalMeters, 1e-5),
        );
        const car = EnergyVehicle(
          electric: true,
          massKg: 1600,
          available: 30,
          capacity: 60,
          auxiliaryKw: 0,
        );
        final east = tourScenarios(
          car,
          steps,
          [],
          windSpeedMps: 10,
          windFromDeg: 90,
        )[1];
        final west = tourScenarios(
          car,
          steps,
          [],
          windSpeedMps: 10,
          windFromDeg: 270,
        )[1];
        final calm = tourScenarios(car, steps, [])[1];
        expect((east.used + west.used) * .5, greaterThan(calm.used));
        // Here the headwind on the first half coincides with acceleration.
        expect(east.used, greaterThan(west.used));
      },
    );
    test('uses the time profile and samples at each arrival', () {
      final plan = _trip();
      final path = EnergyPath(plan.route, plan.arrivals, [7, 0]);
      expect(path.points, hasLength(4));
      expect(path.points[1], _visit);
      expect(path.points.last, _end);
      final steps = path.steps(null);
      expect(steps.first.seconds, closeTo(45, 1e-6));
      expect(steps[1].seconds, closeTo(15, 1e-6));
      expect(steps.last.seconds, closeTo(15, 1e-6));
      expect(steps.first.bearingDeg, closeTo(0, 0.1));
      expect(steps.last.bearingDeg, closeTo(90, 0.1));
      expect(steps.first.meters, closeTo(plan.arrivals.first, 1e-6));
      expect(steps[1].meters, closeTo(steps.last.meters, 1e-6));
      expect(steps.map((s) => s.riseMeters), everyElement(isNull));
      expect(steps.map((s) => s.stop), [true, false, true]);
      expect(steps.map((s) => s.stopSeconds), everyElement(0));
      final powered = path.steps(null, poweredStops: true);
      expect(powered.map((s) => s.stopSeconds), [420, 0, 0]);
      expect(powered.map((s) => s.seconds), steps.map((s) => s.seconds));
    });

    test('a gap or steep jump cannot provide support to an isolated pair', () {
      final road = _route(const [_start, LatLng(53.0135, 10)], 100);
      final path = EnergyPath(road, [road.totalMeters], [0]);
      final steps = path.steps([100, 108, null, 102, 98, 220]);
      expect(steps.map((s) => s.riseMeters), everyElement(isNull));
      expect(
        path.steps([100, 108, 115, null, 98, 220]).map((s) => s.riseMeters),
        [8, 7, null, null, null],
      );
      expect(() => path.steps([100, 108]), throwsA(isA<RouteException>()));
    });

    test('short visits remain stops without inferring noisy gradients', () {
      final road = _route(const [_start, LatLng(53.0003, 10), _visit], 45);
      final arrivals = [road.offsetAtVertex(1), road.totalMeters];
      final path = EnergyPath(road, arrivals, [0, 3]);
      final steps = path.steps([10, 11, 16], poweredStops: true);
      expect(steps.first.meters, lessThan(50));
      expect(steps.map((s) => s.riseMeters), [null, null]);
      expect(steps.map((s) => s.stop), [true, true]);
      expect(steps.map((s) => s.stopSeconds), [0, 180]);
    });

    test('missing or implausibly short driving times fail explicitly', () {
      for (final duration in [null, 1]) {
        final road = _route(const [_start, _visit], duration);
        final path = EnergyPath(road, [road.totalMeters], [0]);
        expect(() => path.steps(null), throwsA(isA<RouteException>()));
      }
    });

    test('invalid visit positions and durations cannot shift stops', () {
      final plan = _trip();
      final road = plan.route;
      final first = plan.arrivals.first;
      final end = road.totalMeters;
      final invalid = throwsA(isA<RouteException>());
      expect(() => EnergyPath(road, [], []), invalid);
      expect(() => EnergyPath(road, [first], [0]), invalid);
      expect(() => EnergyPath(road, [end], [-1]), invalid);
      expect(() => EnergyPath(road, [first, end], [0]), invalid);
      expect(() => EnergyPath(road, [end, end], [0, 0]), invalid);
      expect(() => EnergyPath(road, [double.nan, end], [0, 0]), invalid);
    });
  });

  test('the same easterly wind acts differently on the two roads', () {
    const car = EnergyVehicle(
      electric: true,
      massKg: 1500,
      available: 30,
      capacity: 60,
      auxiliaryKw: 1,
    );
    final plan = _trip();
    final outward = EnergyPath(plan.route, plan.arrivals, [7, 0]);
    final bypass = _home();
    final home = EnergyPath(bypass, [bypass.totalMeters], [0]);
    final there = outward.steps([0, 0, 0, 0], poweredStops: true);
    final back = home.steps(List.filled(home.points.length, 0.0));
    final calm = tourScenarios(car, there, back)[1];
    final windy = tourScenarios(
      car,
      there,
      back,
      windSpeedMps: 5,
      windFromDeg: 90,
    );
    expect(windy, hasLength(3));
    expect(windy.first.used, lessThan(windy[1].used));
    expect(windy.last.used, greaterThan(windy[1].used));
    expect(calm.missingWind, isTrue);
    for (final scenario in windy) {
      expect(scenario.missingHeights, isFalse);
      expect(scenario.missingWind, isFalse);
      expect(scenario.auxiliary, closeTo((75 + 420 + 170) / 3600, 1e-8));
    }
    expect(windy[1].outwardUsed, greaterThan(calm.outwardUsed));
    expect(
      windy[1].used - windy[1].outwardUsed,
      lessThan(calm.used - calm.outwardUsed),
    );
  });
}
