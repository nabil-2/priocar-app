import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/road_scene.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:priobike/drive/signals.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _lane = LaneCatalog.fromJson({
  'lanes': [
    [
      42,
      'junction',
      'link',
      'in',
      'out',
      'group',
      10,
      53,
      10,
      52.9999,
      10,
      53.0001,
      10,
      53.0002,
    ],
  ],
}).lanes.single;
final _epoch = DateTime.utc(2026, 12, 21, 12);
DateTime _at(int seconds) => _epoch.add(Duration(seconds: seconds));
const _goal = Place('Ziel', LatLng(53.502, 10));

class _Gps extends GeolocatorPlatform {
  final fixes = StreamController<Position>.broadcast();
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      fixes.stream;
}

class _Routes extends RouteService {
  @override
  Future<DriveRoute> directions(LatLng here, LatLng destination) async =>
      DriveRoute.fromOsrm({
        'code': 'Ok',
        'routes': [
          {
            'geometry': {
              'coordinates': [
                [10, 53.50],
                [10, 53.502],
              ],
            },
          },
        ],
      });
}

class _Drive extends Drive {
  _Drive() : super(services: _Routes(), places: PlaceLibrary.memory());
  @override
  DateTime now = _epoch;
}

class _SignalDrive extends _Drive {
  @override
  bool get located => true;
  @override
  bool get stoppedForComparison => kmh <= 1.5;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const device = MethodChannel('priocar/device');
  const projection = MethodChannel('priocar/projection');
  late _Drive d;
  late _Gps gps;
  late GeolocatorPlatform previous;

  setUp(() {
    previous = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      device,
      (call) async => call.method == 'startTrip',
    );
    d = _Drive();
  });
  tearDown(() {
    gps.fixes.close();
    GeolocatorPlatform.instance = previous;
    messenger.setMockMessageHandler('flutter/assets', null);
    messenger.setMockMethodCallHandler(device, null);
    messenger.setMockMethodCallHandler(projection, null);
  });

  Future<void> start(WidgetTester t) async {
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    await d.start();
    await t.pump();
  }

  Future<void> fix(
    WidgetTester t,
    int sec, {
    double speed = 0,
    bool known = true,
    double accuracy = 4,
    double lat = 53.5,
  }) async {
    d.now = _at(sec);
    gps.fixes.add(
      Position(
        longitude: 10,
        latitude: lat,
        timestamp: d.now,
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 2,
        speed: speed,
        speedAccuracy: .2,
        hasSpeed: known,
      ),
    );
    await t.pump();
  }

  testWidgets(
    'selection and both preferences survive a restart and an outstanding startup read',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'vehicle': 'bad-id',
        'vehicleAtRed': false,
      });
      await start(t);
      expect(d.garage.vehicle, Vehicle.arrow);
      expect(d.garage.onRed, isFalse);
      d.garage.select(Vehicle.rs7);
      d.garage.setOnRed(true);
      d.garage.setHold(false);
      d.dispose();
      d = _Drive();
      await start(t);
      expect(d.garage.vehicle, Vehicle.rs7);
      expect(d.garage.onRed, isTrue);
      expect(d.garage.hold, isFalse);
      d.dispose();
      d = _Drive();
      final pending = d.start();
      d.garage.select(Vehicle.bodo);
      d.garage.setOnRed(false);
      await pending;
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get('vehicle'), 'bodo');
      expect(prefs.get('vehicleAtRed'), false);
      expect(d.garage.hold, isFalse);
      d.dispose();
    },
  );

  testWidgets(
    'no focus on cold start, unknown speed or stale fixes, exit on motion or background',
    (t) async {
      await start(t);
      await fix(t, 0);
      d.garage.show();
      expect(d.garage.focused, isFalse);
      d.garage.select(Vehicle.gt3rs);
      expect(d.garage.focused, isFalse);
      await fix(t, 1, known: false);
      d.garage.show();
      expect(d.garage.focused, isFalse);
      await fix(t, 2, accuracy: 18);
      expect(d.garage.available, isFalse);
      await fix(t, 3);
      d.garage.show();
      expect(d.garage.focused, isTrue);
      await fix(t, 4, speed: .6);
      expect(d.garage.focused, isFalse);
      await fix(t, 5);
      expect(d.garage.focused, isFalse);
      d.garage.show();
      d.now = _at(8);
      await t.pump(const Duration(seconds: 3));
      expect(d.garage.focused, isFalse);
      await fix(t, 9);
      expect(d.garage.focused, isFalse);
      d.garage.show();
      d.active(false);
      expect(d.garage.focused, isFalse);
      d.dispose();
    },
  );

  testWidgets('resuming a background trip publishes a lost fix to the phone', (
    t,
  ) async {
    await start(t);
    d.garage.select(Vehicle.rs6);
    await fix(t, 0);
    expect(await d.startTrip(), isTrue);
    d.active(false);
    d.now = _at(9);
    await t.pump(const Duration(seconds: 9));
    expect(d.located, isFalse);
    var updated = false;
    d.addListener(() {
      if (d.visible && !d.located && !d.garage.focused) updated = true;
    });
    d.active(true);
    expect(updated, isTrue);
    d.dispose();
  });

  for (final (second, speed, focused) in [
    (2, 0.0, true),
    (2, 5.0, false),
    (9, 0.0, false),
  ]) {
    testWidgets(
      'explicit start before GPS, first fix after ${second}s at $speed m/s',
      (t) async {
        await start(t);
        d.garage.select(Vehicle.rs6);
        expect(await d.startTrip(), isTrue);
        expect(d.garage.focused, isFalse);
        await fix(t, second, speed: speed);
        expect(d.garage.focused, focused);
        d.garage.dismiss();
        await fix(t, second + 1);
        expect(d.garage.focused, isFalse);
        d.dispose();
      },
    );
  }

  testWidgets(
    'trip and route start/end fire while stationary, but rerouting does not',
    (t) async {
      await start(t);
      await fix(t, 0);
      d.garage.select(Vehicle.rs3);
      expect(await d.startTrip(), isTrue);
      expect(d.garage.focused, isTrue);
      d.garage.dismiss();
      d.stopTrip();
      expect(d.garage.focused, isTrue);
      d.garage.dismiss();
      expect(await d.navigate(_goal), isNull);
      expect(d.garage.focused, isTrue);
      d.garage.dismiss();
      expect(await d.continueRoute(_goal), isNull);
      expect(d.garage.focused, isFalse);
      d.stopRoute();
      expect(d.garage.focused, isTrue);
      await fix(t, 1, speed: 10);
      expect(await d.navigate(_goal), isNull);
      expect(d.garage.focused, isFalse);
      await fix(t, 2, speed: 10, lat: 53.501);
      for (var i = 3; i <= 9; i++) {
        await fix(t, i, lat: 53.502);
      }
      expect(d.reports.last?.arrived, isTrue);
      expect(d.garage.focused, isTrue);
      d.garage.dismiss();
      d.stopRoute();
      expect(d.garage.focused, isFalse);
      d.dispose();
    },
  );

  testWidgets(
    'native deltas keep AA and pin previews outside a manual phone orbit',
    (t) async {
      await start(t);
      final scene = RoadScene();
      await fix(t, 0);
      d.garage.select(Vehicle.lc70);
      d.garage.show();
      final phone = scene.frame(
        d,
        null,
        phone: true,
        focusTop: 80,
        focusBottom: 14,
      )!;
      expect(phone['avatar'], 'lc70');
      expect(phone['focus'], true);
      expect(phone['focusTop'], 80);
      expect(phone['focusBottom'], 14);
      expect((phone['pins'] as List).single[3], 'car');
      expect(
        scene.frame(d, null, phone: true, focusTop: 80, focusBottom: 14),
        isNull,
      );
      expect(scene.frame(d, null, phone: true), {
        'focusTop': 0,
        'focusBottom': 0,
      });
      final host = RoadScene().frame(d, null)!;
      expect(host['avatar'], 'lc70');
      expect(host['focus'], false);
      expect(scene.frame(d, _goal, phone: true)!['focus'], false);
      scene.frame(d, null, phone: true);
      d.garage.select(Vehicle.arrow);
      final off = scene.frame(d, null, phone: true)!;
      expect(off['avatar'], 'arrow');
      expect(off['focus'], false);
      expect((off['pins'] as List).single[3], 'dot');
      d.dispose();
    },
  );

  testWidgets(
    'wheel speed is real m/s and stops on suspension, stale or uncertain readings',
    (t) async {
      await start(t);
      final scene = RoadScene();
      d.garage.select(Vehicle.g63);
      await fix(t, 0, speed: 5);
      expect(scene.frame(d, null, phone: true)!['speedMps'], closeTo(5, .001));
      expect(scene.frame(d, null, phone: true), isNull);
      await fix(t, 1, speed: 5);
      expect(scene.frame(d, null, phone: true)!['speedMps'], closeTo(5, .001));
      expect(scene.frame(d, null, phone: true), isNull);
      expect(scene.suspend()!['speedMps'], 0.0);
      expect(scene.suspend(), isNull);
      expect(scene.frame(d, null, phone: true)!['speedMps'], closeTo(5, .001));
      d.now = _at(4);
      expect(scene.frame(d, null, phone: true)!['speedMps'], 0.0);
      await fix(t, 4, speed: 15, known: false);
      expect(d.garage.speedMps, 0.0);
      await fix(t, 5, speed: 15, accuracy: 18);
      expect(d.garage.speedMps, 0.0);
      await fix(t, 6, speed: 15);
      expect(d.garage.speedMps, closeTo(15, .001));
      d.garage.select(Vehicle.arrow);
      expect(d.garage.speedMps, 0.0);
      d.dispose();
    },
  );

  testWidgets(
    'braking near a route end enables anticipation only, acceleration immediately clears it',
    (t) async {
      await start(t);
      d.garage.select(Vehicle.gt3rs);
      await fix(t, 0, speed: 5);
      expect(await d.navigate(_goal), isNull);
      await fix(t, 1, speed: 2, lat: 53.5016);
      expect(d.garage.approachingStop, isFalse);
      await fix(t, 2, speed: 2, lat: 53.50191);
      expect(d.garage.approachingStop, isFalse);
      final scene = RoadScene();
      scene.frame(d, null, phone: true);
      await fix(t, 3, speed: 1.4, lat: 53.501927);
      final entering = scene.frame(d, null, phone: true)!;
      expect(entering['approachingStop'], isTrue);
      expect(entering['speedMps'], closeTo(1.4, .001));
      expect(d.garage.focused, isFalse);
      expect(
        RoadScene().frame(d, _goal, phone: true)!['approachingStop'],
        isFalse,
      );
      await fix(t, 4, speed: 1, lat: 53.50194);
      expect(d.garage.approachingStop, isTrue);
      await fix(t, 5, speed: 1.8, lat: 53.501955);
      expect(scene.frame(d, null, phone: true)!['approachingStop'], isFalse);
      await fix(t, 6, speed: .85, lat: 53.501965);
      expect(d.garage.approachingStop, isTrue);
      d.now = _at(9);
      expect(d.garage.approachingStop, isFalse);
      d.dispose();
    },
  );

  // Exercise the real stop detector. Repainting one stationary sample must
  // never stand in for two seconds of distinct, fresh fixes on the same lane.
  void signal(
    int sec, {
    double meters = 18,
    int? checked,
    Phase phase = Phase.red,
  }) {
    d.now = _at(sec);
    d.approach = Approach(_lane, meters);
    d.history = History([
      SignalEvent(_at(-1), Phase.red),
      if (phase != Phase.red) SignalEvent(_at(sec), phase),
    ], _at(checked ?? sec));
    d.motion.update(
      approach: d.approach,
      fix: d.now,
      now: d.now,
      kmh: d.kmh,
      accuracy: 4,
      hasSpeed: true,
      speedAccuracy: .2,
      history: d.current,
    );
    d.setCap(d.cap);
  }

  testWidgets(
    'AA independently receives stationary red, speed and expiry with the phone backgrounded',
    (t) async {
      final frames = <Map>[];
      messenger.setMockMethodCallHandler(projection, (call) async {
        if (call.method == 'ready') return true;
        if (call.method == 'frame') frames.add(call.arguments as Map);
        return null;
      });
      await start(t);
      expect(d.projecting, isTrue);
      d.garage.select(Vehicle.lc70);
      await fix(t, 0);
      d.garage.show();
      expect(RoadScene().frame(d, null)!['focus'], false);
      d.active(false);
      expect(d.stoppedForComparison, isFalse);
      await fix(t, 1, speed: 3);
      await fix(t, 2, speed: 1.75);
      signal(2, meters: 9);
      expect(d.garage.approachingStop, true);
      expect(d.garage.projectedFocus, false);
      d.garage.setOnRed(false);
      expect(d.garage.approachingStop, false);
      d.garage.setOnRed(true);
      await fix(t, 5);
      d.approach = Approach(_lane, 7);
      for (final second in [3, 4]) {
        d.motion.update(
          approach: d.approach,
          fix: _at(second),
          now: _at(second),
          kmh: 0,
          accuracy: 4,
          hasSpeed: true,
          speedAccuracy: .2,
          history: null,
        );
      }
      signal(5, meters: 7);
      expect(d.garage.focused, isFalse);
      expect(d.garage.projectedFocus, isTrue);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['focus'], true);
      expect(frames.last['canFocus'], true);
      await fix(t, 6, speed: 4);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['canFocus'], false);
      expect(frames.last['road']['focus'], false);
      expect(frames.last['road']['speedMps'], closeTo(4, .001));
      d.now = _at(9);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['speedMps'], 0.0);
      expect(frames.last['road']['approachingStop'], false);
      expect(frames.last['canFocus'], false);
      d.dispose();
    },
  );

  testWidgets(
    'red requires sustained standstill and fresh, close signal, then holds through green',
    (t) async {
      d.dispose();
      d = _SignalDrive()..here = hamburg;
      d.garage.select(Vehicle.spider);
      for (final second in [0, 1]) {
        signal(second);
        expect(d.garage.focused, isFalse);
      }
      for (var i = 2; i < 15; i++) {
        signal(i, phase: i < 14 ? Phase.red : Phase.green);
        expect(d.garage.focused, isTrue, reason: 'second $i');
      }
      d.kmh = 4;
      signal(15);
      expect(d.garage.focused, isFalse);
      d.dispose();
    },
  );

  for (final mode in [
    'dismiss',
    'old',
    'far',
    'disabled',
    'timed',
    'unknown',
  ]) {
    testWidgets(
      'red shot respects $mode and does not restart at the same stop',
      (t) async {
        d.dispose();
        d = _SignalDrive()..here = hamburg;
        d.garage.select(Vehicle.g63);
        if (mode == 'disabled') d.garage.setOnRed(false);
        if (mode == 'timed') d.garage.setHold(false);
        for (var i = 0; i <= 15; i++) {
          signal(
            i,
            meters: mode == 'far' ? 70 : 18,
            checked: mode == 'old' && i == 9 ? 3 : i,
            phase: mode == 'unknown' && i == 9 ? Phase.unknown : Phase.red,
          );
          if (mode == 'dismiss' && i == 9) d.garage.dismiss();
          if (i == 3) {
            expect(d.garage.focused, mode != 'disabled' && mode != 'far');
          }
        }
        expect(d.garage.focused, isFalse);
        d.dispose();
      },
    );
  }
  for (final (width, scale, brightness) in const [
    (380.0, 1.0, Brightness.light),
    (320.0, 1.8, Brightness.dark),
  ]) {
    testWidgets(
      'vehicle selector and close-up settings fit ${width}dp at ${scale}x',
      (t) async {
        t.view.physicalSize = Size(width, 630);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          MaterialApp(theme: driveTheme(brightness), home: SettingsPage(d)),
        );
        Future<void> tap(String text) async {
          final finder = find.text(text);
          await Scrollable.ensureVisible(t.element(finder), alignment: .5);
          await t.pumpAndSettle();
          await t.tap(finder);
          await t.pumpAndSettle();
        }

        await tap('Fahrzeug');
        expect(find.byType(SwitchListTile), findsNothing);
        for (final vehicle in Vehicle.values) {
          expect(find.text(vehicle.label), findsOneWidget);
        }
        await tap('Porsche 911 GT3 RS');
        expect(d.garage.vehicle, Vehicle.gt3rs);
        await tap('3D-Ansicht im Stand');
        expect(find.byType(SwitchListTile), findsNWidgets(2));
        expect(d.garage.hold && d.garage.onRed, isTrue);
        await tap('Bis zum Anfahren zeigen');
        await tap('Bei Rot einblenden');
        expect(d.garage.hold || d.garage.onRed, isFalse);
        await tap('Audi RS 7');
        expect(d.garage.vehicle, Vehicle.rs7);
        await tap('Navigationspfeil');
        expect(d.garage.car, isFalse);
        expect(find.byType(SwitchListTile), findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        d.dispose();
      },
    );
  }

  testWidgets(
    'demo orbit exits on tap and timer and can be reopened on a short map',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 120));
      addTearDown(() => t.binding.setSurfaceSize(null));
      late MethodChannel road;
      final frames = <Map>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method != 'create') return null;
        road = MethodChannel("priocar/road/${call.arguments['id']}");
        messenger.setMockMethodCallHandler(road, (call) async {
          if (call.method == 'render') frames.add(call.arguments as Map);
          return null;
        });
        return 1;
      });
      d.garage.select(Vehicle.s63);
      d.example();
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: d,
              builder: (_, _) => RoadMap(d, (_) {}),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(frames.first['focus'], true);
      Future<void> send(String event) async {
        await messenger.handlePlatformMessage(
          road.name,
          road.codec.encodeMethodCall(MethodCall(event)),
          (_) {},
        );
        await t.pump();
      }

      await send('loaded');
      await send('gesture');
      expect(frames.last['focus'], false);
      await t.tap(find.byTooltip('Fahrzeug ansehen'));
      await t.pump();
      expect(frames.last['focus'], true);
      await t.tap(find.byTooltip('Zurück zur Karte'));
      await t.pump();
      expect(frames.last['focus'], false);
      await t.tap(find.byTooltip('Fahrzeug ansehen'));
      await t.pump(const Duration(seconds: 11));
      expect(frames.last['focus'], false);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
      messenger.setMockMethodCallHandler(road, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    },
  );
}
