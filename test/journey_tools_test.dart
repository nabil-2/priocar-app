import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/itinerary_page.dart';
import 'package:priobike/drive/journey_tools.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_fuel_stop.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _origin = LatLng(53.5, 10);
const _a = Place('Museum', LatLng(53.51, 10));
const _b = Place('Bäcker', LatLng(53.52, 10));
const _goal = Place('Praxis', LatLng(53.54, 10));

class _GpsOff extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
}

class _Routes extends RouteService {
  final requests = <List<Place>>[];
  final lots = List.generate(
    6,
    (i) => Place('Parkhaus $i', LatLng(53.541 + .001 * i, 10)),
  );
  @override
  Future<List<Place>> parking(LatLng near) async => lots;

  @override
  Future<List<Place>> stations(LatLng near, {required bool electric}) async => [
    _a,
    _b,
  ];

  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    requests.add(stops);
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'duration': stops.first == _b ? 1200 : 600,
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
    return (
      route: route,
      arrivals: [
        for (var i = 1; i <= stops.length; i++)
          route.totalMeters * i / stops.length,
      ],
    );
  }
}

class _Drive extends Drive {
  _Drive(_Routes routes)
    : super(services: routes, places: PlaceLibrary.memory());
  @override
  bool get located => here != null;
  @override
  double? get vehicleRangeMeters => 4000;
  @override
  bool? get vehicleElectric => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const api = MethodChannel('priocar/routes');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late GeolocatorPlatform original;
  late _Drive d;
  late _Routes service;
  final calls = <Map>[];
  final matrices = <Map>[];
  bool fail = false, google = true;
  Completer<void>? wait;

  setUp(() {
    original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _GpsOff();
    SharedPreferences.setMockInitialValues({'warnings': false});
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    service = _Routes();
    d = _Drive(service);
    calls.clear();
    matrices.clear();
    fail = false;
    google = true;
    wait = null;
    messenger.setMockMethodCallHandler(api, (call) async {
      if (call.method == 'saved') return google;
      if (call.method == 'computeRouteMatrix') {
        matrices.add(call.arguments as Map);
        return {
          'json': jsonEncode([
            for (var i = 5; i >= 0; i--)
              {
                'destinationIndex': i,
                'duration': '${900 - i * 30}s',
                'condition': 'ROUTE_EXISTS',
                'status': {},
              },
          ]),
        };
      }
      if (call.method != 'computeRoutes') return null;
      final data = call.arguments as Map;
      calls.add(data);
      await wait?.future;
      if (fail) return 'quota';
      final legs = data['intermediates'] as List? ?? const [];
      final reversed =
          legs.isNotEmpty &&
          legs.first['location']['latLng']['latitude'] == _b.point.latitude;
      // The matrix's quickest final leg needn't win on the full trip.
      final lot = data['destination']['location']['latLng']['latitude'];
      final duration = reversed
          ? 1200
          : lot == service.lots[4].point.latitude
          ? 300
          : 600;
      return {
        'json': jsonEncode({
          'routes': [
            {
              'duration': '${duration}s',
              'distanceMeters': 4000,
              'polyline': {'encodedPolyline': '??A?A?A?'},
              if (data['optimizeWaypointOrder'] == true)
                'optimizedIntermediateWaypointIndex': [1, 0],
              'legs': [
                for (var i = 0; i <= legs.length; i++)
                  {'duration': '${duration ~/ (legs.length + 1)}s'},
              ],
            },
          ],
        }),
      };
    });
  });
  tearDown(() {
    GeolocatorPlatform.instance = original;
    messenger.setMockMessageHandler('flutter/assets', null);
    messenger.setMockMethodCallHandler(api, null);
  });

  Future<void> start(WidgetTester t, {List<Place>? stops}) async {
    await d.start();
    d.here = _origin;
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: stops == null ? const Scaffold() : ItineraryPage(d, stops),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    if (finder.evaluate().isEmpty) await t.scrollUntilVisible(finder, 180);
    await Scrollable.ensureVisible(t.element(finder), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  testWidgets('one-tap commute checks now and two later driving departures', (
    t,
  ) async {
    await start(t);
    unawaited(
      showJourneyTools(t.element(find.byType(Scaffold)), d, _origin, [
        _goal,
      ], quick: true),
    );
    await t.pumpAndSettle();
    expect(calls, hasLength(3));
    expect(calls.first.containsKey('departureTime'), isFalse);
    expect(calls.every((m) => !m.containsKey('arrivalTime')), isTrue);
    final diff = DateTime.parse(
      calls.last['departureTime'],
    ).difference(DateTime.parse(calls[1]['departureTime']));
    expect(diff, const Duration(minutes: 15));
    expect(find.textContaining('Früheste Ankunft'), findsOneWidget);
    expect(service.requests, isEmpty);
    expect(d.destination, isNull);
    expect(d.routing.used, 3);
    await t.pageBack();
    await t.pumpAndSettle();
    d.dispose();
  });

  testWidgets(
    'quota ends a cautious batch and uses one complete fallback trip',
    (t) async {
      fail = true;
      await start(t, stops: [_a, _goal]);
      await tap(t, find.text('Abfahrt planen'));
      await tap(t, find.text('Vorsichtig planen'));
      await tap(t, find.text('Abfahrten vergleichen'));
      expect(calls.single['trafficModel'], 'PESSIMISTIC');
      expect(service.requests.single, [_a, _goal]);
      expect(
        find.textContaining('Google-Prognose nicht verfügbar'),
        findsOneWidget,
      );
      expect(d.route, isNull);
      d.dispose();
    },
  );

  for (final online in [true, false]) {
    testWidgets(
      'preview, cancel and accept an order explicitly (Google $online)',
      (t) async {
        google = online;
        await start(t, stops: [_b, _a, _goal]);
        for (final accept in [false, true]) {
          await tap(t, find.text('Abfahrt planen'));
          await tap(t, find.text('Reihenfolge prüfen'));
          expect(find.textContaining('10 Min. schneller'), findsOneWidget);
          if (accept) {
            await tap(t, find.text('Reihenfolge übernehmen'));
          } else {
            await t.pageBack();
            await t.pumpAndSettle();
          }
          expect(
            t.getTopLeft(find.text(_a.name)).dy <
                t.getTopLeft(find.text(_b.name)).dy,
            accept,
          );
        }
        expect(calls, hasLength(online ? 6 : 0));
        if (online) {
          expect(calls.first['optimizeWaypointOrder'], true);
          expect(
            calls.every((m) => !m.containsKey('computeAlternativeRoutes')),
            true,
          );
        }
        expect(d.destination, isNull);
        d.dispose();
      },
    );
  }

  testWidgets(
    'parking matrix shortlists final legs, then compares complete trips',
    (t) async {
      await start(t, stops: [_a, _goal]);
      await tap(t, find.text('Abfahrt planen'));
      await tap(t, find.text('Parken am Ziel'));
      await tap(t, find.text('Parkplätze suchen'));
      expect(matrices, isEmpty);
      await tap(t, find.text('Gesamtzeit vergleichen'));
      expect(
        matrices
            .single['origins'][0]['waypoint']['location']['latLng']['latitude'],
        _a.point.latitude,
      );
      expect(calls, hasLength(5));
      expect(
        calls.every((m) => (m['intermediates'] as List).length == 1),
        true,
      );
      expect(
        calls[1]['destination']['location']['latLng']['latitude'],
        service.lots.last.point.latitude,
      );
      expect(d.routing.used, 11);
      await tap(t, find.text('Als Einfahrt übernehmen').first);
      expect(find.textContaining('Einfahrt · 53.54500'), findsOneWidget);
      expect(find.text(_goal.name), findsOneWidget);
      expect(find.text(_a.name), findsOneWidget);
      expect(d.destination, isNull);
      d.dispose();
    },
  );

  testWidgets('preview forecasts keep the visit duration and cautious model', (
    t,
  ) async {
    await start(t);
    unawaited(
      showJourneyTools(
        t.element(find.byType(Scaffold)),
        d,
        _origin,
        [_a, _goal],
        quick: true,
        draft: JourneyDraft(
          [JourneyVisit(_a, minutes: 60), JourneyVisit(_goal)],
          extras: (parking: 10, walking: 5, reserve: 10),
          cautious: true,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(calls, hasLength(3));
    expect(calls.every((v) => v['trafficModel'] == 'PESSIMISTIC'), isTrue);
    expect(find.textContaining('60 Min. Aufenthalt'), findsNWidgets(3));
    await t.pageBack();
    await t.pumpAndSettle();
    d.dispose();
  });

  testWidgets('without Google the planner reuses one route for all samples', (
    t,
  ) async {
    google = false;
    await start(t, stops: [_b, _a, _goal]);
    await tap(t, find.text('Abfahrt planen'));
    await tap(t, find.byTooltip('Position festlegen').first);
    final order = t.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Reihenfolge prüfen'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    expect(order.onPressed, isNull);
    await tap(t, find.textContaining('Aufenthalt · 0 Min.').first);
    await tap(t, find.text('15 Min.'));
    await tap(t, find.text('Abfahrten vergleichen'));
    expect(service.requests.single, [_b, _a, _goal]);
    expect(calls, isEmpty);
    expect(find.textContaining('15 Min. Aufenthalt'), findsNWidgets(3));
    expect(d.destination, isNull);
    d.dispose();
  });

  testWidgets('without matrix budget the four nearby lots are still checked', (
    t,
  ) async {
    await start(t, stops: [_a, _goal]);
    d.routing.limit = 5;
    await tap(t, find.text('Abfahrt planen'));
    await tap(t, find.text('Parken am Ziel'));
    await tap(t, find.text('Parkplätze suchen'));
    await tap(t, find.text('Gesamtzeit vergleichen'));
    expect(matrices, isEmpty);
    expect(calls, hasLength(5));
    expect(
      calls[1]['destination']['location']['latLng']['latitude'],
      service.lots.first.point.latitude,
    );
    expect(service.requests, isEmpty);
    expect(d.route, isNull);
    d.dispose();
  });

  testWidgets(
    'fuel comparison keeps road selection explicit and includes waiting',
    (t) async {
      await start(t);
      final direct = await service.itinerary(_origin, [_goal]);
      final decision = showFuelStops(
        t.element(find.byType(Scaffold)),
        d,
        _origin,
        _goal,
        route: direct.route,
      );
      await t.pumpAndSettle();
      await tap(t, find.text('Ladepunkte suchen'));
      expect(calls, isEmpty);
      await tap(t, find.text('Gesamtzeit vergleichen'));
      expect(calls, hasLength(3));
      expect(calls.first.containsKey('intermediates'), isFalse);
      expect(
        calls.last['destination']['location']['latLng']['latitude'],
        _goal.point.latitude,
      );
      await tap(t, find.textContaining('Laden und Warten').first);
      await tap(t, find.text('30 Min.'));
      expect(
        t.getTopLeft(find.text(_b.name)).dy,
        lessThan(t.getTopLeft(find.text(_a.name)).dy),
      );
      expect(calls, hasLength(3));
      expect(d.route, isNull);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(await decision, isNull);
      d.dispose();
    },
  );

  testWidgets('a dismissed forecast cannot spend requests on later samples', (
    t,
  ) async {
    wait = Completer<void>();
    await start(t, stops: [_goal]);
    await tap(t, find.text('Abfahrt planen'));
    await t.tap(find.text('Abfahrten vergleichen'));
    await t.pump();
    expect(calls, hasLength(1));
    await t.pageBack();
    await t.pumpAndSettle();
    wait!.complete();
    await t.pumpAndSettle();
    expect(calls, hasLength(1));
    expect(service.requests, isEmpty);
    expect(find.text(_goal.name), findsOneWidget);
    d.dispose();
  });
}
