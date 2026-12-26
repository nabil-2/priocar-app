import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/fuel_prices.dart' show FuelBudget;
import 'package:priobike/drive/fuel_trip.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

const _start = LatLng(53, 10);
const _station = Place('Tankstelle', LatLng(53.015, 10.003));
const _stops = [
  Place('Museum', LatLng(53.01, 10)),
  Place('Markt', LatLng(53.02, 10)),
  Place('Hafen', LatLng(53.03, 10)),
];

class _Roads extends RouteService {
  final requests = <List<Place>>[];
  bool offlineVia = false;
  void Function()? beforeViaReply;

  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    requests.add(stops);
    final via = stops.contains(_station);
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'offline': offlineVia && via,
      'routes': [
        {
          'distance': via ? 3900 : 3300,
          'duration': via ? 360 : 300,
          'geometry': {
            'coordinates': [
              [here.longitude, here.latitude],
              for (final stop in stops)
                [stop.point.longitude, stop.point.latitude],
            ],
          },
        },
      ],
    });
    if (via) beforeViaReply?.call();
    return (
      route: route,
      arrivals: [
        for (var i = 1; i <= stops.length; i++) route.offsetAtVertex(i),
      ],
    );
  }
}

class _Drive extends Drive {
  _Drive(_Roads roads) : super(services: roads, places: PlaceLibrary.memory()) {
    here = _start;
  }

  @override
  bool get located => here != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Roads roads;
  late _Drive drive;
  setUp(() {
    roads = _Roads();
    drive = _Drive(roads);
    addTearDown(drive.dispose);
  });

  test(
    'a custom start and the arrival at the chosen insertion survive planning',
    () async {
      const start = LatLng(53.001, 10);
      drive.here = null;
      final journey = FuelJourney(drive, _stops, from: start);
      final trip = await journey.check(_station, 1, () => true);
      expect(trip.plan.customOrigin, isTrue);
      expect(trip.plan.origin, start);
      expect(trip.direct.points.first, start);
      expect(trip.plan.stops, [_stops.first, _station, ..._stops.skip(1)]);
      expect(trip.toStop, trip.plan.route.offsetAtVertex(2));
      expect(trip.extraMeters, closeTo(600, .01));
      expect(trip.extraSeconds, 60);
      expect(trip.reachable(null), isTrue);
      expect(trip.reachable(trip.toStop), isFalse);
      expect(trip.reachable(trip.toStop + 1), isTrue);
      expect(drive.route, isNull);
    },
  );

  test(
    'navigation only changes on acceptance and retains all pending visits',
    () async {
      final initial = await drive.planTrip(_stops);
      expect(await drive.startPlan(initial), isNull);
      final journey = FuelJourney(
        drive,
        drive.remainingStops,
        navigating: true,
      );
      final trip = await journey.check(_station, 1, () => true);
      expect(drive.route, same(initial.route));
      expect(drive.remainingStops, _stops);
      expect(await drive.startPlan(trip.plan, countStart: false), isNull);
      expect(drive.route, same(trip.plan.route));
      expect(drive.viaPoints, [_stops.first, _station, _stops[1]]);
      expect(drive.destination, same(_stops.last));
      expect(journey.current, isFalse);
    },
  );

  test(
    'a new GPS fix invalidates a preview without reordering or dropping visits',
    () async {
      final initial = await drive.planTrip(_stops);
      expect(await drive.startPlan(initial), isNull);
      final journey = FuelJourney(
        drive,
        drive.remainingStops,
        navigating: true,
      );
      final first = await journey.check(_station, 0, () => true);
      expect(first.plan.stops.first, same(_station));
      drive.here = const LatLng(53.001, 10);
      expect(journey.canCheck, isFalse);
      expect(journey.canRefresh, isTrue);
      journey.refreshOrigin();
      expect(journey.canCheck, isTrue);
      final second = await journey.check(_station, 1, () => true);
      expect(second.plan.origin, drive.here);
      expect(second.direct, isNot(same(first.direct)));
      expect(drive.route, same(initial.route));
      expect(drive.remainingStops, _stops);
      expect(drive.destination, same(_stops.last));
    },
  );

  test(
    'mixed offline and online legs invalidate even the cached baseline',
    () async {
      final journey = FuelJourney(drive, _stops);
      roads.offlineVia = true;
      await expectLater(
        journey.check(_station, 1, () => true),
        throwsA(isA<RouteException>()),
      );
      roads.offlineVia = false;
      await journey.check(_station, 1, () => true);
      expect(
        roads.requests.where((stops) => !stops.contains(_station)),
        hasLength(2),
      );
    },
  );

  test('a late response cannot restore a stopped navigation session', () async {
    expect(await drive.startPlan(await drive.planTrip(_stops)), isNull);
    final journey = FuelJourney(drive, drive.remainingStops, navigating: true);
    roads.beforeViaReply = drive.stopRoute;
    await expectLater(
      journey.check(_station, 0, () => true),
      throwsA(isA<RouteException>()),
    );
    expect(drive.route, isNull);
    expect(drive.destination, isNull);
  });

  test(
    'rejects invalid indices and a full itinerary before any request',
    () async {
      final journey = FuelJourney(drive, _stops);
      final full = FuelJourney(drive, [..._stops, ..._stops, ..._stops]);
      for (final (source, index) in [
        (journey, -1),
        (journey, _stops.length),
        (full, 0),
      ]) {
        await expectLater(
          source.check(_station, index, () => true),
          throwsA(isA<RouteException>()),
        );
      }
      expect(roads.requests, isEmpty);
    },
  );

  test('40 litres at four cents less save 84 cents after six extra km', () {
    const budget = FuelBudget(
      litres: 40,
      consumption: 7,
      replacement: 1.8,
      hourly: 0,
    );
    final saving = budget.cost(1.80, 0, null)! - budget.cost(1.76, 6000, null)!;
    expect(saving.toStringAsFixed(2), '0.84');
    expect(budget.cost(null, 0, 0), isNull);
    const timed = FuelBudget(
      litres: 40,
      consumption: 7,
      replacement: 1.8,
      hourly: 12,
    );
    expect(timed.cost(1.76, 6000, null), isNull);
    expect(timed.cost(1.76, 6000, 300), closeTo(72.156, .001));
  });
}
