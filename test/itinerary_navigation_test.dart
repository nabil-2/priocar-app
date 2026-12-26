import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/cameras.dart';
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
  LatLng? sharedGate;
  LatLng? rejectedGate, snappedOrigin, snappedEnd;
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
    if (rejectedGate == destination) {
      throw const RouteException(
        'Keine durchgehende Offline-Autoroute gefunden.',
      );
    }
    if (sharedGate case final gate?) {
      final point = [gate.longitude, gate.latitude];
      return {
        'code': 'Ok',
        'waypoints': [
          {'location': point},
          {'location': point},
        ],
        'routes': [
          {
            'distance': 0.0,
            'duration': 0.0,
            'geometry': {
              'coordinates': [point, point],
            },
          },
        ],
      };
    }
    final start = snappedOrigin ?? here;
    final end = snappedEnd ?? destination;
    return {
      'code': 'Ok',
      if (snappedOrigin != null)
        'waypoints': [
          {
            'location': [start.longitude, start.latitude],
          },
          {
            'location': [destination.longitude, destination.latitude],
          },
        ],
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [start.longitude, start.latitude],
              [end.longitude, end.latitude],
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

  final fixed = <Camera>[];
  @override
  Future<CameraIndex> fixedCameraCatalog() async => CameraIndex(fixed);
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
    'a nearby selected street is usable across a courtyard without falsifying GPS',
    () async {
      const gate = LatLng(53.5, 10.001);
      final plan = await d.planTrip([_goal], from: gate);
      expect(d.canStartPlan(plan), isTrue);
      expect(d.needsApproach(plan), isFalse);
      expect(await d.startPlan(plan), isNull);
      expect(d.here, _start);
      expect(d.route, same(plan.route));
      expect(d.route!.points.first, gate);
      expect(d.progress!.type, 'approach');
      expect(d.progress!.offRoute, isFalse);
      expect(d.progress!.meters, plan.route.totalMeters);
      expect(d.progress!.atDestination, isFalse);
      final phone = RoadScene();
      for (final frame in [
        phone.frame(d, null, phone: true),
        RoadScene().frame(d, null, phone: false),
      ]) {
        expect((frame!['access'] as List).single, [53.5, 10.0, 53.5, 10.001]);
        expect((frame['path'] as Float64List).take(2), [53.5, 10.001]);
      }
      const closer = LatLng(53.5, 10.0003);
      await fix(closer, speed: 0);
      final moved = phone.frame(d, null, phone: true)!;
      expect((moved['access'] as List).single, [53.5, 10.0003, 53.5, 10.001]);
      expect(moved.containsKey('path'), isFalse);
      await fix(gate, speed: 0);
      expect(d.progress!.type, isNot('approach'));
      expect(phone.frame(d, null, phone: true)!['access'], isEmpty);
      expect(d.entryOrigin, isNull);
      d.stopRoute();
      expect(d.approachingRoad, isFalse);
    },
  );

  test(
    'the exit stays visible on a small phone until the driver chooses a zoom',
    () async {
      const gate = LatLng(53.5, 10.004);
      final plan = await d.planTrip([_goal], from: gate);
      roads.sharedGate = gate;
      expect(await d.startPlan(plan), isNull);
      final scene = RoadScene()..viewport(360, 390, 8, 42, 76);
      final initial = scene.frame(d, null, phone: true)!['camera'] as List;
      expect(initial.take(2), [53.5, 10.0]);
      expect(initial[2], inInclusiveRange(14.5, 15.25));
      expect(initial[5], isFalse);
      expect(scene.zoom(2.5), isTrue);
      final changed = scene.frame(d, null, phone: true)!['camera'] as List;
      expect(changed[2], (initial[2] as double) + 2.5);
      expect(d.here, _start);
      expect(d.route, same(plan.route));
    },
  );

  test(
    'an approaching camera is measured from the real position until road entry',
    () async {
      const gate = LatLng(53.5, 10.001);
      const end = Place('Museum am Tor', LatLng(53.503, 10.001));
      final plan = await d.planTrip([end], from: gate);
      d.fixed.add(
        const Camera(LatLng(53.50027, 10.001), 'Blitzer', street: 'Am Tor'),
      );
      d.setWarnings(true);
      expect(await d.startPlan(plan), isNull);
      await fix(_start, speed: 0);
      expect(d.approachingRoad, isTrue);
      expect(d.nearby, hasLength(1));
      expect(d.warning!.meters, greaterThan(65));
      await fix(gate, speed: 0);
      expect(d.approachingRoad, isFalse);
      expect(d.warning!.meters, closeTo(30, 1));
    },
  );

  test(
    'a walk to the mapped road delays departure and does not inflate driving time',
    () async {
      const gate = LatLng(53.5, 10.001);
      final plan = await d.planTrip([_goal], from: gate);
      expect(await d.startPlan(plan), isNull);
      final report = d.reports.current!;
      for (var i = 0; i < 6; i++) {
        await fix(LatLng(53.5, 10.0001 + i * .00002), speed: 1.5);
        expect(d.approachingRoad, isTrue);
        expect(report.departure, isNull);
        expect(report.motion.fixes, 0);
      }
      await fix(gate, speed: 4);
      expect(d.approachingRoad, isFalse);
      expect(report.departure, d.now);
      expect(report.motion.fixes, 1);
      expect(report.motion.meters, 0);
    },
  );

  test(
    'a short final leg is not an arrival before the approach is complete',
    () async {
      const gate = LatLng(53.5, 10.001);
      const near = Place('Haus am Tor', LatLng(53.5001, 10.001));
      final plan = await d.planTrip([near], from: gate);
      expect(plan.route.totalMeters, lessThan(15));
      expect(await d.startPlan(plan), isNull);
      await fix(const LatLng(53.5, 10.0002), speed: 0);
      expect(d.approachingRoad, isTrue);
      expect(d.progress!.atDestination, isFalse);
      expect(d.places.unfinishedDestination, near);
      await fix(near.point, speed: 0);
      expect(d.approachingRoad, isFalse);
      expect(d.places.unfinishedDestination, isNull);
    },
  );

  test(
    'GPS already snapped to the selected entrance starts the exact plan without a fake detour',
    () async {
      const entrance = LatLng(53.5, 10.003);
      final plan = await d.planTrip(_stops, from: entrance);
      expect(d.needsApproach(plan), isTrue);
      roads.sharedGate = const LatLng(53.5, 10.0025);
      expect(await d.startPlan(plan), isNotNull);
      expect(d.destination, isNull);
      roads.sharedGate = entrance;
      expect(await d.startPlan(plan), isNull);
      expect(d.route, same(plan.route));
      expect(d.viaPoints, [_first, _second]);
      expect(d.approachingRoad, isTrue);
      expect(d.progress!.meters, plan.route.totalMeters);
      await fix(entrance, speed: 0);
      expect(d.approachingRoad, isFalse);
    },
  );

  test(
    'driving to a distant chosen start keeps the chosen route and all visits',
    () async {
      const manual = LatLng(53.5, 10.015);
      final plan = await d.planTrip(_stops, from: manual);
      expect(d.needsApproach(plan), isTrue);
      expect(await d.startPlan(plan), isNull);
      expect(roads.goals.last, manual);
      expect(d.route!.points, [_start, ...plan.route.points]);
      expect(d.remainingStops.map((s) => s.point), [
        manual,
        ..._stops.map((s) => s.point),
      ]);
      expect(d.route!.seconds, plan.route.seconds! + 20);
      expect(d.toNextStop, greaterThan(950));
      expect(d.progress!.offRoute, isFalse);
      expect(d.destination, _goal);
    },
  );

  test(
    'a full plan can resume from memory with the approach as a ninth via',
    () async {
      const manual = LatLng(53.5, 10.015);
      final visits = List.generate(
        9,
        (i) => Place('Besuch $i', LatLng(53.501 + i * .001, 10)),
      );
      final plan = await d.planTrip(visits, from: manual);
      expect(await d.startPlan(plan), isNull);
      expect(d.viaPoints, hasLength(9));
      await d.places.pendingWrites;
      expect(d.places.unfinishedVia, hasLength(9));
      expect(d.places.unfinishedVia.first.point, manual);
      expect(d.places.unfinishedDestination!.point, visits.last.point);
      d.dispose();
      await start();
      expect(d.places.unfinishedVia.map((p) => p.point), [
        manual,
        ...visits.take(8).map((p) => p.point),
      ]);
    },
  );

  test('a mismatched approach cannot replace a checked detour', () async {
    final active = await begin();
    const gate = LatLng(53.5, 10.015);
    final planned = await d.planTrip(_stops, from: gate);
    final checked = PlannedTrip(
      route: planned.route,
      arrivals: planned.arrivals,
      stops: planned.stops,
      origin: gate,
      preferences: planned.preferences,
      customOrigin: true,
      preserveGeometry: true,
    );
    roads.goals.clear();
    roads.snappedEnd = const LatLng(53.5, 10.0151);
    expect(await d.startPlan(checked), contains('geprüften Route'));
    expect(roads.goals, [gate]);
    expect(d.route, same(active.route));
    expect(d.remainingStops, _stops);
    roads.snappedEnd = null;
    expect(await d.startPlan(checked), isNull);
    expect(d.route!.points, [_start, ...checked.route.points]);
  });

  test('a failed approach cannot destroy the running route', () async {
    final active = await begin();
    final planned = await d.planTrip([
      _first,
    ], from: const LatLng(53.54, 10.04));
    roads.fail = true;
    expect(await d.startPlan(planned), isNotNull);
    expect(d.route, same(active.route));
    expect(d.remainingStops, _stops);
  });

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
    'a rejected zero-length local lead requires proof from the next road',
    () async {
      const entrance = LatLng(53.5, 10.003);
      final plan = await d.planTrip(_stops, from: entrance);
      roads.rejectedGate = entrance;
      roads.goals.clear();
      expect(await d.startPlan(plan), isNotNull);
      roads.snappedOrigin = const LatLng(53.5, 10.00298);
      expect(await d.startPlan(plan), isNotNull);
      expect(d.destination, isNull);
      roads.snappedOrigin = entrance;
      expect(await d.startPlan(plan), isNull);
      expect(roads.goals, [
        for (var i = 0; i < 3; i++) ...[entrance, _first.point],
      ]);
      expect(d.route, same(plan.route));
      expect(d.approachingRoad, isTrue);
      expect(d.remainingStops, _stops);
    },
  );

  test(
    'automatic recovery in the phone background needs no Android Auto',
    () async {
      const channel = MethodChannel('priocar/device');
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'startTrip' ? true : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final plan = await begin();
      expect(await d.startTrip(), isTrue);
      d.active(false);
      expect(d.visible || d.projecting, isFalse);
      expect(d.tripActive, isTrue);
      roads.goals.clear();
      for (var i = 0; i < 5; i++) {
        await fix(LatLng(53.5001 + .00009 * i, 10.002));
        d.routing.tick();
      }
      await Future<void>.delayed(Duration.zero);
      expect(roads.goals, _stops.map((s) => s.point));
      expect(d.route, isNot(same(plan.route)));
      expect(d.remainingStops, _stops);
      expect(d.working, isFalse);
      d.stopTrip();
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

  test(
    'restored rest stops require a new check on phone and Android Auto',
    () async {
      await d.places.unfinished(
        _goal,
        via: [Place('Pause', _second.point, restStop: true)],
      );
      await d.places.pendingWrites;
      d.dispose();
      await start();
      final rest = d.places.unfinishedVia.single;
      expect(rest.restStop, isTrue);
      roads.goals.clear();
      await expectLater(
        d.planTrip([rest, _goal]),
        throwsA(isA<RouteException>()),
      );
      await send('attach');
      final rows = (await send('suggest', '')) as List;
      final row = rows.singleWhere((p) => p['journey'] == 'resume');
      expect(await send('route', row), contains('Rastplatz'));
      expect(await send('routeOptions', {'goal': row}), contains('Rastplatz'));
      expect(roads.goals, isEmpty);
      expect(d.route, isNull);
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
