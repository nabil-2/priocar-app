import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/displays_page.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Gps extends GeolocatorPlatform {
  final stream = StreamController<Position>.broadcast();
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      stream.stream;
  void sample(Drive d, double accuracy) {
    stream.add(
      Position(
        longitude: 10.02,
        latitude: 53.57,
        timestamp: d.now,
        accuracy: accuracy,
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
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final old = GeolocatorPlatform.instance;
  late Drive d;
  late _Gps gps;
  late List<MethodCall> calls;
  Object? availability;
  var granted = true;
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'warnings': false,
      'cameraMode': 'bundled',
      'roadLimits.v1': false,
    });
    d = Drive();
    d.phoneAttached();
    GeolocatorPlatform.instance = gps = _Gps();
    calls = [];
    availability = null;
    granted = true;
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      if (c.method == 'panel') return availability;
      if (c.method == 'startTrip' && c.arguments != null) return granted;
      if (c.method == 'displayStatus') {
        return {
          'picture': true,
          'pictureAllowed': false,
          'live': true,
          'overlay': false,
          'promotions': false,
        };
      }
      if (c.method == 'displaySettings' || c.method == 'startTrip') return true;
      return null;
    });
  });
  tearDown(() {
    gps.stream.close();
    GeolocatorPlatform.instance = old;
    messenger.setMockMethodCallHandler(channel, null);
  });
  List<MethodCall> starts() =>
      calls.where((c) => c.method == 'startTrip').toList();
  Map last() => calls.lastWhere((c) => c.method == 'panel').arguments as Map;

  testWidgets('mini and phone agree on arrival only on the final leg', (
    t,
  ) async {
    await d.start();
    gps.sample(d, 4);
    await t.pump();
    d.route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [10.02, 53.57],
              [10.021, 53.57],
            ],
          },
          'distance': 66,
          'duration': 9,
        },
      ],
    });
    for (final (type, text) in [
      ('arrive', 'Ziel erreicht'),
      ('turn', 'Rechts abbiegen'),
    ]) {
      d.progress = RouteProgress(
        remaining: const [],
        offRoute: false,
        type: type,
        meters: 16,
        instruction: type == 'arrive' ? 'Ziel voraus' : text,
        turnMeters: type == 'arrive' ? 16 : 7,
        street: 'Kanalstraße',
      );
      await t.pump(const Duration(milliseconds: 500));
      expect(last()['turnInfo'], containsPair('cue', text));
    }
    d.dispose();
  });

  for (final indicator in [QuickDisplay.status, QuickDisplay.capsule]) {
    testWidgets('automatic trip follows actual permission for $indicator', (
      t,
    ) async {
      d.displays.set(picture: false, indicator: indicator);
      granted = false;
      await d.start();
      gps.sample(d, 4);
      await t.pump();
      expect(d.tripActive, isFalse);
      expect(starts(), hasLength(1));
      granted = true;
      availability = true;
      d.displays.permissionsChanged();
      await t.pump();
      expect(d.tripActive, isTrue);
      expect(d.displays.automatic, isTrue);
      expect(last(), containsPair('indicator', indicator.name));
      availability = false;
      await t.pump(const Duration(milliseconds: 500));
      expect(d.tripActive, isFalse);
      expect(d.displays.paused, isFalse);
      gps.sample(d, 4);
      await t.pump();
      expect(starts(), hasLength(2));
      expect(calls.where((c) => c.method == 'stopTrip'), hasLength(1));
      expect(await d.startTrip(), isTrue);
      await t.pump(const Duration(milliseconds: 500));
      expect(
        d.tripActive,
        isTrue,
        reason: 'Explicit service survives revoked display permission',
      );
      d.dispose();
    });
  }

  testWidgets('closing the last allowed surface ends only an automatic trip', (
    t,
  ) async {
    await d.start();
    gps.sample(d, 4);
    await t.pump();
    availability = false;
    d.displays.set(picture: false, indicator: QuickDisplay.capsule);
    await t.pump();
    expect(d.tripActive, isFalse);
    availability = 'media';
    d.displays.set(picture: true);
    await t.pump();
    expect(d.tripActive, isTrue);
    expect(d.displays.automatic, isFalse);
    d.displays.set(picture: false, indicator: QuickDisplay.off);
    await t.pump();
    expect(
      d.tripActive,
      isTrue,
      reason: 'An explicit media action took ownership',
    );
    d.dispose();
  });

  testWidgets('detaching a phone cancels its automatic GPS service', (t) async {
    await d.start();
    gps.sample(d, 4);
    await t.pump();
    expect(d.tripActive, isTrue);
    d.phoneDetached();
    await t.pump();
    expect(d.tripActive, isFalse);
    expect(starts(), hasLength(1));
    d.dispose();
  });

  testWidgets(
    'automatic trip needs GPS and a manual stop persists until explicitly restarted',
    (t) async {
      await d.start();
      await t.pump();
      expect(starts(), isEmpty);
      gps.sample(d, 50);
      await t.pump();
      expect(starts(), isEmpty);
      gps.sample(d, 5);
      await t.pump();
      expect(starts(), hasLength(1));
      expect(d.displays.automatic, isTrue);
      expect(last(), containsPair('indicator', 'status'));
      expect(last(), containsPair('value', 'camera'));
      expect(last(), containsPair('picture', true));
      d.active(false);
      await t.pump(const Duration(milliseconds: 500));
      expect(last(), containsPair('fix', true));
      d.stopTrip(native: true);
      d.active(true);
      await t.pump();
      gps.sample(d, 4);
      await t.pump();
      expect(starts(), hasLength(1));
      expect(d.tripActive, isFalse);
      expect(d.displays.paused, isTrue);
      expect(await d.startTrip(), isTrue);
      expect(d.displays.automatic, isFalse);
      d.displays.set(picture: false, indicator: QuickDisplay.off);
      await t.pump();
      expect(
        d.tripActive,
        isTrue,
        reason: 'Explicitly started foreground notice remains independent',
      );
      d.stopTrip();
      d.dispose();
    },
  );

  testWidgets(
    'stored disabled preference, independent surfaces and demo exclusion',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'mini.picture': false,
        'mini.indicator': 'off',
        'mini.value': 'signal',
        'warnings': false,
      });
      await d.start();
      gps.sample(d, 5);
      await t.pump();
      expect(starts(), isEmpty);
      d.displays.set(indicator: QuickDisplay.status);
      await t.pump();
      expect(starts(), hasLength(1));
      expect(last(), containsPair('picture', false));
      expect(last(), containsPair('value', 'signal'));
      d.displays.set(picture: true, indicator: QuickDisplay.off);
      await t.pump();
      expect(last(), containsPair('indicator', 'off'));
      expect(d.tripActive, isTrue);
      d.displays.set(picture: false);
      await t.pump();
      expect(d.tripActive, isFalse);
      d.example();
      d.displays.set(picture: true, indicator: QuickDisplay.capsule);
      await t.pump();
      expect(starts(), hasLength(1));
      expect(
        (await SharedPreferences.getInstance()).getString('mini.indicator'),
        'capsule',
      );
      d.dispose();
    },
  );

  testWidgets('demo suspends automatic GPS but does not turn it off', (
    t,
  ) async {
    await d.start();
    gps.sample(d, 4);
    await t.pump();
    expect(d.tripActive, isTrue);
    d.example();
    await t.pump();
    expect(d.tripActive, isFalse);
    expect(d.displays.paused, isFalse);
    await d.startGps();
    gps.sample(d, 4);
    await t.pump();
    expect(starts(), hasLength(2));
    d.stopTrip();
    d.example();
    await d.startGps();
    gps.sample(d, 4);
    await t.pump();
    expect(starts(), hasLength(2));
    d.dispose();
  });

  testWidgets(
    'editing only the chip value never re-enables opted out surfaces',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'mini.picture': false,
        'mini.indicator': 'off',
        'mini.value': 'camera',
        'warnings': false,
      });
      final loading = d.start();
      d.displays.set(value: QuickValue.signal);
      await loading;
      gps.sample(d, 3);
      await t.pump();
      expect(d.displays.enabled, isFalse);
      expect(starts(), isEmpty);
      final saved = await SharedPreferences.getInstance();
      expect(saved.getBool('mini.picture'), isFalse);
      expect(saved.getString('mini.indicator'), 'off');
      expect(saved.getString('mini.value'), 'signal');
      d.dispose();
    },
  );

  testWidgets('early opt-out is kept while preferences load', (t) async {
    final starting = d.start();
    d.displays.set(picture: false, indicator: QuickDisplay.off);
    await starting;
    gps.sample(d, 5);
    await t.pump();
    expect(starts(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('mini.picture'), isFalse);
    expect(prefs.getString('mini.indicator'), 'off');
    d.dispose();
  });

  testWidgets(
    'each permission requires a tap and all controls fit with large text',
    (t) async {
      t.view.physicalSize = const Size(320, 540);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MaterialApp(theme: driveTheme(), home: DisplaysPage(d)),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label);
        await t.scrollUntilVisible(target, 120);
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await tap('Bild im Bild in Android erlauben');
      await tap('🔴18s');
      expect(d.displays.value, QuickValue.signal);
      await tap('Live-Benachrichtigungen erlauben');
      await tap('Kamera-Kapsel');
      expect(d.displays.indicator, QuickDisplay.capsule);
      expect(d.displays.picture, isTrue);
      expect(
        calls
            .where((c) => c.method == 'displaySettings')
            .map((c) => c.arguments),
        ['picture', 'status'],
      );
      await tap('Einblenden über anderen Apps erlauben');
      expect(calls.last.arguments, 'capsule');
      await tap('Aus');
      expect(d.displays.indicator, QuickDisplay.off);
      expect(d.displays.picture, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );
}
