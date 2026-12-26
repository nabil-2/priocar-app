import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/map.dart' show navigationLink;
import 'package:priobike/drive/road_scene.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_overview.dart';
import 'package:priobike/drive/signals.dart';

const _start = LatLng(53.55, 9.99);
const _mid = LatLng(53.55, 9.9902);
const _bend = LatLng(53.55, 9.9904);
const _after = LatLng(53.5502, 9.9904);
const _end = LatLng(53.5504, 9.9904);
const _goal = Place('Ziel', _end);
const _shared = Place('Geteilter Ort', LatLng(52.52, 13.405));

typedef _Frame = Map<String, Object>;

List<double> _coords(LatLng p) => [p.latitude, p.longitude];
List<Object> _camera(_Frame frame) => frame['camera'] as List<Object>;
List<List<Object>> _pins(_Frame frame) => frame['pins'] as List<List<Object>>;
List<Object> _pin(_Frame frame, String id) =>
    _pins(frame).singleWhere((pin) => pin[0] == id);

class _Drive extends Drive {
  @override
  DateTime now = DateTime.utc(2026, 12, 21, 12);

  @override
  bool get located => here != null;

  void fix(LatLng point, {double? bearing = 90, double speed = 36}) {
    now = now.add(const Duration(seconds: 1));
    here = point;
    heading = bearing;
    accuracy = 3;
    kmh = speed;
    progress = route?.progress(point);
  }

  void navigateToGoal() {
    route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              for (final p in [_start, _bend, _end]) [p.longitude, p.latitude],
            ],
          },
        },
      ],
    });
    destination = _goal;
    progress = route!.progress(here!);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RoadScene scene;
  late _Drive d;
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('priocar/device'),
          (_) async => null,
        );
    scene = RoadScene();
    d = _Drive();
  });
  tearDown(() {
    d.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('priocar/device'), null);
  });

  test(
    'phone and projection propagate layers independently from the route',
    () async {
      d.fix(_start);
      const channel = MethodChannel('priocar/traffic');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => true);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await d.trafficKey('status');
      d.setTraffic(true);
      for (final phone in [true, false]) {
        final scene = RoadScene();
        d.setBaseMap(BaseMap.terrain);
        final f = scene.frame(d, null, phone: phone)!;
        expect(f['terrain'], true);
        expect(f['satellite'], false);
        expect(f['tomTom'], true);
        expect(f['traffic'], true);
        d.setBaseMap(BaseMap.satellite);
        final next = scene.frame(d, null, phone: phone)!;
        expect(next['satellite'], true);
        expect(next['terrain'], false);
        expect(next.containsKey('path'), false);
        d.offlineMode = true;
        final offline = scene.frame(d, null, phone: phone)!;
        expect(offline['traffic'], false);
        expect(offline['satellite'], false);
        d.offlineMode = false;
      }
    },
  );

  test(
    'full building heights are independent of graphics mode and sent as deltas',
    () {
      d.fix(_start);
      for (final phone in [true, false]) {
        final scene = RoadScene();
        expect(scene.frame(d, null, phone: phone)!['buildings3d'], isTrue);
        d.setPerformanceMode(false);
        expect(scene.frame(d, null, phone: phone)?['buildings3d'], isNull);
        d.setBuildings3d(false);
        expect(scene.frame(d, null, phone: phone)!['buildings3d'], isFalse);
        scene.reset();
        expect(scene.frame(d, null, phone: phone)!['buildings3d'], isFalse);
        d.setBuildings3d(true);
      }
    },
  );

  test(
    'both displays keep the chosen graphics profile across delta frames',
    () {
      d.fix(_start);
      for (final phone in [true, false]) {
        final display = RoadScene();
        expect(
          display.frame(d, null, phone: phone)!['performanceMode'],
          isTrue,
        );
        d.setPerformanceMode(false);
        expect(
          display.frame(d, null, phone: phone)!['performanceMode'],
          isFalse,
        );
        expect(
          display.frame(d, null, phone: phone)?['performanceMode'],
          isNull,
        );
        display.reset();
        expect(
          display.frame(d, null, phone: phone)!['performanceMode'],
          isFalse,
        );
        d.setPerformanceMode(true);
        expect(
          display.frame(d, null, phone: phone)!['performanceMode'],
          isTrue,
        );
      }
    },
  );

  test(
    'starting guidance resets a flat explored view once, rerouting and layers do not',
    () {
      d.fix(_start);
      scene.frame(d, null, phone: true);
      scene.tilt(0);
      scene.zoom(-4);
      scene.explore();
      d.navigateToGoal();
      final initial = scene.frame(d, null, phone: true)!;
      expect(scene.follow, isTrue);
      expect(scene.northUp, isFalse);
      expect(_camera(initial)[4], 50.0);
      expect(_camera(initial)[2], greaterThan(16));
      scene.tilt(0);
      scene.frame(d, null, phone: true);
      scene.explore();
      d.setBaseMap(BaseMap.satellite);
      d.navigateToGoal();
      expect(scene.frame(d, null, phone: true)!.containsKey('camera'), isFalse);
      expect(scene.follow, isFalse);
      expect(scene.northUp, isTrue);
    },
  );

  test(
    'guidance starts in perspective when the preview closes a frame later',
    () {
      d.fix(_start);
      scene.frame(d, null, phone: true);
      scene.tilt(0);
      scene.zoom(-4);
      scene.frame(d, _shared, phone: true);
      d.navigateToGoal();
      final pending = scene.frame(d, _shared, phone: true)!;
      expect(pending.containsKey('camera'), isFalse);
      expect(scene.follow, isFalse);
      final started = scene.frame(d, null, phone: true)!;
      expect(_camera(started)[4], 50.0);
      expect(_camera(started)[2], greaterThan(16));
      expect(scene.follow, isTrue);
    },
  );

  test(
    'a different destination starts a new driving view while replacing a live route',
    () {
      d.fix(_start);
      d.navigateToGoal();
      scene.frame(d, null, phone: true);
      scene.tilt(0);
      scene.explore();
      d.navigateToGoal();
      d.destination = _shared;
      final started = scene.frame(d, null, phone: true)!;
      expect(_camera(started)[4], 50.0);
      expect(scene.follow, isTrue);
    },
  );

  test(
    'cold start shows no fictitious car and glides to the first distant fix',
    () {
      final initial = scene.frame(d, null)!;
      expect(_pins(initial), isEmpty);
      expect(_camera(initial), [
        ..._coords(hamburg),
        14.0,
        0.0,
        0.0,
        false,
        false,
      ]);
      expect(scene.frame(d, null), isNull);

      d.fix(_shared.point, bearing: null, speed: 0);
      final first = scene.frame(d, null)!;
      expect(_camera(first).take(2), _coords(_shared.point));
      expect(_camera(first).skip(3), [0.0, 50.0, false, true]);
      expect(_pin(first, 'car')[3], 'dot');
      expect(scene.frame(d, null), isNull);
    },
  );

  for (final phone in [true, false]) {
    test(
      'street evidence survives deltas and clears on reset (phone=$phone)',
      () {
        d.garage.select(Vehicle.gt3rs);
        d.fix(_start);
        final moving = scene.frame(d, null, phone: phone)!;
        expect(moving['streetAccuracy'], 3);
        expect(moving['streetCourse'], 90);
        d.fix(_start, bearing: null);
        expect(scene.frame(d, null, phone: phone)!['streetCourse'], -1);
        d.fix(_start);
        expect(scene.frame(d, null, phone: phone)!['streetCourse'], 90);
        scene.reset();
        d.accuracy = 32;
        final lost = scene.frame(d, null, phone: phone)!;
        expect(lost['streetAccuracy'], 0);
        expect(lost['streetCourse'], -1);
      },
    );

    test(
      'stationary 3D view works before a course is known (phone=$phone)',
      () {
        d.fix(_start, bearing: null, speed: 0);
        final initial = scene.frame(d, null, phone: phone)!;
        expect(_camera(initial).skip(3).take(3), [0.0, 50.0, false]);
        expect(_pin(initial, 'car')[3], 'dot');
        scene.recenter(toggle: true);
        expect(_camera(scene.frame(d, null, phone: phone)!).skip(3).take(3), [
          0.0,
          0.0,
          false,
        ]);
        scene.recenter(toggle: true);
        expect(_camera(scene.frame(d, null, phone: phone)!).skip(3).take(3), [
          0.0,
          50.0,
          false,
        ]);
        // A reported course while stopped can be noise.
        d.fix(_start, bearing: 215, speed: 0);
        expect(scene.frame(d, null, phone: phone), isNull);
        d.fix(_mid, bearing: 90);
        expect(_camera(scene.frame(d, null, phone: phone)!).skip(3).take(3), [
          90.0,
          50.0,
          true,
        ]);
      },
    );
  }

  test(
    'follows a moving fix and sends no geometry or markers on an unchanged frame',
    () {
      d.fix(_start);
      final moving = scene.frame(d, null)!;
      expect(_camera(moving).skip(3), [90.0, 50.0, true, false]);
      expect(_pin(moving, 'car'), ['car', ..._coords(_start), 'car', 5, 90.0]);
      expect(scene.follow, isTrue);
      expect(scene.frame(d, null), isNull);

      d.fix(_mid);
      final next = scene.frame(d, null)!;
      expect(_camera(next).take(2), _coords(_mid));
      expect(_camera(next).last, isTrue);
      expect(_pin(next, 'car').skip(1).take(2), _coords(_mid));
      expect(next.containsKey('path'), isFalse);
      expect(scene.frame(d, null), isNull);
    },
  );

  test(
    'a shared pin wins over the first GPS fix until accepted or dismissed',
    () {
      final pending = scene.frame(d, _shared)!;
      expect(scene.follow, isFalse);
      expect(_camera(pending), [
        ..._coords(_shared.point),
        16.0,
        0.0,
        0.0,
        false,
        false,
      ]);
      expect(_pin(pending, 'goal').skip(1).take(2), _coords(_shared.point));
      d.fix(_start);
      final located = scene.frame(d, _shared)!;
      expect(located.containsKey('camera'), isFalse);
      expect(_pins(located).map((p) => p[0]), ['goal', 'car']);

      final replaced = scene.frame(d, _goal)!;
      expect(_camera(replaced).take(2), _coords(_end));
      expect(_camera(replaced).last, isTrue);
      expect(_pins(replaced).where((p) => p[0] == 'goal'), hasLength(1));
      final dismissed = scene.frame(d, null)!;
      expect(scene.follow, isTrue);
      expect(_camera(dismissed).take(2), _coords(_start));
      expect(_camera(dismissed).last, isTrue);
      expect(_pins(dismissed).single[0], 'car');
    },
  );

  test(
    'panning leaves pins live, recentering resumes follow and north-up preserves car direction',
    () {
      d.fix(_start);
      scene.frame(d, null);
      scene.explore();
      d.fix(_mid);
      final explored = scene.frame(d, null)!;
      expect(scene.follow, isFalse);
      expect(explored.keys, ['pins']);
      expect(_pin(explored, 'car').skip(1).take(2), _coords(_mid));

      scene.recenter();
      final centered = scene.frame(d, null)!;
      expect(scene.follow, isTrue);
      expect(centered.keys, ['camera']);
      expect(_camera(centered).take(2), _coords(_mid));
      scene.recenter(toggle: true);
      expect(_camera(scene.frame(d, null)!).skip(3).take(3), [0.0, 0.0, false]);
      d.fix(_bend);
      final north = scene.frame(d, null)!;
      expect(_camera(north).skip(3).take(3), [0.0, 0.0, false]);
      expect(_pin(north, 'car').last, 90.0);
      scene.recenter(toggle: true);
      expect(_camera(scene.frame(d, null)!).skip(3).take(3), [
        90.0,
        50.0,
        true,
      ]);
    },
  );

  test('high zoom keeps the 3D model on the route without changing GPS', () {
    d.garage.select(Vehicle.gt3rs);
    const raw = LatLng(53.550018, 9.9902);
    d.fix(raw);
    d.navigateToGoal();
    final onRoad = d.progress!.remaining.first;
    expect(onRoad.latitude, closeTo(53.55, .000001));
    for (final delta in [0.0, 2.0, 3.0, 4.0]) {
      if (delta != 0) {
        expect(scene.zoom(delta), isTrue);
        d.fix(raw);
        d.garage.select(Vehicle.gt3rs);
      }
      final frame = scene.frame(d, null)!;
      expect(_camera(frame).take(2), _coords(onRoad));
      if (frame.containsKey('pins')) {
        expect(_pin(frame, 'car').skip(1).take(2), _coords(onRoad));
      }
      expect(d.here, raw);
    }
    d.fix(raw, bearing: 270);
    final reverse = scene.frame(d, null)!;
    expect(_camera(reverse).take(2), _coords(raw));
    const courtyard = LatLng(53.55012, 9.9902);
    d.fix(courtyard);
    final far = scene.frame(d, null)!;
    expect(_camera(far).take(2), _coords(courtyard));
  });

  test(
    'a pinch changes follow zoom immediately and retains it across fixes',
    () {
      expect(scene.zoom(1), isFalse);
      d.fix(_start);
      final initial = _camera(scene.frame(d, null)!)[2] as double;
      expect(scene.zoom(double.nan), isFalse);
      expect(scene.frame(d, null), isNull);
      expect(scene.zoom(-1.5), isTrue);
      final pinch = scene.frame(d, null)!;
      expect(pinch.keys, ['camera']);
      expect(_camera(pinch)[2], closeTo(initial - 1.5, 1e-8));
      expect(scene.follow, isTrue);
      expect(scene.frame(d, null), isNull);

      d.fix(_mid, speed: 90);
      final moving = _camera(scene.frame(d, null)!);
      expect(moving.take(2), _coords(_mid));
      expect(moving[2], closeTo(initial - 1.5, 1e-8));
      expect(moving.skip(3).take(3), [90.0, 50.0, true]);
      expect(scene.zoom(0), isTrue);
      expect(_camera(scene.frame(d, null)!), moving);
      expect(scene.zoom(100), isTrue);
      expect(_camera(scene.frame(d, null)!)[2], 24.5);
      d.fix(const LatLng(53.55, 10.001));
      expect(_camera(scene.frame(d, null)!)[2], 24.5);
      expect(scene.zoom(-100), isTrue);
      expect(_camera(scene.frame(d, null)!)[2], 5);
      scene.recenter(resetZoom: true);
      d.fix(_bend);
      expect(_camera(scene.frame(d, null)!)[2], closeTo(initial, 1e-8));
    },
  );

  test(
    'absolute tilt preserves pinch zoom and heading through fixes and 2D',
    () {
      expect(scene.tilt(20), isFalse);
      d.fix(_start);
      scene.frame(d, null);
      scene.zoom(-1.25);
      final zoom = _camera(scene.frame(d, null)!)[2];
      expect(scene.tilt(double.nan), isFalse);
      expect(scene.tilt(double.infinity), isFalse);
      expect(scene.frame(d, null), isNull);
      expect(scene.tilt(31.75), isTrue);
      final changed = scene.frame(d, null)!;
      expect(changed.keys, ['camera']);
      expect(_camera(changed).take(6), [
        ..._coords(_start),
        zoom,
        90.0,
        31.75,
        true,
      ]);
      expect(scene.frame(d, null), isNull);
      d.fix(_mid, speed: 72);
      expect(_camera(scene.frame(d, null)!).take(6), [
        ..._coords(_mid),
        zoom,
        90.0,
        31.75,
        true,
      ]);
      expect(scene.tilt(0), isTrue);
      expect(scene.northUp, isTrue);
      expect(_camera(scene.frame(d, null)!).skip(2).take(4), [
        zoom,
        0.0,
        0.0,
        false,
      ]);
      scene.recenter(toggle: true);
      expect(_camera(scene.frame(d, null)!).skip(2).take(4), [
        zoom,
        90.0,
        31.75,
        true,
      ]);
      scene.recenter(resetZoom: true);
      expect(_camera(scene.frame(d, null)!)[4], 31.75);
      expect(scene.tilt(80), isTrue);
      expect(_camera(scene.frame(d, null)!)[4], 60);
    },
  );

  test('tilt can leave 2D at rest and does not invent a heading', () {
    d.fix(_start, bearing: null, speed: 0);
    scene.frame(d, null);
    scene.recenter(toggle: true);
    scene.frame(d, null);
    expect(scene.tilt(24.5), isTrue);
    expect(scene.northUp, isFalse);
    expect(_camera(scene.frame(d, null)!).skip(3).take(3), [0, 24.5, false]);
    d.fix(_mid);
    expect(_camera(scene.frame(d, null)!).skip(3).take(3), [90, 24.5, true]);
  });

  test('a preview keeps its own pitch until dismissed', () {
    d.fix(_start);
    scene.frame(d, null);
    scene.tilt(27);
    scene.frame(d, null);
    scene.frame(d, _goal);
    expect(scene.flat, isTrue);
    expect(scene.toggleExploredPitch(), 27);
    expect(scene.flat, isFalse);
    expect(scene.tilt(0), isFalse);
    expect(scene.flat, isTrue);
    expect(scene.tilt(51), isFalse);
    expect(scene.flat, isFalse);
    expect(scene.follow, isFalse);
    expect(scene.frame(d, _goal), isNull);
    expect(_camera(scene.frame(d, null)!)[4], 27);
  });

  test('a seeded picker toggles to 3D on the very first tap', () {
    expect(_camera(scene.frame(d, _shared, phone: true)!)[4], 0);
    expect(scene.flat, isTrue);
    expect(scene.toggleExploredPitch(), 50);
    expect(scene.flat, isFalse);
    expect(scene.toggleExploredPitch(), 0);
    expect(scene.frame(d, _shared, phone: true), isNull);
  });

  test(
    'full and remaining views reuse the path and resume the chosen follow zoom and tilt',
    () {
      d.fix(_mid);
      d.navigateToGoal();
      expect(scene.viewport(320, 180, 24, 36, 66), isFalse);
      scene.frame(d, null);
      scene.zoom(-2);
      scene.tilt(33.25);
      final manual = _camera(scene.frame(d, null)!)[2];
      List<Object> fitted(Iterable<LatLng> points) {
        final fit = fitRouteOverview(
          points,
          width: 320,
          height: 180,
          top: 24,
          bottom: 36,
          left: 10,
          right: 66,
        );
        return [..._coords(fit.point), fit.zoom, 0.0, 0.0, false];
      }

      scene.showOverview(RouteOverview.full);
      final full = scene.frame(d, null)!;
      expect(scene.follow, isFalse);
      expect(scene.overview, RouteOverview.full);
      expect(full['tail'], [-1, null, null]);
      expect(full.containsKey('path'), isFalse);
      expect(_camera(full).take(6), fitted(d.route!.points));
      d.fix(_after);
      final live = scene.frame(d, null)!;
      expect(live.keys, ['pins']);
      expect(_pin(live, 'car').skip(1).take(2), _coords(_after));

      scene.showOverview(RouteOverview.remaining);
      final rest = scene.frame(d, null)!;
      expect(scene.overview, RouteOverview.remaining);
      expect(rest['tail'], [2, ..._coords(_after)]);
      expect(rest.containsKey('path'), isFalse);
      expect(_camera(rest).take(6), fitted(d.progress!.remaining));
      expect(_camera(rest)[2], greaterThan(_camera(full)[2] as double));
      expect(scene.frame(d, null), isNull);
      expect(scene.tilt(7.5), isFalse);
      expect(scene.viewport(640, 280, 24, 36, 66), isFalse);
      expect(scene.frame(d, null), isNull);

      scene.showOverview(RouteOverview.full);
      expect(scene.frame(d, null)!['tail'], [-1, null, null]);
      scene.recenter();
      final resumed = scene.frame(d, null)!;
      expect(scene.overview, isNull);
      expect(scene.follow, isTrue);
      expect(resumed['tail'], [2, ..._coords(_after)]);
      expect(_camera(resumed).take(6), [
        ..._coords(_after),
        manual,
        90.0,
        33.25,
        true,
      ]);
      expect(resumed.containsKey('path'), isFalse);
    },
  );

  test('phone switches guidance paint without resending the same tail', () {
    d.fix(_mid);
    d.navigateToGoal();
    scene.frame(d, null, phone: true);
    scene.showOverview(RouteOverview.remaining);
    final fitted = scene.frame(d, null, phone: true)!;
    expect(fitted['routeOverview'], true);
    expect(fitted.containsKey('tail'), isFalse);
    scene.recenter();
    final resumed = scene.frame(d, null, phone: true)!;
    expect(resumed['routeOverview'], false);
    expect(resumed.containsKey('tail'), isFalse);
    scene.showOverview(RouteOverview.remaining);
    expect(scene.frame(d, null, phone: true)!['routeOverview'], true);
    scene.reset();
    expect(scene.frame(d, null, phone: true)!['routeOverview'], false);
  });

  test(
    'remaining view refits for progress, reroutes and insets without GPS jitter',
    () {
      d.fix(_mid);
      d.navigateToGoal();
      scene.frame(d, null);
      scene.showOverview(RouteOverview.remaining);
      final initial = _camera(scene.frame(d, null)!);
      d.fix(const LatLng(53.55, 9.99021));
      final slight = scene.frame(d, null)!;
      expect(slight.containsKey('tail'), isTrue);
      expect(slight.containsKey('camera'), isFalse);
      d.fix(_after);
      final advanced = scene.frame(d, null)!;
      expect(_camera(advanced).take(2), isNot(initial.take(2).toList()));
      expect(advanced['tail'], [2, ..._coords(_after)]);
      expect(scene.viewport(480, 300, 10, 70, 50), isTrue);
      final resized = scene.frame(d, null)!;
      expect(resized.keys, ['camera']);
      expect(scene.viewport(480, 300, 10, 70, 50), isFalse);
      expect(scene.frame(d, null), isNull);
      expect(scene.viewport(480, 300, 60, 20, 10), isTrue);
      final shifted = scene.frame(d, null)!;
      expect(shifted.keys, ['camera']);
      expect(_camera(shifted)[0], greaterThan(_camera(resized)[0] as double));
      expect(_camera(shifted)[1], lessThan(_camera(resized)[1] as double));
      d.navigateToGoal();
      final rerouted = scene.frame(d, null)!;
      expect(rerouted['path'], hasLength(6));
      expect(rerouted['tail'], [2, ..._coords(_after)]);
      expect(_camera(rerouted).take(6), _camera(shifted).take(6).toList());
      expect(scene.overview, RouteOverview.remaining);
    },
  );

  for (final mode in RouteOverview.values) {
    test('panning the ${mode.name} overview stays manual until route end', () {
      d.fix(_mid);
      d.navigateToGoal();
      scene.frame(d, null);
      scene.showOverview(mode);
      scene.frame(d, null);
      scene.explore();
      expect(scene.zoom(1), isFalse);
      expect(scene.viewport(700, 300, 10, 30, 30), isFalse);
      d.fix(_after);
      final pan = scene.frame(d, null)!;
      expect(pan.containsKey('camera'), isFalse);
      expect(pan.containsKey('path'), isFalse);
      expect(scene.overview, mode);
      expect(scene.follow, isFalse);
      if (mode == RouteOverview.remaining) {
        expect(pan['tail'], [2, ..._coords(_after)]);
      } else {
        expect(pan.containsKey('tail'), isFalse);
      }
      d.stopRoute();
      final stopped = scene.frame(d, null)!;
      expect(scene.overview, isNull);
      expect(scene.follow, isTrue);
      expect(stopped['path'], isEmpty);
      expect(_camera(stopped).take(2), _coords(_after));
      expect(_pins(stopped).single.first, 'car');
    });
  }

  test(
    'accepting a destination sends the complete path once then trims its leading segment',
    () {
      d.fix(_start);
      scene.frame(d, _goal);
      d.navigateToGoal();
      final accepted = scene.frame(d, null)!;
      expect(scene.follow, isTrue);
      expect(_camera(accepted).take(2), _coords(_start));
      expect(accepted['path'], isA<Float64List>());
      expect(accepted['path'], [
        ..._coords(_start),
        ..._coords(_bend),
        ..._coords(_end),
      ]);
      expect(accepted['tail'], [3, ..._coords(_start)]);
      const codec = StandardMessageCodec();
      expect(codec.decodeMessage(codec.encodeMessage(accepted)), accepted);
      expect(scene.frame(d, null), isNull);

      for (final (point, count) in [(_mid, 3), (_after, 2), (_end, 1)]) {
        d.fix(point);
        final update = scene.frame(d, null)!;
        expect(update.containsKey('path'), isFalse);
        expect(update['tail'], [count, ..._coords(point)]);
        expect(scene.frame(d, null), isNull);
      }
      d.stopRoute();
      final cleared = scene.frame(d, null)!;
      expect(cleared['path'], isEmpty);
      expect(_pins(cleared).single[0], 'car');
      expect(scene.frame(d, null), isNull);
    },
  );

  test(
    'a detour restores the full line, returning to the route trims again',
    () {
      d.fix(_mid);
      d.navigateToGoal();
      scene.frame(d, null);
      d.fix(const LatLng(53.552, 9.99));
      expect(d.progress!.offRoute, isTrue);
      final detour = scene.frame(d, null)!;
      expect(detour['tail'], [-1, null, null]);
      expect(detour.containsKey('path'), isFalse);
      d.fix(_after);
      final back = scene.frame(d, null)!;
      expect(back['tail'], [2, ..._coords(_after)]);
      expect(back.containsKey('path'), isFalse);
      d.navigateToGoal();
      final reroute = scene.frame(d, null)!;
      expect(reroute['path'], hasLength(6));
      expect(reroute['tail'], [2, ..._coords(_after)]);
    },
  );

  test(
    'a pending location temporarily replaces the flag without changing the existing route',
    () {
      d.fix(_start);
      d.navigateToGoal();
      scene.frame(d, null);
      final pending = scene.frame(d, _shared)!;
      expect(_pin(pending, 'goal').skip(1).take(2), _coords(_shared.point));
      expect(pending.containsKey('path'), isFalse);
      scene.recenter();
      final centered = scene.frame(d, _shared)!;
      expect(_camera(centered).take(2), _coords(_start));
      expect(centered.containsKey('pins'), isFalse);
      final restored = scene.frame(d, null)!;
      expect(_pin(restored, 'goal').skip(1).take(2), _coords(_end));
      expect(restored.containsKey('path'), isFalse);
    },
  );

  test(
    'reset resends overlays for a new renderer or clears a previous route',
    () {
      d.fix(_mid);
      d.navigateToGoal();
      scene.frame(d, null);
      scene.explore();
      scene.reset();
      final reload = scene.frame(d, null)!;
      expect(
        reload.keys,
        unorderedEquals([
          'performanceMode',
          'buildings3d',
          'satellite',
          'terrain',
          'traffic',
          'tomTom',
          'camera',
          'tail',
          'pins',
          'path',
          'avatar',
          'focus',
          'speedMps',
          'streetAccuracy',
          'streetCourse',
          'vehicleLights',
          'vehicleDoors',
          'vehiclePaint',
          'approachingStop',
        ]),
      );
      expect(reload['performanceMode'], d.performanceMode);
      expect(reload['avatar'], 'arrow');
      expect(reload['focus'], isFalse);
      expect(reload['speedMps'], 0.0);
      expect(reload['streetAccuracy'], 0.0);
      expect(reload['streetCourse'], -1.0);
      expect(reload['vehicleLights'], 0);
      expect(reload['vehicleDoors'], 0);
      expect(reload['vehiclePaint'], 0);
      expect(reload['approachingStop'], isFalse);
      expect(_camera(reload).last, isFalse);
      expect(reload['tail'], [3, ..._coords(_mid)]);
      d.stopRoute();
      scene.reset();
      final empty = scene.frame(d, null)!;
      expect(empty['path'], isEmpty);
      expect(_pins(empty).single[0], 'car');
    },
  );

  test(
    'active cameras replace duplicates, revert and disappear with the source',
    () {
      d.fix(_start);
      const fixed = Camera(_bend, 'Fest');
      const mobile = Camera(_end, 'Mobil', mobile: true);
      d.nearby = [fixed, fixed, mobile];
      d.warning = const CameraHit(mobile, 80);
      final active = scene.frame(d, null)!;
      expect(_pins(active).map((p) => p[3]), ['camera', 'activeMobile', 'car']);
      expect(_pin(active, 'active'), [
        'active',
        ..._coords(_end),
        'activeMobile',
        2,
        0.0,
      ]);
      d.warning = const CameraHit(fixed, 40);
      expect(_pins(scene.frame(d, null)!).map((p) => p[3]), [
        'mobile',
        'active',
        'car',
      ]);
      d.warning = null;
      expect(_pins(scene.frame(d, null)!).map((p) => p[3]), [
        'camera',
        'mobile',
        'car',
      ]);
      d.nearby = [];
      expect(_pins(scene.frame(d, null)!).single[0], 'car');
      expect(scene.frame(d, null), isNull);
    },
  );

  test(
    'stale phases turn neutral, and losing the approach removes the signal',
    () {
      d.fix(_start);
      final catalog = LaneCatalog.fromJson({
        'lanes': [
          [
            4,
            'J',
            '1',
            'A',
            'B',
            'K',
            9.9904,
            53.55,
            9.9902,
            53.55,
            9.9906,
            53.55,
            9.9908,
            53.55,
          ],
        ],
      });
      d.approach = Approach(catalog.lanes.single, 27);
      for (final (phase, icon) in [
        (Phase.red, 'red'),
        (Phase.prepare, 'prepare'),
        (Phase.green, 'green'),
        (Phase.amber, 'amber'),
        (Phase.red, 'red'),
      ]) {
        d.history = History([SignalEvent(d.now, phase)], d.now);
        final frame = scene.frame(d, null)!;
        expect(_pin(frame, 'light'), [
          'light',
          ..._coords(_bend),
          icon,
          3,
          0.0,
        ]);
      }
      d.now = d.now.add(const Duration(seconds: 9));
      expect(_pin(scene.frame(d, null)!, 'light')[3], 'unknown');
      d.approach = null;
      expect(_pins(scene.frame(d, null)!).single[0], 'car');
    },
  );

  test(
    'changing demo mode resets follow, dropping GPS clears the last marker',
    () {
      d.fix(_start);
      scene.frame(d, null);
      scene.explore();
      d.example();
      final demo = scene.frame(d, null)!;
      expect(scene.follow, isTrue);
      expect(_camera(demo).take(2), _coords(hamburg));
      expect(_camera(demo)[3], closeTo(104.28, 1e-8));
      expect(_camera(demo).last, isTrue);
      d.demo = false;
      d.here = null;
      final lost = scene.frame(d, null)!;
      expect(lost['pins'], isEmpty);
      expect(scene.frame(d, null), isNull);
      d.fix(_start, bearing: null, speed: 0);
      expect(_pin(scene.frame(d, null)!, 'car')[3], 'dot');
    },
  );

  test(
    'Google Maps navigation sends only the destination and driving settings',
    () {
      for (final p in [_end, const LatLng(-33.86701, -70.67364)]) {
        final uri = Uri.parse(navigationLink(p).toString());
        expect(uri.origin, 'https://www.google.com');
        expect(uri.path, '/maps/dir/');
        expect(uri.queryParametersAll, {
          'api': ['1'],
          'destination': ['${p.latitude},${p.longitude}'],
          'travelmode': ['driving'],
          'dir_action': ['navigate'],
        });
        expect(uri.userInfo, isEmpty);
        expect(uri.fragment, isEmpty);
      }
    },
  );
}
