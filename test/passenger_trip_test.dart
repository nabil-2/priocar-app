import 'package:flutter/material.dart';
import 'package:priobike/drive/passenger_page.dart';
import 'preview_platform.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/passenger_trip.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

const _start = LatLng(53, 10);
const _stop = Place('Bäckerei', LatLng(53.015, 10.003));
const _stops = [
  Place('Museum', LatLng(53.01, 10)),
  Place('Markt', LatLng(53.02, 10)),
  Place('Hafen', LatLng(53.03, 10)),
];

class _Roads extends RouteService {
  final origins = <LatLng>[];
  final requests = <List<Place>>[];
  bool offlineVia = false;
  void Function()? beforeViaReply;

  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    origins.add(here);
    requests.add(stops);
    final via = stops.contains(_stop);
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
  bool get projecting => connected;
  bool connected = true;
  void detach() {
    connected = false;
    notifyListeners();
  }

  DateTime? clock;
  @override
  DateTime get now => clock ?? super.now;
  @override
  bool get located => here != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Roads roads;
  late _Drive d;
  late PlannedTrip original;
  late PassengerTrip session;
  Future<PassengerOffer> compare(PassengerTrip s) =>
      s.compare(_stop, 1, 3, 7, () => true);
  setUp(() async {
    roads = _Roads();
    d = _Drive(roads);
    addTearDown(d.dispose);
    d.clock = DateTime.utc(2026, 1, 1, 10);
    original = await d.planTrip(_stops);
    final draft = JourneyDraft(
      [
        JourneyVisit(_stops.first, minutes: 6),
        ..._stops.skip(1).map(JourneyVisit.new),
      ],
      deadline: d.now.add(const Duration(minutes: 30)),
      extras: (parking: 2, walking: 1, reserve: 3),
    );
    expect(await d.startPlan(withVisitTimes(original, draft)), isNull);
    session = PassengerTrip(d);
    addTearDown(session.close);
  });
  test(
    'same start, existing pauses, deadline, order and no fuel marker',
    () async {
      final choice = await compare(session);
      expect(roads.origins.skip(1), [_start, _start]);
      expect(roads.requests.last, [_stops.first, _stop, ..._stops.skip(1)]);
      expect(choice.plan.route.station, isNull);
      expect(choice.extraTime.inSeconds, 60);
      expect(choice.start.ready.difference(d.now).inMinutes, 18);
      expect(choice.latest.ready.difference(d.now).inMinutes, 22);
      expect(choice.reserve(d.now)?.inMinutes, 5);
      expect(d.route, same(original.route));
      expect(await session.accept(choice), isNull);
      expect(d.route, same(choice.plan.route));
      expect(d.remainingStops, choice.plan.stops);
      await expectLater(session.accept(choice), throwsA(isA<RouteException>()));
    },
  );
  test('another proposal owns the only valid confirmation', () async {
    final choice = await compare(session);
    final other = PassengerTrip(d);
    addTearDown(other.close);
    expect(session.valid(choice), isFalse);
    await expectLater(session.accept(choice), throwsA(isA<RouteException>()));
    expect(other.valid(await compare(other)), isTrue);
    expect(d.route, same(original.route));
  });
  test(
    'reject, disconnect and reconnect never alter the active route',
    () async {
      final choice = await compare(session);
      d.detach();
      d.connected = true;
      expect(session.valid(choice), isFalse);
      session.close();
      expect(d.route, same(original.route));
    },
  );
  test('a stop passed or a diverged position requires recalculation', () async {
    final choice = await compare(session);
    d.here = const LatLng(53.011, 10);
    expect(session.valid(choice), isFalse);
    d.here = const LatLng(53.0003, 10.002);
    expect(session.valid(choice), isFalse);
    expect(d.route, same(original.route));
  });
  test('expired quotes and new quotes cannot be replayed', () async {
    final choice = await compare(session);
    d.clock = d.now.add(const Duration(seconds: 121));
    expect(session.valid(choice), isFalse);
    expect(session.valid(await compare(session)), isTrue);
    expect(session.valid(choice), isFalse);
  });
  test(
    'deadline is checked at confirmation and includes the longer stay',
    () async {
      final offer = await session.compare(_stop, 1, 1, 13, () => true);
      expect(offer.reserve(d.now)!.isNegative, isTrue);
      await expectLater(session.accept(offer), throwsA(isA<RouteException>()));
      expect(d.route, same(original.route));
    },
  );
  test('loss of projection during routing cancels the comparison', () async {
    roads.beforeViaReply = d.detach;
    await expectLater(compare(session), throwsA(isA<RouteException>()));
    expect(d.route, same(original.route));
  });
  test('a new destination invalidates a finished comparison', () async {
    final choice = await compare(session);
    d.destination = _stops.first;
    expect(session.valid(choice), isFalse);
  });
  test('different providers cannot be compared', () async {
    roads.offlineVia = true;
    await expectLater(compare(session), throwsA(isA<RouteException>()));
    expect(d.route, same(original.route));
  });

  testWidgets(
    'phone preview shows both alternatives, back rejects the suggestion',
    (tester) async {
      final platform = PreviewPlatform()..install();
      addTearDown(platform.remove);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () => passengerPage(context, d),
                child: const Text('Öffnen'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        final target = find.text(label);
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Öffnen');
      await tap('Suche oder Karte öffnen');
      tester.state<NavigatorState>(find.byType(Navigator).first).pop(_stop);
      await tester.pumpAndSettle();
      await tap('Beide Routen prüfen');
      expect(find.text('Vorschlag übernehmen'), findsOneWidget);
      expect(platform.frames, isNotEmpty);
      expect(d.route, same(original.route));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(d.route, same(original.route));
      expect(d.remainingStops, _stops);
    },
  );
}
