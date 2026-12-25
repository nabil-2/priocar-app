import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_cameras.dart';

class _Drive extends Drive {
  @override
  DateTime now = DateTime.utc(2026, 1, 1);
  @override
  bool get located => gps;
  bool gps = true, reverse = false, stale = false;
  @override
  bool get reversing => reverse;
  @override
  bool get readyForRoute => !stale && super.readyForRoute;
  @override
  bool get warnings => enabled;
  bool enabled = true;
  @override
  CameraMode get cameraMode => mode;
  CameraMode mode = CameraMode.direct;
  @override
  CameraIndex? get cameraIndex => index;
  CameraIndex? index;
  final refreshes = <bool>[];
  List<double>? box;
  Completer<RouteCameraData?> request = Completer();
  @override
  Future<RouteCameraData?> routeCameraLookup(
    List<double> bounds, {
    required bool refresh,
  }) {
    box = bounds;
    refreshes.add(refresh);
    return request.future;
  }

  void tick([int seconds = 1]) {
    now = now.add(Duration(seconds: seconds));
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final route = DriveRoute.fromOsrm({
    'code': 'Ok',
    'routes': [
      {
        'geometry': {
          'coordinates': [
            [10, 53],
            [10, 53.2],
          ],
        },
      },
    ],
  });
  const side = Camera(LatLng(53.08, 10.004), 'Fest');
  const far = Camera(LatLng(53.08, 10.028), 'Fest');
  const mobile = Camera(LatLng(53.15, 10.0001), 'Mobil', mobile: true);
  late _Drive d;
  late RouteCameras preview;
  Future<void> settle() => Future<void>.delayed(Duration.zero);
  setUp(() {
    d = _Drive();
  });
  tearDown(() {
    preview.dispose();
    d.dispose();
  });
  test(
    'refresh immediately, read local result after update, expire mobile and respect opt out',
    () async {
      preview = RouteCameras(d, [route]);
      expect(d.refreshes, [true]);
      expect(d.box!.first, lessThan(53));
      expect(d.box![2], greaterThan(53.2));
      d.request.complete(const RouteCameraData([side, far], busy: true));
      await settle();
      expect(preview.items, [side]);
      d.request = Completer();
      d.tick(2);
      expect(d.refreshes, [true]);
      d.tick(1);
      expect(d.refreshes, [true, false]);
      d.request.complete(RouteCameraData([side, far, mobile], mobile: d.now));
      await settle();
      expect(preview.items, unorderedEquals([side, mobile]));
      expect(preview.status, isNull);
      d.request = Completer();
      d.tick(600);
      expect(preview.items, [side]);
      d.enabled = false;
      d.tick();
      d.request.complete(RouteCameraData([side, mobile], mobile: d.now));
      await settle();
      expect(preview.items, isEmpty);
      expect(preview.status, isNull);
    },
  );
  test(
    'no direct call until enabled, picks up late offline data and rejects inactive response',
    () async {
      d.enabled = false;
      preview = RouteCameras(d, [route]);
      d.enabled = true;
      d.mode = CameraMode.offline;
      d.tick();
      d.index = CameraIndex([side, far]);
      d.tick();
      await settle();
      expect(preview.items, [side]);
      expect(d.refreshes, isEmpty);
      d.mode = CameraMode.direct;
      d.tick();
      expect(preview.items, isEmpty);
      d.mode = CameraMode.offline;
      d.tick();
      d.request.complete(RouteCameraData([mobile], mobile: d.now));
      await settle();
      expect(preview.items, [side]);
    },
  );

  test(
    'stale GPS, demo and reverse immediately retire direct route snapshots and pending reads',
    () async {
      preview = RouteCameras(d, [route]);
      for (final pause in <void Function(bool)>[
        (value) => d.stale = value,
        (value) => d.gps = !value,
        (value) => d.demo = value,
        (value) => d.reverse = value,
      ]) {
        d.request.complete(RouteCameraData([side, mobile], mobile: d.now));
        await settle();
        expect(preview.items, unorderedEquals([side, mobile]));
        final stale = d.request = Completer();
        d.tick(61);
        expect(preview.busy, isTrue);
        pause(true);
        d.tick();
        expect(preview.items, isEmpty);
        expect(preview.busy, isFalse);
        final count = d.refreshes.length;
        d.tick(30);
        expect(d.refreshes.length, count);
        d.request = Completer();
        pause(false);
        d.tick();
        expect(d.refreshes.length, count + 1);
        expect(d.refreshes.last, isTrue);
        stale.complete(RouteCameraData([mobile], mobile: d.now));
        await settle();
        expect(preview.items, isEmpty);
        expect(preview.busy, isTrue);
      }
      d.request.complete(null);
      await settle();
    },
  );

  test(
    'a mobile pin only hides a coincident fixed camera while current',
    () async {
      const fixed = Camera(LatLng(53.15, 10.0001), 'Fest');
      preview = RouteCameras(d, [route]);
      d.request.complete(RouteCameraData([mobile, fixed], mobile: d.now));
      await settle();
      expect(preview.items, [mobile]);
      d.request = Completer();
      d.tick(600);
      expect(preview.items, [fixed]);
      d.request.complete(null);
      await settle();
      expect(preview.items, [fixed]);
    },
  );

  test(
    'a clock rollback hides future mobile reports and refreshes the snapshot',
    () async {
      preview = RouteCameras(d, [route]);
      d.request.complete(RouteCameraData([side, mobile], mobile: d.now));
      await settle();
      expect(preview.items, unorderedEquals([side, mobile]));
      d.request = Completer();
      d.tick(-10);
      expect(preview.items, [side]);
      expect(d.refreshes, [true, true]);
      d.request.complete(null);
      await settle();
    },
  );

  test('offline pins do not require a live GPS fix', () async {
    d.gps = false;
    d.mode = CameraMode.offline;
    d.index = CameraIndex([side, far]);
    preview = RouteCameras(d, [route]);
    await settle();
    expect(preview.items, [side]);
    expect(d.refreshes, isEmpty);
  });

  test(
    'route channel uses measured fix independently of local bounding box',
    () async {
      const channel = MethodChannel('priocar/device');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final feed = CameraFeed(endpoint: 'native');
      d.enabled = false;
      preview = RouteCameras(d, [route]);
      final box = RouteCameras.cameraBounds(route.points);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'stopCameras') return null;
        expect(call.method, 'routeCameras');
        expect(call.arguments['lat'], hamburg.latitude);
        expect(call.arguments['lon'], hamburg.longitude);
        expect(call.arguments['bounds'], box);
        expect(call.arguments['speed'], 10.0);
        expect(call.arguments['refresh'], true);
        return jsonEncode({
          'mobile': d.now.millisecondsSinceEpoch,
          'fixed': 0,
          'busy': false,
          'rows': [
            {'id': -1, 'type': 8, 'lat': 53.15, 'lon': 10.0001, 'mobile': true},
          ],
        });
      });
      final result = await feed.routeSnapshot(
        box,
        here: hamburg,
        refresh: true,
        kmh: 36,
        heading: 34,
        clock: () => d.now,
      );
      expect(result!.rows.single.mobile, isTrue);
      expect(feed.nearby(hamburg, d.now), isEmpty);
      feed.clear();
      messenger.setMockMethodCallHandler(channel, null);
    },
  );
}
