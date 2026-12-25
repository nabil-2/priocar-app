import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/city_traffic.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/routes_api.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:priobike/drive/traffic_match.dart';
import 'package:shared_preferences/shared_preferences.dart';

const start = LatLng(53.55, 9.99), end = LatLng(53.56, 9.99);
const goal = Place('Ziel', end);
final when = DateTime.utc(2026, 12, 25, 9);
DriveRoute road([List<LatLng> line = const [start, end]]) =>
    DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              for (final p in line) [p.longitude, p.latitude],
            ],
          },
          'distance': 1112,
          'duration': 100,
        },
      ],
    });
const matched = GoogleTrip(
  points: [start, LatLng(53.555, 9.99), end],
  seconds: 160,
  referenceSeconds: 100,
  meters: 1112,
  traffic: [GoogleSpan(0, 1, 0), GoogleSpan(1, 2, 2)],
  tunnels: [GoogleSpan(0, 1, 0)],
);

class _Api extends RoutesApi {
  bool stored = false;
  int queries = 0;
  bool denied = false;
  Completer<List<GoogleTrip>>? wait;
  @override
  Future<bool> saved() async => stored;
  @override
  Future<String> setup() async {
    stored = true;
    return 'saved';
  }

  @override
  Future<bool> delete() async {
    stored = false;
    return true;
  }

  @override
  Future<void> cancel() async {}
  @override
  Future<List<GoogleTrip>> compute(
    List<LatLng> points, {
    RoutePreferences preferences = const RoutePreferences(),
    bool alternatives = false,
    bool details = false,
    bool optimize = false,
    bool via = false,
    bool eco = false,
    bool tolls = false,
    List<String> tollPasses = const [],
    bool avoidTunnels = false,
    double? heading,
    bool sideOfRoad = false,
    bool pickup = false,
    String engine = 'GASOLINE',
    DateTime? departure,
    String? trafficModel,
  }) async {
    queries++;
    if (denied) throw const RoutesFailure('denied');
    if (wait != null) return wait!.future;
    return [matched];
  }

  @override
  Future<List<double?>> matrix(
    LatLng from,
    List<LatLng> targets, {
    RoutePreferences preferences = const RoutePreferences(),
  }) async {
    queries++;
    return List.filled(targets.length, 120.0);
  }
}

class _Drive extends Drive {
  _Drive(_Api api) : super(routesApi: api, places: PlaceLibrary.memory()) {
    here = start;
  }
  @override
  DateTime now = when;
  @override
  bool get located => true;
  @override
  bool get readyForRoute => true;
}

Map<String, Object> flow(
  int level, {
  bool expired = false,
  bool directed = false,
  List<double> line = const [53.55, 9.99, 53.56, 9.99],
}) => {
  'source': 'Hamburg',
  'level': level,
  'directed': directed,
  'points': Float64List.fromList(line),
  'noticedAt': when.millisecondsSinceEpoch - 3200,
  'expiresAt': when.millisecondsSinceEpoch + (expired ? -1 : 45000),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Drive d;
  late _Api api;
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    api = _Api();
    d = _Drive(api);
    await d.routing.restore(prefs);
  });
  tearDown(() {
    d.dispose();
  });

  test(
    'matches intervals on sparse independent geometry and remaining subpaths',
    () {
      final route = road();
      final data = matchTraffic(route, matched, when)!;
      expect(data.wire.length, 2);
      expect(data.wire.last.first, closeTo(.5, .001));
      expect(data.ahead(0)!.start, closeTo(556, .5));
      expect(data.tunnels.single.end, closeTo(556, .5));
      expect(data.remaining(556), closeTo(80, .1));
      expect(
        matchTraffic(
          route,
          const GoogleTrip(
            points: [LatLng(53.555, 9.99), end],
            meters: 556,
            seconds: 61,
          ),
          when,
          start: 556,
        )!.remaining(834),
        closeTo(30.5, .1),
      );
    },
  );
  test(
    'rejects equal lengths on a parallel road, different bridge and reverse',
    () {
      final route = road();
      for (final path in const [
        [LatLng(53.55, 9.99024), LatLng(53.56, 9.99024)],
        [start, LatLng(53.555, 9.992), end],
        [end, start],
      ]) {
        expect(
          matchTraffic(
            route,
            GoogleTrip(points: path, meters: 1112, seconds: 140),
            when,
          ),
          isNull,
        );
      }
    },
  );
  test('shared road ends before fork, unrelated origins are ineligible', () {
    final path = road([
      start,
      const LatLng(53.554, 9.99),
      const LatLng(53.556, 9.993),
      end,
    ]);
    expect(sharedApproach(road(), 0, path), inInclusiveRange(380, 550));
    expect(sharedApproach(road(), 400, path), isNull);
  });
  test(
    'municipal jams only count ahead of us, unknowns and opposing lanes stay blank',
    () {
      final route = road();
      final city = CityTraffic(start, [
        flow(2, line: [53.55, 9.99, 53.555, 9.99]),
      ], when);
      final data = city.match(route, when)!;
      expect(data.seconds, greaterThan(250));
      expect(data.remaining(667.2), closeTo(40, .01));
      expect(data.source, contains('Hamburg'));
      for (final lines in [
        [flow(0), flow(2)],
        [flow(2, expired: true)],
        [
          flow(2, directed: true, line: [53.56, 9.99, 53.55, 9.99]),
        ],
        [
          flow(2, line: [53.55, 9.992, 53.56, 9.992]),
        ],
        [
          flow(2, line: [53.555, 9.98, 53.555, 10.0]),
        ],
      ]) {
        expect(CityTraffic(start, lines, when).match(route, when), isNull);
      }
    },
  );
  test(
    'setup enables automatically, deletion revokes in-flight and future responses',
    () async {
      final r = d.routing;
      expect(await r.compute([start, end]), isEmpty);
      expect(await r.edit(), 'saved');
      expect(r.enabled, isTrue);
      api.wait = Completer<List<GoogleTrip>>();
      final answer = r.compute([start, end]);
      await Future<void>.delayed(Duration.zero);
      expect(api.queries, 1);
      expect(await r.edit(remove: true), 'deleted');
      api.wait!.complete([matched]);
      expect(await answer, isEmpty);
      expect(await r.compute([start, end]), isEmpty);
      expect(api.queries, 1);
      expect(prefs.getKeys(), {'routes.usage'});
    },
  );
  test(
    'atomic daily reservation counts matrix elements across restart and resets at midnight',
    () async {
      final r = d.routing;
      await r.edit();
      r.configure(daily: 20);
      final first = r.matrix(start, List.filled(19, end));
      final last = r.compute([start, end]);
      final dropped = r.compute([start, end]);
      expect(await first, hasLength(19));
      expect(await last, isNotEmpty);
      expect(await dropped, isEmpty);
      expect(api.queries, 2);
      final other = _Drive(api);
      addTearDown(other.dispose);
      await other.routing.restore(prefs);
      expect(other.routing.left, 0);
      other.now = when.add(const Duration(days: 1));
      expect(other.routing.left, 20);
    },
  );
  test('offline, demo and blocked requests never keep sending', () async {
    await d.routing.edit();
    d.offlineMode = true;
    await d.routing.compute([start, end]);
    d.offlineMode = false;
    d.demo = true;
    await d.routing.compute([start, end]);
    expect(api.queries, 0);
    d.demo = false;
    api.denied = true;
    expect(await d.routing.compute([start, end]), isEmpty);
    expect(await d.routing.compute([start, end]), isEmpty);
    expect(api.queries, 1);
    expect(d.routing.status, contains('Schlüssel'));
    expect(d.routing.estimate(road()), 100);
  });
  test(
    'live estimate and queue expire together without changing independent guidance',
    () async {
      final route = road();
      d.route = route;
      d.progress = route.progress(start);
      await d.routing.edit();
      await d.routing.check(start, [goal], [route]);
      expect(d.routing.queueLabel, contains('Stau'));
      expect(d.eta!.remaining, 160);
      expect(route.seconds, 100);
      d.now = when.add(const Duration(seconds: 121));
      expect(d.routing.queueLabel, isNull);
      expect(d.eta!.remaining, 100);
    },
  );
  testWidgets(
    'device setup and confirmed removal are accessible without a trip',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(Brightness.dark),
          home: RoutingSettings(d),
        ),
      );
      await tester.tap(find.text('Routes API einrichten'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Routes API aktiv'), findsOneWidget);
      await tester.tap(find.text('Routes-Schlüssel löschen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Löschen'));
      await tester.pumpAndSettle();
      expect(d.routing.saved, isFalse);
      expect(api.queries, 0);
    },
  );
}
