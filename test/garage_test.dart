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
  _Routes({this.withTunnel = false});
  final bool withTunnel;
  @override
  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async => DriveRoute.fromOsrm({
    'code': 'Ok',
    'routes': [
      {
        'geometry': {
          'coordinates': [
            [10, 53.50],
            [10, 53.502],
          ],
        },
        if (withTunnel)
          'legs': [
            {
              'steps': [
                {
                  'maneuver': {
                    'type': 'depart',
                    'location': [10, 53.50],
                  },
                  'geometry': {
                    'coordinates': [
                      [10, 53.50],
                      [10, 53.502],
                    ],
                  },
                  'intersections': [
                    {
                      'location': [10, 53.50],
                      'classes': ['tunnel'],
                    },
                  ],
                },
              ],
            },
          ],
      },
    ],
  });
}

class _Drive extends Drive {
  _Drive({bool tunnel = false})
    : super(
        services: _Routes(withTunnel: tunnel),
        places: PlaceLibrary.memory(),
      );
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

  Future<void> vehicle(Object? value, {String name = 'vehicleSpeed'}) async {
    await messenger.handlePlatformMessage(
      device.name,
      device.codec.encodeMethodCall(MethodCall(name, value)),
      (data) => device.codec.decodeEnvelope(data!),
    );
  }

  Future<void> fix(
    WidgetTester t,
    int sec, {
    double speed = 0,
    bool heading = false,
    bool known = true,
    double speedAccuracy = .2,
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
        speedAccuracy: speedAccuracy,
        hasSpeed: known,
        hasHeading: heading,
      ),
    );
    await t.pump();
  }

  testWidgets('changing camera settings requires a real stop after moving', (
    t,
  ) async {
    await start(t);
    expect(d.canConfigureCameras, isTrue);
    await fix(t, 0, speed: 10);
    expect(d.canConfigureCameras, isFalse);
    await fix(t, 1, accuracy: 80);
    expect(d.located, isFalse);
    expect(d.canConfigureCameras, isFalse);
    await fix(t, 2, known: false);
    expect(d.canConfigureCameras, isFalse);
    await fix(t, 3);
    expect(d.canConfigureCameras, isTrue);
    await fix(t, 4, speed: 8);
    d.now = _at(12);
    await t.pump(const Duration(seconds: 8));
    expect(d.located, isFalse);
    expect(d.canConfigureCameras, isFalse);
    await fix(t, 13);
    expect(d.canConfigureCameras, isTrue);
    await vehicle(true, name: 'vehicleReverse');
    await fix(t, 14, accuracy: 60);
    await vehicle(false, name: 'vehicleReverse');
    expect(d.canConfigureCameras, isFalse);
    await fix(t, 15);
    expect(d.canConfigureCameras, isTrue);
    d.dispose();
  });

  testWidgets('a vehicle speed without GPS also gates camera setup', (t) async {
    await start(t);
    await vehicle(5);
    expect(d.canConfigureCameras, isFalse);
    await vehicle(null);
    expect(d.canConfigureCameras, isFalse);
    await vehicle(0);
    expect(d.canConfigureCameras, isTrue);
    d.dispose();
  });

  testWidgets(
    'measured lights distinguish switch off, no data, and stale signals',
    (t) async {
      await start(t);
      await fix(t, 0);
      await vehicle(0, name: 'vehicleLampState');
      expect(d.vehicleLights, 16);
      await vehicle(9, name: 'vehicleLampState');
      expect(d.vehicleLights, 25);
      await vehicle(null, name: 'vehicleLampState');
      expect(d.vehicleLights, 0);
      await vehicle(8, name: 'vehicleLampState');
      await t.pump(const Duration(milliseconds: 2201));
      expect(d.vehicleLights, 0);
      d.dispose();
    },
  );

  testWidgets('only mounted doors animate and stale readings close the car', (
    t,
  ) async {
    await start(t);
    await fix(t, 0);
    d.garage.select(Vehicle.golf6r);
    final scene = RoadScene();
    await vehicle(12, name: 'vehicleDoors');
    expect(d.openDoors, 0);
    expect(scene.frame(d, null, phone: true)!['vehicleDoors'], 0);
    await vehicle(31, name: 'vehicleDoors');
    expect(scene.frame(d, null, phone: true)!['vehicleDoors'], 19);
    d.garage.select(Vehicle.rs7);
    expect(scene.frame(d, null, phone: true)!['vehicleDoors'], 31);
    await t.pump(const Duration(milliseconds: 601));
    expect(scene.frame(d, null, phone: true)!['vehicleDoors'], 0);
    d.dispose();
  });

  testWidgets(
    'door info requires verified standstill and expires after signal loss',
    (t) async {
      await start(t);
      await vehicle(5, name: 'vehicleDoors');
      expect(d.openDoors, 0);
      await fix(t, 0);
      expect(d.openDoors, 5);
      await vehicle(true, name: 'vehicleReverse');
      expect(d.openDoors, 0);
      await vehicle(false, name: 'vehicleReverse');
      expect(d.openDoors, 5);
      await t.pump(const Duration(milliseconds: 601));
      expect(d.openDoors, 0);
      await fix(t, 1, speed: 5);
      await vehicle(4, name: 'vehicleDoors');
      expect(d.openDoors, 0);
      d.dispose();
    },
  );

  testWidgets(
    'a real disconnect after a measured stop saves only one local parking point',
    (t) async {
      d.dispose();
      d = _Drive();
      await start(t);
      await vehicle(true, name: 'vehicleLinked');
      await fix(t, 0, speed: 5);
      await vehicle(false, name: 'vehicleLinked');
      await t.pump();
      expect(d.places.lastParking, isNull);
      await vehicle(true, name: 'vehicleLinked');
      await fix(t, 1, speed: 5);
      for (var i = 2; i <= 5; i++) {
        await fix(t, i);
      }
      await vehicle(null, name: 'vehicleLinked');
      await t.pump();
      expect(d.places.lastParking, isNull);
      await vehicle(true, name: 'vehicleLinked');
      await fix(t, 6, speed: 5);
      for (var i = 7; i <= 10; i++) {
        await fix(t, i);
      }
      await vehicle(false, name: 'vehicleLinked');
      await t.pump();
      expect(d.places.lastParking?.point, const LatLng(53.5, 10));
      await vehicle(true, name: 'vehicleLinked');
      await fix(t, 11, speed: 7);
      await t.pump();
      expect(d.places.lastParking, isNull);
      d.dispose();
    },
  );
  testWidgets(
    'route memory clears at an explicit end and on arrival, never on a failed replacement',
    (t) async {
      d.dispose();
      d = _Drive();
      await start(t);
      await fix(t, 0);
      expect(await d.navigate(_goal), isNull);
      await t.pump();
      expect(d.places.unfinishedDestination?.point, _goal.point);
      expect(d.resumeGoal, isNull);
      expect(d.maneuverToRepeat, contains('Ziel'));
      await vehicle(true, name: 'vehicleReverse');
      expect(d.maneuverToRepeat, isNull);
      expect(d.panel, isEmpty);
      expect(await d.navigate(_goal), isNotNull);
      expect(d.places.unfinishedDestination?.point, _goal.point);
      await vehicle(false, name: 'vehicleReverse');
      expect(d.destination, _goal);
      d.stopRoute();
      await t.pump();
      expect(d.places.unfinishedDestination, isNull);
      await d.navigate(_goal);
      await fix(t, 1, lat: 53.502);
      expect(d.places.unfinishedDestination, isNull);
      d.dispose();
    },
  );
  testWidgets(
    'a tunnel return cannot teleport the route cursor on the first GPS sample',
    (t) async {
      d.dispose();
      d = _Drive(tunnel: true);
      await start(t);
      await fix(t, 0, speed: 10);
      await d.navigate(_goal);
      await fix(t, 1, speed: 10, heading: true);
      final original = d.here, progress = d.progress;
      await fix(t, 5, lat: 53.502, speed: 10, heading: true);
      expect(d.here, same(original));
      expect(d.progress, same(progress));
      expect(d.estimateStatus, contains('Ausgang'));
      await fix(t, 6, lat: 53.50043, speed: 10, heading: true);
      expect(d.here, same(original));
      await fix(t, 7, lat: 53.50052, speed: 10, heading: true);
      expect(d.here!.latitude, 53.50052);
      expect(d.estimateStatus, isNull);
      expect(d.destination, isNotNull);
      d.dispose();
    },
  );

  testWidgets(
    'a road veto never changes the GPS fix, instructions or routing cursor',
    (t) async {
      const channel = MethodChannel('priocar/street_evidence');
      bool? verdict;
      messenger.setMockMethodCallHandler(channel, (call) async => verdict);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await start(t);
      await fix(t, 0, speed: 10, heading: true);
      await d.navigate(_goal);
      final original = d.route;
      final revision = original!.laneRevision;
      final cue = d.progress!.instruction;
      verdict = false;
      await fix(t, 1, lat: 53.50009, speed: 10, heading: true);
      await t.pump();
      expect(d.streetUncertain, isTrue);
      expect(d.route, same(original));
      expect(d.here!.latitude, 53.50009);
      expect(d.progress!.instruction, cue);
      expect(original.laneRevision, greaterThan(revision));
      final left = d.progress!.meters;
      verdict = null;
      await fix(t, 2, lat: 53.50018, speed: 10, heading: true);
      expect(d.streetUncertain, isTrue);
      await fix(t, 3, lat: 53.50027, speed: 10, heading: true);
      await t.pump();
      expect(d.streetUncertain, isFalse);
      expect(d.progress!.meters, lessThan(left));
      d.dispose();
    },
  );

  testWidgets(
    'dead reckoning changes only the rendered map, never GPS or live traffic',
    (t) async {
      await start(t);
      await fix(t, 0, speed: 10);
      await d.navigate(_goal);
      d.now = _at(1);
      await vehicle(10);
      await vehicle(0, name: 'vehicleYaw');
      await fix(t, 1, speed: 10, heading: true);
      final actual = d.here;
      final path = d.progress;
      for (int i = 1; i <= 15; i++) {
        d.now = _at(1).add(Duration(milliseconds: i * 200));
        await vehicle(10);
        await vehicle(0, name: 'vehicleYaw');
      }
      expect(
        d.estimatedPosition?.point.latitude,
        greaterThan(actual!.latitude),
      );
      expect(d.here, same(actual));
      expect(d.progress, same(path));
      expect(d.readyForRoute, isFalse);
      expect(d.panel, isEmpty);
      expect(d.maneuverToRepeat, isNull);
      expect(d.parked, isFalse);
      await vehicle(null, name: 'vehicleYaw');
      expect(d.estimatedPosition, isNull);
      await fix(t, 5, lat: 53.5004);
      expect(d.here!.latitude, 53.5004);
      expect(d.readyForRoute, isTrue);
      d.dispose();
    },
  );

  testWidgets(
    'fresh GPS leads vehicle speed on the phone, avatar, prediction and car',
    (t) async {
      var ready = 0;
      messenger.setMockMethodCallHandler(device, (call) async {
        if (call.method == 'vehicleReady') {
          ready++;
          await vehicle(5.0);
        }
        return null;
      });
      await start(t);
      expect(ready, 1);
      expect(d.located, isFalse);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.speedKnown, isFalse);
      expect(d.currentSpeedKmh, isNull);
      d.garage.select(Vehicle.gt3rs);
      await fix(t, 0, speed: 2);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.speedKnown, isTrue);
      expect(d.currentSpeedKmh, 7.2);
      expect(await d.navigate(_goal), isNull);
      final progress = d.progress;
      final approach = d.approach = Approach(_lane, 60);
      final history = d.history = History([
        SignalEvent(_at(-1), Phase.red),
      ], d.now);
      final scene = RoadScene();
      expect(scene.frame(d, null, phone: true)!['speedMps'], 2.0);
      await vehicle(7.5);
      expect(d.phoneEstimate.referenceKmh, 7);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.currentSpeedKmh, 7.2);
      expect(scene.frame(d, null, phone: true)?['speedMps'], isNull);
      expect(RoadScene().frame(d, null)!['speedMps'], 2.0);
      expect(d.progress, same(progress));
      expect(d.history, same(history));
      expect(d.approach, same(approach));
      expect(d.approachState.fix, isNull);
      for (final bad in [
        null,
        -1.0,
        double.nan,
        double.infinity,
        150.0,
        '10',
      ]) {
        await vehicle(7.5);
        await vehicle(bad);
        expect(d.usingVehicleSpeed, isFalse);
        expect(d.kmh, 7.2);
        expect(d.phoneEstimate.referenceKmh, 7);
        expect(d.garage.speedMps, 2.0);
      }
      d.dispose();
    },
  );

  testWidgets(
    'missing or inaccurate GPS falls back, then clears without faking a stop',
    (t) async {
      await start(t);
      d.garage.select(Vehicle.rs7);
      await vehicle(5);
      await fix(t, 0, speed: 9, speedAccuracy: 2.01);
      expect(d.usingVehicleSpeed, isTrue);
      expect(d.currentSpeedKmh, 18);
      expect(d.garage.speedMps, 5);
      await fix(t, 1, speed: 3, speedAccuracy: 2);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.currentSpeedKmh, closeTo(10.8, .001));
      await fix(t, 2, known: false);
      expect(d.usingVehicleSpeed, isTrue);
      expect(d.currentSpeedKmh, 18);
      d.approach = Approach(_lane, 60);
      d.history = History([SignalEvent(_at(1), Phase.red)], d.now);
      expect(d.phoneEstimate.referenceKmh, 18);
      await vehicle(7.5);
      expect(d.phoneEstimate.referenceKmh, 27);
      expect(d.garage.speedMps, 7.5);
      await vehicle(null);
      expect(d.currentSpeedKmh, isNull);
      expect(d.phoneEstimate.referenceKmh, isNull);
      expect(d.speed, isNull);
      expect(d.parked, isFalse);
      expect(d.garage.available, isFalse);
      // Timing remains useful with a valid position and no speed source.
      d.history = History([
        for (final offset in [-230, -170, -110, -50]) ...[
          SignalEvent(_at(offset), Phase.green),
          SignalEvent(_at(offset + 20), Phase.amber),
          SignalEvent(_at(offset + 23), Phase.red),
          if (offset != -50) SignalEvent(_at(offset + 58), Phase.prepare),
        ],
      ], d.now);
      expect(d.phoneEstimate.countdownSeconds, isPositive);
      expect(d.phoneEstimate.referenceKmh, isNull);
      expect(d.panel['seconds'], isPositive);
      expect(d.panel.containsKey('kmh'), isFalse);
      await vehicle(5);
      expect(d.panel['kmh'], isPositive);
      await vehicle(null);
      await fix(t, 3);
      expect(d.currentSpeedKmh, 0);
      expect(d.stoppedForComparison, isTrue);
      await vehicle(8);
      expect(d.currentSpeedKmh, 0);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.stoppedForComparison, isFalse);
      expect(d.garage.available, isFalse);
      expect(d.parked, isFalse);
      await vehicle(null);
      expect(d.stoppedForComparison, isTrue);
      d.dispose();
    },
  );

  testWidgets(
    'identical readings renew speed, independent timeouts require fresh GPS and vehicle data',
    (t) async {
      await start(t);
      d.garage.select(Vehicle.rs7);
      await fix(t, 0, speed: 2);
      await vehicle(7.5);
      d.now = _at(1);
      await t.pump(const Duration(seconds: 1));
      await vehicle(7.5);
      await fix(t, 2, speed: 3, known: false);
      d.now = _epoch.add(const Duration(milliseconds: 3199));
      await t.pump(const Duration(milliseconds: 2199));
      expect(d.kmh, 27);
      d.now = _epoch.add(const Duration(milliseconds: 3200));
      await t.pump(const Duration(milliseconds: 1));
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.speedKnown, isFalse);
      expect(d.currentSpeedKmh, isNull);
      d.now = _at(5);
      await vehicle(8.0);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.speedKnown, isFalse);
      expect(d.garage.speedMps, 0);
      await fix(t, 6, known: false);
      expect(d.speedKnown, isTrue);
      expect(d.garage.speedMps, 8.0);
      d.example();
      await vehicle(0.0);
      await vehicle(true, name: 'vehicleReverse');
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.speedKnown, isFalse);
      expect(d.kmh, 30);
      expect(d.garage.available, isTrue);
      expect(d.garage.speedMps, 0);
      d.dispose();
    },
  );

  testWidgets(
    'vehicle standstill requires a position, no reverse and no contrary GPS movement on either screen',
    (t) async {
      final frames = <Map>[];
      messenger.setMockMethodCallHandler(projection, (call) async {
        if (call.method == 'ready') return true;
        if (call.method == 'frame') frames.add(call.arguments as Map);
        return null;
      });
      await start(t);
      d.garage.select(Vehicle.lc70);
      await vehicle(0.0);
      expect(d.garage.available, isFalse);
      await fix(t, 0, speed: 3);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.currentSpeedKmh, closeTo(10.8, .001));
      expect(d.parked, isFalse);
      expect(d.garage.available, isFalse);
      expect(d.garage.projectedAvailable, isFalse);
      expect(d.garage.canProjectPreview, isTrue);
      await fix(t, 1, known: false);
      d.garage.show();
      expect(d.garage.focused, isTrue);
      expect(d.garage.projectedAvailable, isTrue);
      await vehicle(true, name: 'vehicleReverse');
      expect(d.garage.focused, isFalse);
      expect(d.garage.projectedAvailable, isFalse);
      expect(d.garage.canProjectPreview, isFalse);
      await vehicle(false, name: 'vehicleReverse');
      expect(d.garage.available, isTrue);
      expect(d.garage.focused, isFalse);
      d.active(false);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['canFocus'], true);
      await vehicle(6.0);
      await t.pump(const Duration(milliseconds: 500));
      expect(d.garage.projectedAvailable, isFalse);
      expect(d.garage.canProjectPreview, isTrue);
      expect(frames.last['canFocus'], true);
      expect(frames.last['road']['speedMps'], 6.0);
      await vehicle(null);
      expect(d.speedKnown, isFalse);
      expect(d.garage.projectedAvailable, isFalse);
      expect(d.garage.canProjectPreview, isFalse);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['canFocus'], false);
      d.dispose();
    },
  );

  testWidgets(
    'lamp bits stay visual, expire and clear from phone and projection',
    (t) async {
      final frames = <Map>[];
      messenger.setMockMethodCallHandler(projection, (call) async {
        if (call.method == 'ready') return true;
        if (call.method == 'frame') frames.add(call.arguments as Map);
        return null;
      });
      await start(t);
      final scene = RoadScene();
      int? lights([Place? preview]) =>
          scene.frame(d, preview, phone: true)?['vehicleLights'] as int?;
      Future<void> lamp(Object? bits) => vehicle(bits, name: 'vehicleLights');
      await lamp(12);
      expect(d.vehicleLights, 0);
      await fix(t, 0);
      expect(lights(), 0);
      d.garage.select(Vehicle.rs3);
      expect(lights(), 12);
      expect(lights(_goal), 0);
      expect(lights(), 12);
      expect(scene.suspend()!['vehicleLights'], 0);
      expect(lights(), 12);
      final approach = d.approach = Approach(_lane, 20);
      for (final bits in [1, 2, 4, 8, 15]) {
        await lamp(bits);
        expect(lights(), bits);
        expect(d.approach, same(approach));
        expect(d.approachState.fix, isNull);
      }
      for (final bad in [0, -1, 16, 1.0, null]) {
        await lamp(15);
        expect(lights(), isNot(0));
        await lamp(bad);
        expect(lights(), 0);
      }
      await lamp(3);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['vehicleLights'], 3);
      await fix(t, 1);
      await lamp(3);
      await fix(t, 2);
      d.now = _at(3);
      await t.pump(const Duration(seconds: 2));
      expect(d.vehicleLights, 3);
      d.now = _at(3).add(const Duration(milliseconds: 500));
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['vehicleLights'], 0);
      expect(d.vehicleLights, 0);
      await lamp(8);
      expect(lights(), 8);
      d.now = _at(5);
      expect(lights(), 0);
      await fix(t, 5);
      expect(lights(), 8);
      d.example();
      await lamp(4);
      expect(lights(), 0);
      await t.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['vehicleLights'], 0);
      d.dispose();
    },
  );

  group('deceleration brake lights', () {
    Future<void> advance(WidgetTester t, int millis) async {
      final elapsed = Duration(milliseconds: millis);
      d.now = d.now.add(elapsed);
      await t.pump(elapsed);
    }

    testWidgets('GPS lights both screens and a timer clears the last frame', (
      t,
    ) async {
      final projected = <int>[];
      messenger.setMockMethodCallHandler(projection, (call) async {
        if (call.method == 'ready') return true;
        if (call.method == 'frame') {
          final road = (call.arguments as Map)['road'] as Map?;
          if (road?['vehicleLights'] case final int bits) projected.add(bits);
        }
        return null;
      });
      await start(t);
      d.garage.select(Vehicle.rs6);
      final phone = RoadScene();
      int? lights([Place? preview]) =>
          phone.frame(d, preview, phone: true)?['vehicleLights'] as int?;
      await fix(t, 0, speed: 12);
      expect(lights(), 0);
      await advance(t, 1000);
      await fix(t, 1, speed: 10);
      expect(lights(), 4);
      expect(lights(_goal), 0);
      expect(lights(), 4);
      await advance(t, 500);
      expect(projected.last, 4);
      await advance(t, 899);
      expect(d.vehicleLights, 4);
      // Repainting and projection polls must not renew this visual cue.
      final changes = <int>[];
      d.addListener(() => changes.add(d.vehicleLights));
      await advance(t, 1);
      expect(changes, contains(0));
      expect(lights(), 0);
      expect(d.speedKnown, isTrue);
      await advance(t, 100);
      expect(projected.last, 0);
      d.dispose();
    });

    testWidgets(
      'legacy bits combine, measured brake off and on take priority',
      (t) async {
        await start(t);
        d.garage.select(Vehicle.golf6r);
        await fix(t, 0, speed: 12);
        await fix(t, 1, speed: 10);
        expect(d.vehicleLights, 4);
        await vehicle(9, name: 'vehicleLights');
        expect(d.vehicleLights, 13);
        await vehicle(0, name: 'vehicleLampState');
        expect(d.vehicleLights, 16);
        await fix(t, 2, speed: 8);
        expect(d.vehicleLights, 16);
        await vehicle(6, name: 'vehicleLampState');
        await fix(t, 3, speed: 11);
        expect(d.vehicleLights, 22);
        await vehicle(null, name: 'vehicleLampState');
        expect(d.vehicleLights, 0);
        d.dispose();
      },
    );

    testWidgets('jitter, duplicate timestamps, data gaps and missing speed', (
      t,
    ) async {
      await start(t);
      d.garage.select(Vehicle.gt3rs);
      await fix(t, 0, speed: 12);
      await fix(t, 1, speed: 11.95);
      expect(d.vehicleLights, 0);
      await fix(t, 1, speed: 8);
      expect(d.vehicleLights, 0);
      await fix(t, 5, speed: 5);
      expect(d.vehicleLights, 0);
      await fix(t, 6, speed: 12);
      await fix(t, 7, speed: 10);
      expect(d.vehicleLights, 4);
      await fix(t, 8, known: false);
      expect(d.vehicleLights, 0);
      await fix(t, 9, speed: 6);
      expect(d.vehicleLights, 0);
      await fix(t, 10, speed: 4);
      expect(d.vehicleLights, 4);
      await fix(t, 11, speed: 7);
      expect(d.vehicleLights, 0);
      await fix(t, 12, speed: 5);
      expect(d.vehicleLights, 4);
      await vehicle(true, name: 'vehicleReverse');
      expect(d.vehicleLights, 0);
      await vehicle(false, name: 'vehicleReverse');
      expect(d.vehicleLights, 0);
      d.dispose();
    });

    testWidgets('each car starts with fresh samples and steady speed expires', (
      t,
    ) async {
      await start(t);
      await fix(t, 0, speed: 14);
      await fix(t, 1, speed: 12);
      expect(d.vehicleLights, 0);
      d.garage.select(Vehicle.rs3);
      await fix(t, 2, speed: 10);
      expect(d.vehicleLights, 0);
      await fix(t, 3, speed: 8);
      expect(d.vehicleLights, 4);
      d.garage.select(Vehicle.rs6);
      expect(d.vehicleLights, 0);
      await fix(t, 4, known: false);
      await vehicle(12.0);
      await advance(t, 500);
      await vehicle(10.0);
      expect(d.vehicleLights, 4);
      for (var i = 0; i < 15; i++) {
        await advance(t, 100);
        await vehicle(10.0);
      }
      expect(d.usingVehicleSpeed, isTrue);
      expect(d.vehicleLights, 0);
      d.dispose();
    });

    testWidgets('switching from host to CAN speed never simulates braking', (
      t,
    ) async {
      await start(t);
      d.garage.select(Vehicle.rs6);
      await fix(t, 0, known: false);
      await vehicle(13.0);
      await advance(t, 500);
      await vehicle(10.0, name: 'vehicleSpeedHandoff');
      expect(d.vehicleLights, 0);
      expect(d.kmh, closeTo(36, .01));
      await advance(t, 500);
      await vehicle(9.0);
      expect(d.vehicleLights, 4);
      for (var i = 1; i <= 3; i++) {
        await advance(t, 100);
        await vehicle(9 + i * .06);
      }
      expect(d.vehicleLights, 0);
      d.dispose();
    });

    testWidgets('GPS and vehicle readings never form a mixed speed pair', (
      t,
    ) async {
      await start(t);
      d.garage.select(Vehicle.rs7);
      await fix(t, 0, speed: 18);
      await advance(t, 1000);
      await vehicle(12.0);
      expect(d.vehicleLights, 0);
      await fix(t, 1, known: false);
      expect(d.vehicleLights, 0);
      await advance(t, 1000);
      await vehicle(10.0);
      expect(d.vehicleLights, 4);
      await vehicle(null);
      expect(d.usingVehicleSpeed, isFalse);
      expect(d.vehicleLights, 0);
      await fix(t, 3, speed: 3);
      expect(d.vehicleLights, 0);
      d.dispose();
    });

    testWidgets(
      'fast CAN samples accumulate and stale position clears lights',
      (t) async {
        await start(t);
        d.garage.select(Vehicle.spider);
        await fix(t, 0, known: false);
        await vehicle(12.0);
        for (var i = 1; i <= 10; i++) {
          await advance(t, 100);
          await vehicle(12 - i * .2);
        }
        expect(d.vehicleLights, 4);
        await advance(t, 300);
        await vehicle(12.0);
        expect(d.vehicleLights, 0);
        await advance(t, 700);
        await vehicle(10.0);
        expect(d.vehicleLights, 4);
        await advance(t, 250);
        expect(d.located, isTrue);
        expect(d.speedKnown, isFalse);
        expect(d.vehicleLights, 0);
        d.dispose();
      },
    );
  });

  testWidgets('night mode follows host changes and clears on disconnect', (
    t,
  ) async {
    await start(t);
    final events = <bool?>[];
    d.addListener(() => events.add(d.vehicleNight));
    for (final value in [true, true, false, 'bad', null, null]) {
      await vehicle(value, name: 'vehicleNight');
    }
    expect(events, [true, false, null]);
    d.dispose();
  });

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

  for (final trigger in [
    'manual without route',
    'trip start',
    'trip end',
    'route start',
    'route end',
  ]) {
    testWidgets('stationary $trigger keeps a slow phone orbit past 10s', (
      t,
    ) async {
      await start(t);
      await fix(t, 0);
      d.garage.select(Vehicle.rs6);
      if (trigger.startsWith('trip')) {
        expect(await d.startTrip(), isTrue);
        if (trigger == 'trip end') {
          d.garage.dismiss();
          d.stopTrip();
        }
      } else if (trigger.startsWith('route')) {
        expect(await d.navigate(_goal), isNull);
        if (trigger == 'route end') {
          d.garage.dismiss();
          d.stopRoute();
        }
      } else {
        expect(d.route, isNull);
        expect(d.tripActive, isFalse);
        d.garage.show();
      }

      final phone = RoadScene();
      final first = phone.frame(d, null, phone: true)!;
      expect(first['focus'], true);
      expect(first['slowOrbit'], true);
      for (var i = 1; i <= 12; i++) {
        await t.pump(const Duration(seconds: 1));
        await fix(t, i);
        expect(d.garage.focused, isTrue, reason: 'second $i');
        expect(d.garage.slowOrbit, isTrue, reason: 'second $i');
      }
      expect(d.projecting, isFalse);
      final host = RoadScene().frame(d, null)!;
      expect(host['focus'], false);
      expect(host['slowOrbit'], isNot(true));

      if (trigger == 'route start') {
        await fix(t, 13, speed: 4);
      } else {
        d.garage.dismiss();
      }
      expect(d.garage.slowOrbit, isFalse);
      final exit = phone.frame(d, null, phone: true)!;
      expect(exit['focus'], false);
      expect(exit['slowOrbit'], false);
      d.dispose();
    });
  }

  testWidgets(
    'explicit moving preview is local and never starts automatically',
    (t) async {
      await start(t);
      d.garage.select(Vehicle.rs7);
      await fix(t, 0, speed: 10);
      expect(d.garage.focused, isFalse);
      expect(d.garage.canPreview, isTrue);
      d.garage.show();
      expect(d.garage.focused, isTrue);
      expect(d.garage.slowOrbit, isFalse);
      expect(d.garage.projectedAvailable, isFalse);
      await fix(t, 1, speed: 9);
      expect(d.garage.focused, isTrue);
      expect(d.garage.projectedFocus, isFalse);
      await fix(t, 2, known: false);
      expect(d.garage.focused, isFalse);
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
      expect(d.garage.slowOrbit, isFalse);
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
      expect(d.garage.slowOrbit, isTrue);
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
        'focusLeft': 0,
        'focusRight': 0,
      });
      expect(
        scene.frame(d, null, phone: true, focusLeft: 48)!['focusLeft'],
        48,
      );
      expect(scene.frame(d, null, phone: true, focusRight: 48), {
        'focusTop': 0,
        'focusBottom': 0,
        'focusLeft': 0,
        'focusRight': 48,
      });
      final host = RoadScene().frame(d, null)!;
      expect(host.containsKey('focusRight'), isFalse);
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
      final entering = scene.frame(
        d,
        null,
        phone: true,
        focusRight: 48,
        focusTop: 86,
      )!;
      expect(entering['approachingStop'], isTrue);
      expect(entering['focusRight'], 48);
      expect(entering['focusTop'], 86);
      expect(scene.docked, isTrue);
      final flipped = scene.frame(
        d,
        null,
        phone: true,
        focusLeft: 48,
        focusTop: 86,
      )!;
      expect(flipped['focusRight'], 0);
      expect(flipped['focusLeft'], 48);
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

  for (final interruption in ['none', 'moving', 'reverse', 'lost']) {
    testWidgets(
      'a vehicle stop arms a single green reminder until $interruption',
      (t) async {
        var chimes = 0;
        messenger.setMockMethodCallHandler(device, (call) async {
          if (call.method == 'greenChime') chimes++;
          return null;
        });
        await start(t);
        d.garage.select(Vehicle.rs6);
        d.setGreenChime(true);
        await fix(t, 2, known: false);
        await vehicle(0.0);
        for (var i = 0; i <= 2; i++) {
          signal(i);
        }
        expect(d.garage.focused, isTrue);
        d.now = _at(2).add(const Duration(milliseconds: 300));
        switch (interruption) {
          case 'moving':
            await vehicle(2.0);
            await vehicle(0.0);
          case 'reverse':
            await vehicle(true, name: 'vehicleReverse');
            await vehicle(false, name: 'vehicleReverse');
          case 'lost':
            await vehicle(null);
            await vehicle(0.0);
        }
        expect(d.garage.focused, interruption == 'none');
        if (interruption != 'none') {
          expect(d.approachState.stoppedSince, isNull);
        }
        signal(3, phase: Phase.green);
        await t.pump();
        expect(chimes, interruption == 'none' ? 1 : 0);
        d.dispose();
      },
    );
  }

  for (final event in ['trip', 'route']) {
    testWidgets(
      'AA slow orbit at stationary $event boundaries with phone hidden',
      (t) async {
        final road = <Object?, Object?>{};
        bool? canFocus;
        messenger.setMockMethodCallHandler(projection, (call) async {
          if (call.method == 'ready') return true;
          if (call.method == 'frame') {
            canFocus = call.arguments['canFocus'] as bool;
            road.addAll(call.arguments['road'] as Map);
          }
          return null;
        });
        Future<void> request(String method, [Object? data]) async {
          await messenger.handlePlatformMessage(
            projection.name,
            projection.codec.encodeMethodCall(MethodCall(method, data)),
            (reply) => expect(projection.codec.decodeEnvelope(reply!), isNull),
          );
        }

        await start(t);
        expect(d.projecting, isTrue);
        d.garage.select(Vehicle.rs6);
        // The foreground trip request can complete before the first GPS fix.
        if (event == 'trip') expect(await d.startTrip(), isTrue);
        d.active(false);
        await fix(t, 0);
        if (event == 'route') {
          await request('route', {
            'name': _goal.name,
            'lat': 53.502,
            'lon': 10.0,
          });
          expect(d.route, isNotNull);
        }
        void expectSlow() {
          expect(d.garage.focused, isFalse);
          expect(d.garage.projectedFocus, isTrue);
          expect(canFocus, isTrue);
          expect(road['focus'], true);
          expect(road['slowOrbit'], true);
        }

        for (var i = 1; i <= 12; i++) {
          await t.pump(const Duration(seconds: 1));
          await fix(t, i);
          expectSlow();
        }
        await fix(t, 13, speed: 4);
        await t.pump(const Duration(milliseconds: 500));
        expect(d.garage.projectedFocus, isFalse);
        expect(canFocus, isTrue);
        expect(road['focus'], false);
        expect(road['slowOrbit'], false);

        await fix(t, 14);
        expect(d.garage.projectedFocus, isFalse);
        if (event == 'trip') {
          d.stopTrip();
        } else {
          await request('stop');
          expect(d.route, isNull);
        }
        await t.pump(const Duration(milliseconds: 500));
        expectSlow();
        d.now = _at(17);
        await t.pump(const Duration(milliseconds: 500));
        expect(d.garage.projectedFocus, isFalse);
        expect(canFocus, isFalse);
        expect(road['focus'], false);
        d.dispose();
      },
    );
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
      expect(d.garage.slowOrbit, isTrue);
      final projected = RoadScene().frame(d, null)!;
      expect(projected['focus'], false);
      expect(projected['slowOrbit'], isNot(true));
      d.active(false);
      expect(d.garage.slowOrbit, isFalse);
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
      expect(frames.last['road']['slowOrbit'], isNot(true));
      expect(frames.last['canFocus'], true);
      await fix(t, 6, speed: 4);
      await t.pump(const Duration(milliseconds: 500));
      expect(d.garage.projectedAvailable, isFalse);
      expect(d.garage.canProjectPreview, isTrue);
      expect(frames.last['canFocus'], true);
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
        expect(d.garage.slowOrbit, isFalse);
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
        await tap('Automatische 3D-Ansicht');
        expect(find.byType(SwitchListTile), findsNWidgets(2));
        expect(d.garage.hold && d.garage.onRed, isTrue);
        await tap('Bis zum Anfahren zeigen');
        await tap('Bei Rot einblenden');
        expect(d.garage.hold || d.garage.onRed, isFalse);
        await tap('Audi RS 7');
        expect(d.garage.vehicle, Vehicle.rs7);
        await tap('VW Golf 6 R');
        expect(find.text('Dreitürer'), findsOneWidget);
        expect(d.garage.vehicle, Vehicle.golf6r);
        expect(RoadScene().frame(d, null, phone: true)!['avatar'], 'golf6r');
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
    '3D restores tilt and keeps pinch zoom at a stop without a route or course',
    (t) async {
      await start(t);
      d.garage.select(Vehicle.golf6r);
      late MethodChannel road;
      final cameras = <List<Object?>>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method != 'create') return null;
        road = MethodChannel("priocar/road/${call.arguments['id']}");
        messenger.setMockMethodCallHandler(road, (call) async {
          if (call.method == 'render' && call.arguments['camera'] is List) {
            cameras.add(call.arguments['camera'] as List<Object?>);
          }
          return null;
        });
        return 1;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          SystemChannels.platform_views,
          null,
        ),
      );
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
      addTearDown(() => messenger.setMockMethodCallHandler(road, null));
      Future<void> send(String event, [double? delta]) async {
        await messenger.handlePlatformMessage(
          road.name,
          road.codec.encodeMethodCall(MethodCall(event, delta)),
          (_) {},
        );
        await t.pump();
      }

      await send('loaded');
      await fix(t, 0);
      expect(d.demo, isFalse);
      expect(d.route, isNull);
      expect(d.tripActive, isFalse);
      expect(d.heading, isNull);
      expect(cameras.last.take(2), [53.5, 10.0]);
      expect(cameras.last[4], 50.0);
      final zoom = (cameras.last[2] as double) + 1.25;
      await send('zoom', 1.25);
      expect(cameras.last[2], zoom);

      await t.tap(find.text('2D'));
      await t.pump();
      expect(cameras.last.take(5), [53.5, 10.0, zoom, 0.0, 0.0]);
      await t.tap(find.text('3D'));
      await t.pump();
      expect(cameras.last.take(5), [53.5, 10.0, zoom, 0.0, 50.0]);
      await fix(t, 1, lat: 53.50001);
      expect(cameras.last.take(5), [53.50001, 10.0, zoom, 0.0, 50.0]);
      expect(d.garage.focused, isFalse);
      expect(d.heading, isNull);
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );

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
      expect(d.garage.slowOrbit, isFalse);
      expect(frames.first['slowOrbit'], isNot(true));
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
