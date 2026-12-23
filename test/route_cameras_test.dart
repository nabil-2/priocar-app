import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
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
  bool get located => true;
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
  final route = DriveRoute.fromGuidance(
    Float64List.fromList([53, 10, 53.2, 10]),
  )!;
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
