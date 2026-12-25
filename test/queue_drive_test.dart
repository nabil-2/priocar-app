import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/signals.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'report_learning_test.dart' show cycle;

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

class _Drive extends Drive {
  @override
  DateTime now = DateTime.utc(2026, 12, 21, 12);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const host = MethodChannel('priocar/projection');

  for (final guided in [false, true]) {
    test(
      'GPS remembers the first red stop with navigation = $guided',
      () async {
        final previous = GeolocatorPlatform.instance;
        final gps = _Gps();
        GeolocatorPlatform.instance = gps;
        SharedPreferences.setMockInitialValues({
          'warnings': false,
          'lights': true,
          'roadLimits.v1': false,
          'performanceMode': guided,
        });
        // A straightened Hamburg approach. Flutter blocks external traffic,
        // and the feed below uses independently known switch times.
        final catalog = utf8.encode(
          jsonEncode({
            'lanes': [
              [
                2421,
                '256',
                '5',
                '11',
                '6',
                'K2',
                10,
                53.51,
                10,
                53.509,
                10,
                53.5102,
                10,
                53.511,
              ],
            ],
          }),
        );
        messenger.setMockMessageHandler(
          'flutter/assets',
          (_) async => ByteData.sublistView(catalog),
        );
        messenger.setMockMethodCallHandler(
          host,
          (call) async => call.method == 'ready' ? false : null,
        );
        final drive = _Drive();
        addTearDown(() async {
          drive.dispose();
          await gps.fixes.close();
          GeolocatorPlatform.instance = previous;
          messenger.setMockMessageHandler('flutter/assets', null);
          messenger.setMockMethodCallHandler(host, null);
        });
        await drive.start();
        await drive.reports.ready;
        if (drive.catalog == null && !drive.catalogFailed) {
          final loaded = Completer<void>();
          void changed() {
            if (drive.catalog != null || drive.catalogFailed) {
              drive.removeListener(changed);
              loaded.complete();
            }
          }

          drive.addListener(changed);
          await loaded.future.timeout(const Duration(seconds: 10));
        }
        expect(drive.catalog, isNotNull);
        final start = drive.now;
        if (guided) {
          drive.route = DriveRoute.fromOsrm({
            'code': 'Ok',
            'routes': [
              {
                'geometry': {
                  'coordinates': [
                    [10, 53.509],
                    [10, 53.51],
                    [10, 53.511],
                  ],
                },
                'duration': 30,
              },
            ],
          });
          drive.reports.start(start, route: drive.route);
        }
        final green = start.add(const Duration(seconds: 9));
        final red = start.subtract(const Duration(seconds: 12));
        void fix(int second, double meters, double speed) {
          final time = start.add(Duration(seconds: second));
          drive.now = time;
          drive.history = History([
            SignalEvent(red, Phase.red),
            // Feed latency of 3 seconds. Two seconds after the switch the
            // driver is already moving, while the app still sees red.
            if (second >= 12) SignalEvent(green, Phase.green),
          ], time);
          gps.fixes.add(
            Position(
              latitude: 53.51 - meters / 111195,
              longitude: 10,
              timestamp: time,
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
          expect(
            drive.approach?.meters,
            closeTo(meters, .1),
            reason: 'tick $second',
          );
        }

        fix(0, 60, 9);
        fix(1, 51, 9);
        fix(2, 43, 7);
        fix(3, 37, 5);
        fix(4, 33, 3);
        for (int tick = 5; tick <= 10; tick++) {
          fix(tick, 31, 0);
          if (guided && tick <= 7) {
            final saved = drive.history;
            final raw = drive.progress!.remainingSeconds!;
            expect(drive.reports.learning.junctions, isEmpty);
            expect(drive.eta!.remaining, raw); // no credible red timing
            drive.history = cycle(drive.now); // credible 20 s remaining
            final estimate = drive.eta!;
            if (tick < 7) {
              expect(estimate.remaining, raw);
            } else {
              expect(estimate.remaining - raw, inInclusiveRange(18, 30));
              expect(estimate.low, isNull);
              expect(drive.eta!.remaining, estimate.remaining);
            }
            drive.history = saved;
          }
        }
        fix(11, 30, 2);
        fix(12, 27, 4);
        fix(13, 22, 6);
        fix(14, 15, 8);
        fix(15, 6, 10);
        await drive.reports.settled;
        expect(drive.reports.current!.free, !guided);
        final data = drive.reports.learning.junctions.single;
        expect(data.stopMeters, closeTo(31, .1));
        expect(data.distanceStops, 1);
        expect(data.stops, 1);
        expect(data.passed, 1);
        expect(data.restart, 2);
        if (guided) {
          const device = MethodChannel('priocar/device');
          messenger.setMockMethodCallHandler(
            device,
            (call) async => call.method != 'roadFlow'
                ? null
                : [
                    {
                      'level': 2,
                      'source': 'Hamburg',
                      'directed': false,
                      'noticedAt': drive.now.millisecondsSinceEpoch,
                      'expiresAt': drive.now.millisecondsSinceEpoch + 60000,
                      'points': Float64List.fromList([53.509, 10, 53.511, 10]),
                    },
                  ],
          );
          addTearDown(() => messenger.setMockMethodCallHandler(device, null));
          final route = drive.route!;
          await drive.routing.check(
            route.points.first,
            [Place('Ziel', route.points.last)],
            [route],
          );
          drive.history = cycle(drive.now);
          expect(drive.routing.queueNearSignal, isTrue);
          expect(drive.approachState.queued, isTrue);
          expect(drive.phoneEstimate.kmh, isNull);
          expect(drive.panel['kmh'], isNull);
          expect(drive.panel['arrival'], isNull);
        }
      },
    );
  }
}
