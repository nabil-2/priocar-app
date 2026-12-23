import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Gps extends GeolocatorPlatform {
  final services = StreamController<ServiceStatus>.broadcast();
  final streams = <StreamController<Position>>[];
  Completer<LocationPermission>? checking;
  int prompts = 0;
  bool enabled = true;
  @override
  Future<bool> isLocationServiceEnabled() async => enabled;
  @override
  Future<LocationPermission> checkPermission() async =>
      checking == null ? LocationPermission.whileInUse : await checking!.future;
  @override
  Future<LocationPermission> requestPermission() async {
    prompts++;
    return LocationPermission.whileInUse;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => services.stream;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    final stream = StreamController<Position>.broadcast();
    streams.add(stream);
    return stream.stream;
  }

  void emit({double lat = 53.55, double accuracy = 4}) => streams.last.add(
    Position(
      latitude: lat,
      longitude: 10.01,
      timestamp: DateTime.now().toUtc(),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 1,
      heading: 90,
      headingAccuracy: 1,
      speed: 10,
      speedAccuracy: .2,
      hasHeading: true,
      hasSpeed: true,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const device = MethodChannel('priocar/device');
  final calls = <MethodCall>[];
  late GeolocatorPlatform previous;
  late _Gps gps;
  late Drive d;
  setUp(() {
    previous = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    SharedPreferences.setMockInitialValues({
      'lights': false,
      'warnings': false,
      'roadLimits.v1': false,
    });
    calls.clear();
    messenger.setMockMethodCallHandler(device, (call) async {
      calls.add(call);
      return null;
    });
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    d = Drive(
      feed: CameraFeed(endpoint: 'native'),
      services: RouteService(),
      places: PlaceLibrary.memory(),
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(device, null);
    messenger.setMockMessageHandler('flutter/assets', null);
    GeolocatorPlatform.instance = previous;
    unawaited(gps.services.close());
    for (final stream in gps.streams) {
      unawaited(stream.close());
    }
  });

  testWidgets(
    'a location button tap during startup survives a pending permission check',
    (t) async {
      gps.checking = Completer<LocationPermission>();
      final initial = d.startGps();
      await t.pump();
      unawaited(d.startGps(ask: true));
      gps.checking!.complete(LocationPermission.denied);
      await initial;
      await t.pump();
      expect(gps.prompts, 1);
      expect(gps.streams, hasLength(1));
      d.dispose();
    },
  );

  testWidgets('only a measured position starts direct camera updates', (
    t,
  ) async {
    await d.start();
    d.setWarnings(true, mode: CameraMode.direct);
    d.example();
    await t.pump();
    expect(calls.where((c) => c.method == 'nearby'), isEmpty);
    await d.startGps();
    gps.emit();
    await t.pump();
    final call = calls.singleWhere((c) => c.method == 'nearby');
    expect(call.arguments['lat'], 53.55);
    d.example();
    await t.pump();
    expect(calls.where((c) => c.method == 'nearby'), hasLength(1));
    expect(d.sourceStatus, contains('Beispiel'));
    d.active(false);
    d.dispose();
  });

  testWidgets('a speed limit opt-out during preference loading persists', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({
      'roadLimits.v1': true,
      'warnings': false,
    });
    final initial = d.start();
    d.setOnlineLimits(false);
    await initial;
    expect(d.onlineLimits, isFalse);
    expect(
      (await SharedPreferences.getInstance()).getBool('roadLimits.v1'),
      isFalse,
    );
    d.dispose();
  });

  testWidgets(
    'active GPS reconnects after stream errors with bounded backoff',
    (t) async {
      await d.startGps();
      gps.emit();
      await t.pump();
      expect(d.located, isTrue);
      gps.streams.last.addError(StateError('receiver'));
      await t.pump();
      expect(d.located, isFalse);
      expect(gps.streams.single.hasListener, isFalse);
      await t.pump(const Duration(seconds: 1));
      expect(gps.streams, hasLength(2));
      unawaited(gps.streams.last.close());
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(gps.streams, hasLength(2));
      await t.pump(const Duration(seconds: 1));
      expect(gps.streams, hasLength(3));
      gps.emit();
      await t.pump();
      expect(d.located, isTrue);
      unawaited(gps.streams.last.close());
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(gps.streams, hasLength(4));
      unawaited(gps.streams.last.close());
      await t.pump();
      d.active(false);
      await t.pump(const Duration(minutes: 1));
      expect(gps.streams, hasLength(4));
      d.dispose();
    },
  );
}
