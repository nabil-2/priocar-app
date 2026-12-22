import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/road_scene.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Gps extends GeolocatorPlatform {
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
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    // Keep the fix valid until Drive cancels its subscription.
    final fixes = StreamController<Position>();
    fixes.add(
      Position(
        longitude: 10,
        latitude: 53.5,
        timestamp: DateTime.now().toUtc(),
        accuracy: 3,
        altitude: 0,
        altitudeAccuracy: 1,
        heading: 0,
        headingAccuracy: 1,
        speed: 0,
        speedAccuracy: .2,
      ),
    );
    return fixes.stream;
  }
}

Drive _drive() =>
    Drive(services: RouteService(), places: PlaceLibrary.memory());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const projection = MethodChannel('priocar/projection');
  late GeolocatorPlatform previous;

  setUp(() {
    previous = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _Gps();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
  });
  tearDown(() {
    GeolocatorPlatform.instance = previous;
    messenger.setMockMessageHandler('flutter/assets', null);
    messenger.setMockMethodCallHandler(projection, null);
  });

  testWidgets(
    'only valid colours for the selected car can be restored or set',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'vehiclePaint.arrow': 'red',
        'vehiclePaint.golf6r': 'sand',
        'vehiclePaint.lc70': 'retired',
        'vehiclePaint.spider': 12,
      });
      final d = _drive();
      await d.start();
      final g = d.garage;
      g.setPaint(VehiclePaint.red);
      expect(g.paint, VehiclePaint.black);
      final scene = RoadScene();
      for (final car in Vehicle.values.where((v) => v != Vehicle.arrow)) {
        expect(g.paintFor(car), car.paints.first);
        g.select(car);
        expect(g.paint, car.paints.first);
        expect(scene.frame(d, null)!['vehiclePaint'], 0);
        for (final paint in car.paints.skip(1)) {
          g.setPaint(paint);
          expect(g.paint, paint);
          expect(paint.rgb, inInclusiveRange(1, 0xffffff));
          expect(scene.frame(d, null)!['vehiclePaint'], paint.rgb);
        }
      }
      g.select(Vehicle.golf6r);
      g.setPaint(VehiclePaint.white);
      g.setPaint(VehiclePaint.sand);
      expect(g.paint, VehiclePaint.white);
      d.dispose();
    },
  );

  testWidgets('early selections win per car and survive a restart', (t) async {
    SharedPreferences.setMockInitialValues({
      'vehicle': 'lc70',
      'vehiclePaint.lc70': 'green',
      'vehiclePaint.spider': 'white',
      'vehiclePaint.golf6r': 'red',
    });
    final d = _drive();
    final loading = d.start();
    d.garage
      ..select(Vehicle.spider)
      ..setPaint(VehiclePaint.red) // Explicit stock before preferences arrive.
      ..select(Vehicle.golf6r)
      ..setPaint(VehiclePaint.silver);
    await loading;
    final g = d.garage;
    expect(g.vehicle, Vehicle.golf6r);
    expect(g.paint, VehiclePaint.silver);
    expect(g.paintFor(Vehicle.spider), VehiclePaint.red);
    expect(g.paintFor(Vehicle.lc70), VehiclePaint.green);
    g.select(Vehicle.lc70);
    g.setPaint(VehiclePaint.black);
    g.select(Vehicle.arrow);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('vehiclePaint.spider'), 'red');
    expect(prefs.getString('vehiclePaint.golf6r'), 'silver');
    expect(prefs.getString('vehiclePaint.lc70'), 'black');
    expect(prefs.containsKey('vehiclePaint.arrow'), isFalse);
    d.dispose();
    final restarted = _drive();
    await restarted.start();
    expect(restarted.garage.vehicle, Vehicle.arrow);
    restarted.garage.select(Vehicle.golf6r);
    expect(restarted.garage.paint, VehiclePaint.silver);
    restarted.garage.select(Vehicle.lc70);
    expect(restarted.garage.paint, VehiclePaint.black);
    restarted.garage.select(Vehicle.spider);
    expect(restarted.garage.paint, VehiclePaint.red);
    restarted.dispose();
  });

  testWidgets(
    'phone and projection send paint deltas and reset on model change',
    (t) async {
      final frames = <Map>[];
      messenger.setMockMethodCallHandler(projection, (call) async {
        if (call.method == 'ready') return true;
        if (call.method == 'frame') frames.add(call.arguments['road'] as Map);
        return null;
      });
      final d = _drive();
      final phone = RoadScene();
      await d.start();
      await t.pump();

      Future<void> check(int rgb, {String? avatar}) async {
        final local = phone.frame(d, null, phone: true);
        frames.clear();
        await t.pump(const Duration(milliseconds: 500));
        for (final row in [local!, frames.single]) {
          expect(row['avatar'], avatar);
          expect(row['vehiclePaint'], rgb);
          if (avatar == null) expect(row, {'vehiclePaint': rgb});
        }
        expect(phone.frame(d, null, phone: true), isNull);
      }

      await check(0, avatar: 'arrow');
      d.garage.select(Vehicle.golf6r);
      await check(0, avatar: 'golf6r');
      d.garage.setPaint(VehiclePaint.red);
      await check(VehiclePaint.red.rgb);
      // Same paint, but red is the Spider's original material.
      d.garage.select(Vehicle.spider);
      await check(0, avatar: 'spider');
      d.garage.select(Vehicle.golf6r);
      await check(VehiclePaint.red.rgb, avatar: 'golf6r');
      phone.reset();
      expect(
        phone.frame(d, null, phone: true)!['vehiclePaint'],
        VehiclePaint.red.rgb,
      );
      frames.clear();
      await messenger.handlePlatformMessage(
        projection.name,
        projection.codec.encodeMethodCall(const MethodCall('attach')),
        (data) => projection.codec.decodeEnvelope(data!),
      );
      await t.pump();
      expect(frames.single['avatar'], 'golf6r');
      expect(frames.single['vehiclePaint'], VehiclePaint.red.rgb);
      d.garage.setPaint(VehiclePaint.blue);
      await check(0);
      d.garage.select(Vehicle.arrow);
      await check(0, avatar: 'arrow');
      d.dispose();
    },
  );
}
