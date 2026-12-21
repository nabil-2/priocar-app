import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';

class _Gps extends GeolocatorPlatform {
  final stream = StreamController<Position>();
  Duration? interval;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    interval = (locationSettings as AndroidSettings).intervalDuration;
    return stream.stream;
  }
}

class _Trip extends Drive {
  _Trip() : super(feed: CameraFeed(endpoint: 'native'));
  @override
  DateTime now = DateTime.utc(2026, 12, 21, 11);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Gps gps;
  late GeolocatorPlatform old;
  late _Trip d;
  final updates = <Map>[];
  setUp(() {
    old = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    d = _Trip();
    updates.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'startTrip') return true;
      if (call.method == 'panel') updates.add(call.arguments as Map);
      return null;
    });
  });
  tearDown(() {
    d.dispose();
    gps.stream.close();
    GeolocatorPlatform.instance = old;
    messenger.setMockMethodCallHandler(channel, null);
  });
  testWidgets(
    '500 ms heartbeat survives a hidden activity and stops with the trip',
    (tester) async {
      await tester.pump(const Duration(seconds: 1));
      expect(updates, isEmpty);
      expect(await d.startTrip(), isTrue);
      await tester.pump();
      expect(updates, hasLength(1));
      expect(gps.interval, const Duration(milliseconds: 500));
      d.active(false);
      await tester.pump(const Duration(milliseconds: 499));
      expect(updates, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(updates, hasLength(2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(updates, hasLength(3));
      expect(gps.stream.hasListener, isTrue, reason: d.location);
      d.stopTrip(native: true);
      await tester.pump(const Duration(seconds: 1));
      expect(gps.stream.hasListener, isFalse);
      expect(updates, hasLength(3));
      expect(d.tripActive, isFalse);
    },
  );
  testWidgets('camera fields require consent and a fresh GPS fix', (
    tester,
  ) async {
    await d.startTrip();
    await tester.pump();
    expect(gps.stream.hasListener, isTrue, reason: d.location);
    await tester.pump();
    const position = LatLng(53.54435, 10.01925);
    gps.stream.add(
      Position(
        longitude: position.longitude,
        latitude: position.latitude,
        timestamp: d.now,
        accuracy: 4,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 80,
        headingAccuracy: 5,
        speed: 5,
        speedAccuracy: 1,
        hasHeading: true,
        hasSpeed: true,
      ),
    );
    await tester.pump();
    final warning = CameraHit(
      Camera(position, 'Fest · 50 km/h', street: 'Testweg', direction: 135),
      207.8,
    );
    d.warning = warning;
    expect(d.panel, isEmpty);
    d.setWarnings(true, mode: CameraMode.direct);
    await tester.pump();
    d.warning = warning;
    await tester.pump(const Duration(milliseconds: 500));
    expect(updates.last, {
      'metres': 208,
      'street': 'Testweg',
      'direction': 135.0,
    });
    d.now = d.now.add(const Duration(milliseconds: 2201));
    await tester.pump(const Duration(milliseconds: 500));
    expect(updates.last, isEmpty);
    d.setWarnings(false);
    expect(d.panel, isEmpty);
    d.stopTrip();
    await tester.pump();
  });
  test('the built-in simulated drive cannot be sent to a head unit', () async {
    d.demo = true;
    expect(await d.startTrip(), isFalse);
    expect(d.panel, isEmpty);
    expect(updates, isEmpty);
  });
}
