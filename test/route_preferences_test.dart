import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/map.dart' show navigationLink;
import 'package:priobike/drive/offline_access.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

const _start = LatLng(53, 10);
const _goal = LatLng(53.01, 10);
const _station = Place(
  'Privater Spitzname',
  LatLng(53.005, 10),
  originalName: 'Ursprünglicher Name',
  addressPoint: LatLng(53.0123, 10.01),
);
const _all = RoutePreferences(
  shortest: true,
  avoidTolls: true,
  avoidFerries: true,
  avoidHighways: true,
);

Map<String, dynamic> _path(double lon, int meters, int? seconds) => {
  'duration': seconds,
  'distance': meters,
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      [10, 53],
      [lon, 53.005],
      [10, 53.01],
    ],
  },
};

final _quick = _path(10.006, 1450, 90);
final _short = _path(10, 1112, 150);
final _unknownTime = _path(10.002, 1180, null);
Map<String, dynamic> _routes(List<Object?> rows) => {
  'code': 'Ok',
  'routes': rows,
};
http.Response _json(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

class _Legacy implements LocalDirections {
  int calls = 0;
  @override
  Future<LocalPolicy> policy() async => LocalPolicy.local;
  @override
  Future<List<Place>> search(String query, LatLng? near) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async {
    calls++;
    return _routes([_quick]);
  }
}

class _Phone extends Drive {
  _Phone() : super(places: PlaceLibrary.memory());
  bool stopped = true;
  @override
  bool get parked => stopped;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/offline');
  const device = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  RouteService service(
    Future<http.Response> Function(http.Request) send, {
    LocalDirections? local,
  }) {
    final routes = RouteService(client: MockClient(send), offline: local);
    addTearDown(routes.dispose);
    return routes;
  }

  OfflineAccess offline(Future<Object?> Function(MethodCall) handle) {
    final store = OfflineAccess();
    messenger.setMockMethodCallHandler(channel, handle);
    addTearDown(() {
      store.close();
      messenger.setMockMethodCallHandler(channel, null);
    });
    return store;
  }

  test('all 16 stored combinations round trip with explicit native flags', () {
    for (var mask = 0; mask <= 15; mask++) {
      final options = RoutePreferences.restore(mask);
      expect(options.bits, mask);
      expect(options.payload, {
        'routeMode': mask.isOdd ? 'shortest' : 'fastest',
        'avoidTolls': mask & 2 != 0,
        'avoidHighways': mask & 4 != 0,
        'avoidFerries': mask & 8 != 0,
      });
      expect(options.router, mask == 0 ? 'OSRM' : 'Valhalla');
      expect(
        options.summary,
        [
          mask.isOdd ? 'Kürzeste Strecke' : 'Schnellste Route',
          if (mask & 2 != 0) 'Maut meiden',
          if (mask & 4 != 0) 'Autobahnen meiden',
          if (mask & 8 != 0) 'Fähren meiden',
        ].join(' · '),
      );
    }
    for (final invalid in <Object?>[
      null,
      -1,
      16,
      17,
      255,
      '7',
      7.0,
      true,
      <String, Object>{},
    ]) {
      expect(RoutePreferences.restore(invalid).bits, 0, reason: '$invalid');
    }
  });

  test(
    'Valhalla requests use German, rounded coordinates and just the selected costs',
    () {
      const points = [
        LatLng(53.12345677, 9.87654333),
        LatLng(-12.01234522, -55.00000089),
      ];
      for (var mask = 1; mask <= 15; mask++) {
        final options = RoutePreferences.restore(mask);
        for (final alternatives in [false, true]) {
          final uri = options.directions(points, alternatives);
          expect(uri.origin, 'https://valhalla1.openstreetmap.de');
          expect(uri.path, '/route');
          expect(uri.queryParameters.keys, ['json']);
          expect(
            jsonDecode(uri.queryParameters['json']!),
            {
              'locations': [
                {'lat': 53.123457, 'lon': 9.876543},
                {'lat': -12.012345, 'lon': -55.000001},
              ],
              'format': 'osrm',
              'shape_format': 'geojson',
              'costing': 'auto',
              'directions_type': 'maneuvers',
              'language': 'de-DE',
              if (mask.isOdd || alternatives) 'alternates': 2,
              'costing_options': {
                'auto': {
                  // Asking for unconditional shortest would override avoidances.
                  if (mask == 1) 'shortest': true,
                  if (mask & 2 != 0) 'use_tolls': 0,
                  if (mask & 4 != 0) 'use_highways': 0,
                  if (mask & 8 != 0) 'use_ferry': 0,
                },
              },
            },
            reason: 'mask $mask, alternatives $alternatives',
          );
        }
      }
    },
  );

  test(
    'external Maps receives only the destination and supported avoidances',
    () {
      for (var mask = 0; mask <= 15; mask++) {
        final uri = navigationLink(_goal, RoutePreferences.restore(mask));
        expect(uri.origin, 'https://www.google.com');
        expect(uri.path, '/maps/dir/');
        expect(uri.queryParameters, {
          'destination': '53.01,10.0',
          'travelmode': 'driving',
          'api': '1',
          'dir_action': 'navigate',
          if (mask >= 2)
            'avoid': [
              if (mask & 2 != 0) 'tolls',
              if (mask & 4 != 0) 'highways',
              if (mask & 8 != 0) 'ferries',
            ].join(','),
        });
      }
      expect(
        navigationLink(_goal),
        navigationLink(_goal, const RoutePreferences(shortest: true)),
      );
    },
  );

  test(
    'shortest selects a valid shorter path even when a faster route comes first',
    () async {
      final routes = service((request) async {
        expect(request.url.host, 'valhalla1.openstreetmap.de');
        expect(request.headers['X-Client-Id'], 'de.nabil.priocar');
        expect(request.headers['Accept-Language'], 'de');
        return _json({
          ..._routes([_quick, null, _short]),
          'offline': true,
        });
      })..preferences = _all;
      final result = await routes.directions(_start, _goal);
      expect(result.totalMeters, 1112);
      expect(result.seconds, 150);
      expect(result.offline, isFalse);
    },
  );

  test(
    'alternative ranking changes with the chosen metric and deduplicates geometry',
    () async {
      var rows = [_unknownTime, _short, _quick];
      final routes = service((_) async => _json(_routes(rows)));
      routes.preferences = const RoutePreferences(avoidTolls: true);
      final fast = await routes.alternatives(_start, _goal);
      expect(fast.map((e) => e.seconds), [90, 150, null]);
      routes.preferences = _all;
      rows = [_quick, _quick, _short];
      final short = await routes.alternatives(_start, _goal);
      expect(short.map((e) => e.totalMeters), [1112, 1450]);
      expect(() => short.clear(), throwsUnsupportedError);
    },
  );

  test(
    'clearing preferences restores the ordinary OSRM request and order',
    () async {
      final routes = service((request) async {
        expect(request.url.host, 'routing.openstreetmap.de');
        expect(request.url.queryParameters, {
          'steps': 'true',
          'geometries': 'geojson',
          'overview': 'full',
          'alternatives': 'true',
        });
        expect(request.headers.containsKey('X-Client-Id'), isFalse);
        return _json(_routes([_short, _quick]));
      })..preferences = _all;
      routes.preferences = const RoutePreferences();
      expect((await routes.alternatives(_start, _goal)).map((r) => r.seconds), [
        150,
        90,
      ]);
    },
  );

  test(
    'station routing keeps avoidances and sends neither nickname nor address',
    () async {
      var requests = 0;
      final routes = service((request) async {
        requests++;
        expect(request.url.host, 'valhalla1.openstreetmap.de');
        final data = jsonDecode(request.url.queryParameters['json']!) as Map;
        expect(data['locations'], [
          {'lat': 53, 'lon': 10},
          {'lat': 53.005, 'lon': 10},
          {'lat': 53.01, 'lon': 10},
        ]);
        expect(data.containsKey('alternates'), isFalse);
        expect(data['costing_options'], {
          'auto': {'use_highways': 0, 'use_tolls': 0, 'use_ferry': 0},
        });
        expect(data.toString(), isNot(contains(_station.name)));
        expect(data.toString(), isNot(contains(_station.originalName!)));
        return _json({'code': 'NoRoute'});
      })..preferences = _all;
      await expectLater(
        routes.viaStation(_start, _station, _goal, electric: true),
        throwsA(isA<RouteException>()),
      );
      expect(requests, 1);
    },
  );

  test(
    'local method channel sends full precision and no stale or implicit flags',
    () async {
      final sent = <Object?>[];
      final local = offline((call) async {
        if (call.method == 'mode') return {'available': true, 'online': false};
        expect(call.method, 'route');
        sent.add(call.arguments);
        return _routes([_short]);
      });
      final routes = service(
        (_) async => fail('No network in offline mode'),
        local: local,
      );
      const start = LatLng(53.000000123, 10.000000123);
      const points = {
        'startLat': 53.000000123,
        'startLon': 10.000000123,
        'endLat': 53.01,
        'endLon': 10.0,
      };
      for (final mask in [15, 1, 6, 0]) {
        routes.preferences = RoutePreferences.restore(mask);
        final result = await routes.directions(start, _goal);
        expect(result.offline, isTrue);
        expect(sent.last, {
          ...points,
          if (mask != 0) ...routes.preferences.payload,
        });
      }
      expect(sent, hasLength(4));
    },
  );

  test(
    'failed online request keeps its original options through offline fallback',
    () async {
      final native = <Object?>[];
      final local = offline((call) async {
        if (call.method == 'mode') return {'available': true, 'online': true};
        expect(call.method, 'route');
        native.add(call.arguments);
        return _routes([_quick, _short]);
      });
      final started = Completer<void>();
      final reply = Completer<http.Response>();
      final routes = service((request) async {
        expect(request.url.host, 'valhalla1.openstreetmap.de');
        started.complete();
        return reply.future;
      }, local: local)..preferences = _all;
      final pending = routes.directions(_start, _goal);
      await started.future;
      routes.preferences = const RoutePreferences();
      reply.complete(http.Response('', 503));
      final result = await pending;
      expect(result.offline, isTrue);
      expect(result.totalMeters, 1112);
      expect(native.single, {
        'startLat': 53.0,
        'startLon': 10.0,
        'endLat': 53.01,
        'endLon': 10.0,
        ..._all.payload,
      });
    },
  );

  test('legacy offline provider only serves unconfigured routes', () async {
    final store = _Legacy();
    final routes = service((_) async => fail('No HTTP allowed'), local: store)
      ..preferences = _all;
    await expectLater(
      routes.directions(_start, _goal),
      throwsA(
        isA<RouteException>().having(
          (e) => e.message,
          'reason',
          contains('offline'),
        ),
      ),
    );
    expect(store.calls, 0);
    routes.preferences = const RoutePreferences();
    expect((await routes.directions(_start, _goal)).offline, isTrue);
    expect(store.calls, 1);
  });

  test(
    'unavailable configured route never retries without the selected filters',
    () async {
      var calls = 0;
      final local = offline((call) async {
        if (call.method == 'mode') {
          return {'available': true, 'online': true, 'preferOffline': true};
        }
        calls++;
        throw PlatformException(
          code: 'no_route',
          message: 'Routenoptionen prüfen.',
        );
      });
      final routes = service((_) async => fail('No HTTP allowed'), local: local)
        ..preferences = _all;
      await expectLater(
        routes.alternatives(_start, _goal),
        throwsA(
          isA<RouteException>().having(
            (e) => e.message,
            'reason',
            'Routenoptionen prüfen.',
          ),
        ),
      );
      expect(calls, 1);
    },
  );

  group('phone settings', () {
    late _Phone drive;
    setUp(() {
      messenger.setMockMethodCallHandler(device, (_) async => null);
      drive = _Phone();
    });
    tearDown(() {
      drive.dispose();
      messenger.setMockMethodCallHandler(device, null);
    });
    Future<void> tap(WidgetTester tester, String text) async {
      final item = find.text(text);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'mode and avoidance toggles preserve each other and show the active provider',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(theme: driveTheme(), home: RouteOptionsPage(drive)),
        );
        expect(find.textContaining('OSRM'), findsOneWidget);
        expect(find.text('Erlauben'), findsOneWidget);
        expect(
          tester
              .widgetList<SwitchListTile>(find.byType(SwitchListTile))
              .map((item) => item.value),
          [true, true, true, true],
        );
        await tap(tester, 'Mautstraßen');
        expect(
          tester
              .widgetList<SwitchListTile>(find.byType(SwitchListTile))
              .map((item) => item.value),
          [false, true, true, true],
        );
        expect(drive.routePreferences.bits, 2);
        await tap(tester, 'Tunnel');
        expect(drive.routing.avoidTunnels, isTrue);
        expect(drive.routePreferences.bits, 2);
        await tap(tester, 'Kürzeste Strecke');
        expect(drive.routePreferences.bits, 3);
        await tap(tester, 'Autobahnen');
        await tap(tester, 'Fähren');
        expect(drive.routePreferences.bits, 15);
        expect(find.textContaining('Valhalla'), findsOneWidget);
        expect(find.textContaining('Ausweichrouten'), findsOneWidget);
        await tap(tester, 'Schnellste Route');
        expect(drive.routePreferences.bits, 14);
        await tap(tester, 'Autobahnen');
        expect(drive.routePreferences.bits, 10);
        await tap(tester, 'Fähren');
        await tap(tester, 'Mautstraßen');
        expect(drive.routePreferences.bits, 0);
        expect(find.textContaining('OSRM'), findsOneWidget);
      },
    );

    testWidgets('route options remain editable in motion while idle', (
      tester,
    ) async {
      drive.setRoutePreferences(_all);
      for (final busy in [true, false]) {
        drive.working = busy;
        drive.stopped = busy;
        await tester.pumpWidget(
          MaterialApp(home: RouteOptionsPage(drive, key: ValueKey(busy))),
        );
        expect(find.textContaining('Im Stand'), findsNothing);
        expect(
          tester
              .widgetList<SwitchListTile>(find.byType(SwitchListTile))
              .every((w) => (w.onChanged == null) == busy),
          isTrue,
        );
        await tap(tester, 'Schnellste Route');
        expect(drive.routePreferences.bits, busy ? 15 : 14);
        drive.setRoutePreferences(const RoutePreferences());
        expect(drive.routePreferences.bits, busy ? 15 : 0);
      }
    });
  });
}
