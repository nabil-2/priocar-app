import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/road_scene.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _start = LatLng(53.5, 10);
const _first = Place('Museum', LatLng(53.501, 10));
const _second = Place('Markt', LatLng(53.502, 10));
const _goal = Place('Ziel', LatLng(53.503, 10));
const _stops = [_first, _second, _goal];

class _Gps extends GeolocatorPlatform {
  final fixes = StreamController<Position>.broadcast(sync: true);
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      fixes.stream;
}

// Only the native route provider is faked. Exercise the real offline join,
// cumulative distances, route cursor and persistence, including after reload.
class _Roads implements LocalDirections {
  final goals = <LatLng>[];
  Completer<void>? wait;
  bool fail = false;

  @override
  Future<LocalPolicy> policy() async => LocalPolicy.local;
  @override
  Future<List<Place>> search(String query, LatLng? near) =>
      throw UnimplementedError();
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async {
    goals.add(destination);
    await wait?.future;
    if (fail) throw const RouteException('Keine Verbindung');
    return {
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [here.longitude, here.latitude],
              [destination.longitude, destination.latitude],
            ],
          },
          'duration': 20,
        },
      ],
    };
  }
}

class _Drive extends Drive {
  _Drive(_Roads roads, PlaceLibrary places)
    : super(
        services: RouteService(offline: roads),
        places: places,
      );
  @override
  DateTime now = DateTime.utc(2026, 12, 21, 12);
}

Map<String, List> _pins(_Drive d, {bool phone = true, Place? pending}) {
  final frame = RoadScene().frame(d, pending, phone: phone)!;
  return {
    for (final p in (frame['pins'] as List).cast<List>())
      if (p[0] != 'car') p[0] as String: p.sublist(1, 4),
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const host = MethodChannel('priocar/projection');
  late GeolocatorPlatform previous;
  late _Gps gps;
  late _Roads roads;
  late _Drive d;
  String? saved;
  Completer<void>? writing;

  Future<Object?> send(String method, [Object? data]) async {
    final reply = Completer<ByteData?>();
    await messenger.handlePlatformMessage(
      host.name,
      host.codec.encodeMethodCall(MethodCall(method, data)),
      reply.complete,
    );
    return host.codec.decodeEnvelope((await reply.future)!);
  }

  Future<void> fix(LatLng point, {double speed = 10}) async {
    d.now = d.now.add(const Duration(seconds: 1));
    gps.fixes.add(
      Position(
        latitude: point.latitude,
        longitude: point.longitude,
        timestamp: d.now,
        accuracy: 3,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 2,
        speed: speed,
        speedAccuracy: .2,
        hasHeading: true,
        hasSpeed: true,
      ),
    );
    await d.places.pendingWrites;
  }

  Future<void> start() async {
    final places = PlaceLibrary(
      read: () async => saved,
      write: (data) async {
        await writing?.future;
        saved = data;
        return true;
      },
    );
    d = _Drive(roads, places);
    await d.start();
    await places.ready;
    await fix(_start, speed: 0);
    expect(d.readyForRoute, isTrue);
  }

  setUp(() async {
    saved = null;
    writing = null;
    roads = _Roads();
    previous = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    SharedPreferences.setMockInitialValues({
      'lights': false,
      'roadLimits.v1': false,
    });
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    messenger.setMockMethodCallHandler(
      host,
      (call) async => call.method == 'ready' ? false : null,
    );
    await start();
  });
  tearDown(() {
    d.dispose();
    gps.fixes.close();
    GeolocatorPlatform.instance = previous;
    messenger.setMockMessageHandler('flutter/assets', null);
    messenger.setMockMethodCallHandler(host, null);
  });

  Future<PlannedTrip> begin() async {
    final plan = await d.planTrip(_stops);
    expect(d.destination, isNull);
    expect(d.places.recent, isEmpty);
    expect(await d.startPlan(plan), isNull);
    await d.places.pendingWrites;
    expect(d.destination, _goal);
    expect(d.route, same(plan.route));
    return plan;
  }

  test(
    'the accepted preview keeps intermediate stops until passed on both maps',
    () async {
      final plan = await begin();
      expect(roads.goals, _stops.map((p) => p.point));
      expect(d.visitedStops, 0);
      expect(d.toNextStop, closeTo(plan.arrivals.first, .01));
      expect(d.remainingStops, _stops);
      expect(d.resumeGoal, isNull);
      expect(d.places.recent.single.original.point, _goal.point);
      expect(d.places.unfinishedVia, [_first, _second]);
      for (final phone in [true, false]) {
        expect(_pins(d, phone: phone), {
          'via1': [53.501, 10, 'via1'],
          'via2': [53.502, 10, 'via2'],
          'goal': [53.503, 10, 'goal'],
        });
      }
      expect(_pins(d, pending: _first), {
        'goal': [53.501, 10, 'goal'],
      });
      final scene = RoadScene();
      scene.frame(d, null);
      await fix(const LatLng(53.5025, 10.01));
      expect(d.progress!.offRoute, isTrue);
      expect(d.toNextStop, isNull);
      expect(d.visitedStops, 0);
      await fix(_first.point, speed: 0);
      expect(d.toNextStop, closeTo(0, .01));
      expect(d.visitedStops, 0);
      await fix(const LatLng(53.50109, 10));
      expect(d.visitedStops, 0);
      await fix(const LatLng(53.50120, 10));
      expect(d.visitedStops, 1);
      expect(d.viaPoints, [_second]);
      expect(d.places.unfinishedVia, [_second]);
      final delta = scene.frame(d, null)!;
      expect(delta.keys, isNot(contains('path')));
      final pins = (delta['pins'] as List).cast<List>();
      expect(pins.map((row) => row.first), ['via2', 'goal', 'car']);
      await fix(const LatLng(53.50220, 10));
      expect(d.visitedStops, 2);
      expect(d.toNextStop, isNull);
      expect(d.remainingStops, [_goal]);
      expect(_pins(d).keys, ['goal']);
      expect(d.places.unfinishedVia, isEmpty);
      expect(d.places.unfinishedDestination, _goal);
      await fix(_goal.point, speed: 0);
      expect(d.places.unfinishedDestination, isNull);
    },
  );

  test(
    'stale preview cannot replace a route after location or preference changes',
    () async {
      final plan = await d.planTrip(_stops);
      d.setRoutePreferences(const RoutePreferences(avoidTolls: true));
      expect(await d.startPlan(plan), isNotNull);
      d.setRoutePreferences(const RoutePreferences());
      await fix(const LatLng(53.5005, 10));
      expect(d.canStartPlan(plan), isFalse);
      expect(await d.startPlan(plan), isNotNull);
      expect(d.route, isNull);
      expect(d.places.unfinishedDestination, isNull);
      expect(d.places.recent, isEmpty);
    },
  );

  test(
    'rerouting keeps unvisited stops, skip removes one, the final goal is counted once',
    () async {
      await begin();
      roads.goals.clear();
      expect(await d.rerouteStops(skip: true), isNull);
      await d.places.pendingWrites;
      expect(roads.goals, [_second.point, _goal.point]);
      expect(d.places.unfinishedVia, [_second]);
      expect(d.remainingStops, [_second, _goal]);
      roads.goals.clear();
      expect(await d.rerouteStops(), isNull);
      expect(roads.goals, [_second.point, _goal.point]);
      roads.goals.clear();
      expect(await d.rerouteStops(skip: true), isNull);
      await d.places.pendingWrites;
      expect(roads.goals, [_goal.point]);
      expect(d.remainingStops, [_goal]);
      expect(d.places.unfinishedVia, isEmpty);
      expect(d.places.recent.single.visits, 1);
      d.stopRoute();
      await d.places.pendingWrites;
      expect(d.places.unfinishedDestination, isNull);
      expect(d.remainingStops, isEmpty);
      expect(await d.rerouteStops(), isNotNull);
    },
  );

  test(
    'a failed or stale reroute preserves the previous route, visits and stop memory',
    () async {
      final plan = await begin();
      roads.fail = true;
      expect(await d.rerouteStops(skip: true), isNotNull);
      roads.fail = false;
      roads.wait = Completer<void>();
      final pending = d.rerouteStops(skip: true);
      await fix(const LatLng(53.5006, 10));
      roads.wait!.complete();
      expect(await pending, isNotNull);
      expect(d.route, same(plan.route));
      expect(d.remainingStops, _stops);
      expect(d.places.unfinishedVia, [_first, _second]);
      expect(d.places.recent.single.visits, 1);
    },
  );

  test(
    'recovery permits motion along the returned road before the next visit',
    () async {
      await begin();
      roads.wait = Completer<void>();
      final pending = d.rerouteStops();
      await fix(const LatLng(53.5006, 10));
      roads.wait!.complete();
      expect(await pending, isNull);
      expect(d.remainingStops, _stops);
    },
  );

  for (final withStops in [true, false]) {
    test(
      'Android Auto resumes exactly the saved route after restart (via: $withStops)',
      () async {
        if (withStops) {
          await begin();
          await fix(const LatLng(53.50120, 10));
        } else {
          expect(await d.navigate(_goal), isNull);
          await d.places.pendingWrites;
          expect(
            (jsonDecode(saved!)['unfinished'] as Map).containsKey('via'),
            isFalse,
          );
        }
        d.dispose();
        await start();
        expect(d.resumeGoal?.point, _goal.point);
        final expected = [if (withStops) _second.point];
        expect(d.places.unfinishedVia.map((p) => p.point), expected);
        roads.goals.clear();
        await send('attach');
        final suggestions = (await send('suggest', '')) as List;
        final row = suggestions.singleWhere((p) => p['journey'] == 'resume');
        expect(await send('route', row), isNull);
        expect(roads.goals, [...expected, _goal.point]);
        expect(d.viaPoints.map((p) => p.point), expected);
        expect(d.destination?.point, _goal.point);
        expect(d.resumeGoal, isNull);
      },
    );
  }

  test(
    'Android Auto compares ordered stops, rejects expired offers and switches without another request',
    () async {
      await begin();
      await send('attach');
      const active = {'routeId': 1};
      final prior = d.route;
      final options = await send('routeOptions', active) as List;
      expect(options, isNotEmpty);
      expect(d.route, same(prior));
      final stale = options.first['id'];
      await send('cancelRouteOptions');
      expect(
        await send('selectRoute', {...active, 'id': stale}),
        isA<String>(),
      );
      expect(d.route, same(prior));
      final updated = await send('routeOptions', active) as List;
      final requests = roads.goals.length;
      expect(
        await send('selectRoute', {...active, 'id': updated.first['id']}),
        isNull,
      );
      expect(roads.goals.length, requests);
      expect(d.route, isNot(same(prior)));
      expect(d.viaPoints, [_first, _second]);
      expect(await send('routeOptions', active), isA<String>());
    },
  );

  test(
    'car previews before starting and rejects an obsolete offer after moving off route',
    () async {
      await send('attach');
      final target = {
        'goal': {
          'lat': _goal.point.latitude,
          'lon': _goal.point.longitude,
          'name': _goal.name,
        },
      };
      final options = await send('routeOptions', target) as List;
      expect(d.destination, isNull);
      await fix(const LatLng(53.502, 10.01));
      expect(
        await send('selectRoute', {...target, 'id': options.single['id']}),
        isA<String>(),
      );
      expect(d.destination, isNull);
      final current = await send('routeOptions', target) as List;
      expect(
        await send('selectRoute', {...target, 'id': current.single['id']}),
        isNull,
      );
      expect(d.destination!.point, _goal.point);
    },
  );

  test(
    'a moving driver can select an option along the same road without losing the next stop',
    () async {
      await begin();
      final choices = await d.compareRoutes(_start, d.remainingStops);
      final offered = d.planForChoice(choices.first)!;
      await fix(const LatLng(53.5007, 10));
      expect(d.canStartPlan(offered), isTrue);
      expect(await d.startPlan(offered), isNull);
      expect(d.viaPoints, [_first, _second]);
      expect(d.progress!.meters, lessThan(d.route!.totalMeters));
      expect(offered.route.passes(const LatLng(53.5027, 10)), isFalse);
    },
  );

  for (final target in [_first, _goal]) {
    test(
      'forgetting ${target.name} invalidates the entire saved route and cached car action',
      () async {
        await begin();
        d.dispose();
        await start();
        await send('attach');
        final rows = (await send('suggest', '')) as List;
        final resume = rows.singleWhere((row) => row['journey'] == 'resume');
        expect(await d.places.forget(target), isTrue);
        expect(d.resumeGoal, isNull);
        expect(d.places.unfinishedVia, isEmpty);
        expect(jsonDecode(saved!)['unfinished'], isNull);
        expect(await send('route', resume), isNotNull);
        expect(d.route, isNull);
      },
    );
  }

  test(
    'history opt-out still permits navigation but retains no suggested stops',
    () async {
      await d.places.setHistoryEnabled(false);
      await begin();
      expect(d.viaPoints, [_first, _second]);
      expect(d.places.recent, isEmpty);
      expect(d.places.unfinishedDestination, isNull);
      expect(d.places.unfinishedVia, isEmpty);
      await d.places.setHistoryEnabled(true);
      await fix(const LatLng(53.50120, 10));
      expect(d.places.unfinishedDestination, isNull);
    },
  );

  test(
    'a stop passed before the initial history write completes stays visited',
    () async {
      writing = Completer<void>();
      final plan = await d.planTrip(_stops);
      expect(await d.startPlan(plan), isNull);
      final advance = fix(const LatLng(53.50120, 10));
      writing!.complete();
      await advance;
      expect(d.visitedStops, 1);
      expect(d.places.unfinishedVia, [_second]);
    },
  );

  test(
    'a GPS update during deletion cannot bring back a forgotten journey',
    () async {
      await begin();
      final pending = d.places.forget(_first);
      await fix(const LatLng(53.50120, 10));
      expect(await pending, isTrue);
      expect(d.places.unfinishedDestination, isNull);
      expect(d.places.unfinishedVia, isEmpty);
    },
  );

  test(
    'a late final-stop skip cannot replace the trip from an outdated origin',
    () async {
      await begin();
      expect(await d.rerouteStops(skip: true), isNull);
      await d.places.pendingWrites;
      final active = d.route;
      roads.wait = Completer<void>();
      final pending = d.rerouteStops(skip: true);
      await fix(const LatLng(53.5006, 10));
      roads.wait!.complete();
      expect(await pending, isNotNull);
      expect(d.route, same(active));
      expect(d.remainingStops, [_second, _goal]);
    },
  );
}
