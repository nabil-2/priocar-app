import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/cameras.dart';

const _device = MethodChannel('priocar/device');
const _here = LatLng(53.55, 9.99);
final _now = DateTime.utc(2026, 12, 21, 12);
DateTime _after(int seconds) => _now.add(Duration(seconds: seconds));

const _common = {
  'id': 42,
  'lat': 53.55,
  'lon': 9.99,
  'speed': 50,
  'street': '  An  der\nBrücke ',
};
const _fixed = {..._common, 'type': 7, 'mobile': false};
const _mobile = {..._common, 'type': 8, 'mobile': true};

String _reply({
  List<Object?> rows = const [_fixed, _mobile],
  DateTime? fixed,
  DateTime? mobile,
  bool busy = false,
}) => jsonEncode({
  'rows': rows,
  'fixed': fixed?.millisecondsSinceEpoch ?? 0,
  'mobile': mobile?.millisecondsSinceEpoch ?? 0,
  'busy': busy,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late CameraFeed feed;
  late List<MethodCall> calls;
  late Future<String?> Function() response;
  setUp(() {
    feed = CameraFeed(endpoint: 'native');
    calls = [];
    response = () async => _reply(mobile: _now);
    messenger.setMockMethodCallHandler(_device, (call) async {
      calls.add(call);
      if (call.method == 'nearby') return response();
      if (call.method == 'stopCameras') return null;
      throw MissingPluginException();
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(_device, null);
  });

  test(
    'map reads have no location, speed, heading or refresh request',
    () async {
      final points = Float64List.fromList([53.55, 9.95]);
      var stamp = _now;
      messenger.setMockMethodCallHandler(_device, (call) async {
        calls.add(call);
        return {
          'fixed': points,
          'reports': points,
          'mobile': stamp.millisecondsSinceEpoch,
        };
      });
      final local = await feed.mapSnapshot(
        [52, 9, 54, 10],
        includeMobile: false,
        clock: () => _now,
      );
      expect(local?.fixed, points);
      expect(local?.reports, isNull);
      expect(calls.single.method, 'mapCameras');
      expect(calls.single.arguments, {
        'bounds': [52, 9, 54, 10],
        'includeMobile': false,
      });
      expect(feed.shouldPoll(_here, _now), isTrue);
      expect(feed.fresh(_here, _now), isFalse);
      final both = await feed.mapSnapshot(
        [52, 170, 54, 190],
        includeMobile: true,
        clock: () => _now,
      );
      expect(calls.last.arguments, {
        'bounds': [52, 170, 54, -170],
        'includeMobile': true,
      });
      expect(both?.reports, points);
      expect(both?.expires, _after(600));
      for (final age in [-600, 1]) {
        stamp = _after(age);
        final stale = await feed.mapSnapshot(
          [-84, -210, 84, 210],
          includeMobile: true,
          clock: () => _now,
        );
        expect(calls.last.arguments, {
          'bounds': [-84, -180, 84, 180],
          'includeMobile': true,
        });
        expect(stale?.fixed, points);
        expect(stale?.reports, isNull);
      }
      feed.suspend();
      expect(calls.map((c) => c.method).toSet(), {'mapCameras'});
    },
  );

  test(
    'missing or malformed map sources do not affect warning state',
    () async {
      final noProvider = CameraFeed(endpoint: '');
      Future<CameraMapData?> fetch(CameraFeed f) => f.mapSnapshot(
        [53, 9, 54, 10],
        includeMobile: true,
        clock: () => _now,
      );
      expect(await fetch(noProvider), isNull);
      expect(
        await feed.mapSnapshot(
          [54, 10, 53, 9],
          includeMobile: false,
          clock: () => _now,
        ),
        isNull,
      );
      expect(calls, isEmpty);
      expect(await fetch(feed), isNull);
      messenger.setMockMethodCallHandler(
        _device,
        (call) async => {
          'fixed': Float64List(1),
          'reports': Float64List(0),
          'mobile': 0,
        },
      );
      expect(await fetch(feed), isNull);
      expect(feed.failed, isFalse);
      expect(feed.busy, isFalse);
    },
  );

  test('only the configured build can start a local lookup', () async {
    const original = bool.fromEnvironment('PRIOCAR_ORIGINAL');
    expect(CameraFeed().endpoint, original ? 'native' : '');
    final disabled = CameraFeed(endpoint: '');
    expect(disabled.shouldPoll(_here, _now), isFalse);
    await disabled.poll(_here, _now);
    disabled.clear();
    feed.suspend();
    expect(calls, isEmpty);
  });

  test(
    'passes doubles to the local reader with speed in metres per second',
    () async {
      await feed.poll(_here, _now, kmh: 72, heading: 181.5);
      expect(calls.single.method, 'nearby');
      final args = calls.single.arguments as Map;
      expect(args, {
        'lat': 53.55,
        'lon': 9.99,
        'speed': 20.0,
        'heading': 181.5,
      });
      expect(args.values, everyElement(isA<double>()));
      expect(feed.status, 'Fest + mobil · gerade eben');
      expect(feed.failed, isFalse);
    },
  );

  test(
    'invalid GPS cannot initiate a lookup or block the next good fix',
    () async {
      for (final invalid in const [
        LatLng(double.nan, 10),
        LatLng(53, double.nan),
        LatLng(0, 0),
        LatLng(double.infinity, 10),
        LatLng(53, double.negativeInfinity),
        LatLng(-90.01, 10),
        LatLng(90.01, 10),
        LatLng(53, 180.01),
        LatLng(53, -180.01),
      ]) {
        expect(feed.shouldPoll(invalid, _now), isFalse);
        await feed.poll(invalid, _now);
      }
      expect(calls, isEmpty);
      await feed.poll(_here, _now, kmh: double.nan, heading: -1);
      expect(calls.single.arguments, {'lat': 53.55, 'lon': 9.99, 'speed': 0.0});
      expect(feed.fresh(_here, _now), isTrue);
    },
  );

  test(
    'same IDs from different databases survive and duplicate IDs collapse',
    () async {
      response = () async => _reply(
        rows: [_fixed, _fixed, _mobile],
        fixed: _after(-86400),
        mobile: _after(-120),
      );
      await feed.poll(_here, _now);
      final cameras = feed.nearby(_here, _now);
      expect(cameras, hasLength(2));
      expect(cameras.map((c) => c.origin), everyElement(CameraOrigin.direct));
      final fixed = cameras.singleWhere((c) => !c.mobile);
      final mobile = cameras.singleWhere((c) => c.mobile);
      expect(fixed.point, _here);
      expect(fixed.label, 'Fest · 50 km/h');
      expect(fixed.street, 'An der Brücke');
      expect(fixed.updated, _after(-86400));
      expect(mobile.label, 'Mobil · 50 km/h');
      expect(mobile.updated, _after(-120));
      expect(feed.status, 'Fest + mobil · vor 2 min');
    },
  );

  test('uses the original type codes and handles mobile subtypes', () async {
    const types = {
      7: 'Fest',
      8: 'Mobil',
      10: 'Rotlicht & Tempo',
      11: 'Rotlicht',
      12: 'Abschnittskontrolle',
      13: 'Abschnittsende',
    };
    response = () async => _reply(
      mobile: _now,
      rows: [
        for (final type in types.keys)
          {
            ..._fixed,
            'id': type,
            'type': type,
            'speed': 0,
            'mobile': type == 8,
          },
        {..._mobile, 'id': 111, 'type': 11, 'speed': 999},
      ],
    );
    await feed.poll(_here, _now);
    final cameras = feed.nearby(_here, _now);
    expect(cameras.map((c) => c.label), [...types.values, 'Rotlicht mobil']);
    expect(cameras.where((c) => c.mobile), hasLength(2));
  });

  test(
    'skips malformed rows, invalid coordinates and points outside 1.8 km',
    () async {
      response = () async => _reply(
        rows: [
          null,
          'bad',
          {},
          {..._fixed, 'id': 'bad'},
          {..._fixed, 'type': 999},
          {..._fixed, 'lat': '53.55'},
          {..._fixed, 'lat': 95},
          {..._fixed, 'lon': 369.99},
          {..._fixed, 'mobile': null},
          {..._fixed, 'id': 2, 'lat': 53.567},
          {..._fixed, 'id': 3, 'lat': 53.566, 'street': 'x' * 161},
        ],
      );
      await feed.poll(_here, _now);
      final camera = feed.nearby(_here, _now).single;
      expect(camera.point.latitude, 53.566);
      expect(camera.street, isEmpty);
    },
  );

  test(
    'unavailable, future or stale mobile timestamps leave the fixed seed usable',
    () async {
      for (final stamp in [null, _after(1), _after(-600), _after(-800)]) {
        response = () async => _reply(
          mobile: stamp,
          rows: [
            _fixed,
            _mobile,
            {..._fixed, 'id': 3, 'type': 8},
            {..._fixed, 'id': 4, 'mobile': true},
          ],
        );
        await feed.poll(_here, _now);
        final fixed = feed.nearby(_here, _now).single;
        expect(fixed.mobile, isFalse);
        expect(fixed.updated, isNull);
        expect(feed.failed, isFalse);
        expect(feed.status, 'Nur feste Standorte · Mobil offline');
        feed.clear();
      }
    },
  );

  test('mobile rows expire at ten minutes even between local reads', () async {
    var clock = _now;
    response = () async => _reply(mobile: _after(-599));
    await feed.poll(_here, _now, clock: () => clock);
    expect(feed.nearby(_here, clock), hasLength(2));
    expect(feed.status, 'Fest + mobil · vor 9 min');
    clock = _after(1);
    expect(feed.nearby(_here, clock).single.mobile, isFalse);
    expect(feed.status, 'Nur feste Standorte · Mobil offline');
    await feed.poll(_here, _after(4));
    expect(feed.nearby(_here, _after(4)).single.mobile, isFalse);
  });

  test(
    'a clock rollback during a query discards the reply and permits a retry',
    () async {
      await feed.poll(_here, _now, clock: () => _after(-10));
      expect(feed.nearby(_here, _after(-10)), isEmpty);
      expect(feed.shouldPoll(_here, _after(-10)), isTrue);
      await feed.poll(_here, _after(-10));
      expect(feed.nearby(_here, _after(-10)).single.mobile, false);
    },
  );

  test(
    'local snapshots expire from receipt and reject time travel or a distant fix',
    () async {
      await feed.poll(_here, _now, clock: () => _after(3));
      expect(feed.fresh(_here, _after(2)), isFalse);
      expect(feed.fresh(_here, _after(47)), isTrue);
      expect(feed.fresh(_here, _after(48)), isFalse);
      expect(feed.fresh(const LatLng(53.57, 9.99), _after(4)), isFalse);
      expect(feed.nearby(_here, _after(48)), isEmpty);
    },
  );

  test('a distant pending query does not relocate the old snapshot', () async {
    await feed.poll(_here, _now);
    final reply = Completer<String>();
    response = () => reply.future;
    const jump = LatLng(53.60, 9.99);
    final pending = feed.poll(jump, _after(2));
    expect(feed.fresh(jump, _after(2)), isFalse);
    expect(feed.fresh(_here, _after(2)), isTrue);
    reply.complete(
      _reply(
        rows: [
          {..._fixed, 'lat': jump.latitude},
        ],
      ),
    );
    await pending;
    expect(feed.nearby(jump, _after(2)).single.point, jump);
    expect(feed.fresh(_here, _after(2)), isFalse);
  });

  test('polls every 15 seconds or after moving over 100 metres', () async {
    await feed.poll(_here, _now);
    expect(feed.shouldPoll(_here, _after(14)), isFalse);
    expect(feed.shouldPoll(_here, _after(15)), isTrue);
    await feed.poll(const LatLng(53.5508, 9.99), _after(1));
    expect(calls, hasLength(1));
    await feed.poll(const LatLng(53.551, 9.99), _after(2));
    expect(calls, hasLength(2));
  });

  test(
    'reads every four seconds during an update or before first mobile sync',
    () async {
      for (final busy in [true, false]) {
        response = () async => _reply(busy: busy);
        await feed.poll(_here, _now);
        expect(feed.busy, busy);
        if (busy) expect(feed.status, 'Feste Standorte · Mobilabruf …');
        expect(feed.shouldPoll(_here, _after(3)), isFalse);
        expect(feed.shouldPoll(_here, _after(4)), isTrue);
        feed.suspend();
      }
      response = () async => _reply(mobile: _now, busy: true);
      await feed.poll(_here, _now);
      expect(feed.shouldPoll(_here, _after(4)), isTrue);
      expect(feed.nearby(_here, _now), hasLength(2));
    },
  );

  test(
    'missing or malformed replies invalidate previous data and can recover',
    () async {
      await feed.poll(_here, _now);
      var seconds = 15;
      for (final error in <Future<String?> Function()>[
        () async => null,
        () async => 'broken',
        () async => '{}',
        () async => '{"rows":{},"mobile":0,"fixed":0,"busy":false}',
        () async => throw PlatformException(code: 'db-error'),
        () async => throw MissingPluginException(),
      ]) {
        response = error;
        await feed.poll(_here, _after(seconds));
        expect(feed.failed, isTrue);
        expect(feed.busy, isFalse);
        expect(feed.fresh(_here, _after(seconds)), isFalse);
        expect(feed.nearby(_here, _after(seconds)), isEmpty);
        seconds += 4;
      }
      response = () async => _reply(rows: []);
      await feed.poll(_here, _after(seconds));
      expect(feed.failed, isFalse);
      expect(feed.fresh(_here, _after(seconds)), isTrue);
    },
  );

  test(
    'suspending or clearing stops the native updater once per session',
    () async {
      feed.clear();
      expect(calls, isEmpty);
      await feed.poll(_here, _now);
      feed.suspend();
      feed.clear();
      expect(feed.nearby(_here, _now), isEmpty);
      expect(feed.busy, isFalse);
      expect(feed.shouldPoll(_here, _now), isTrue);
      await feed.poll(_here, _now);
      feed.clear();
      expect(calls.map((c) => c.method), [
        'nearby',
        'stopCameras',
        'nearby',
        'stopCameras',
      ]);
      expect(
        calls.where((c) => c.method == 'stopCameras').map((c) => c.arguments),
        everyElement(isNull),
      );
    },
  );

  test(
    'a late reply cannot restore data or end the next pending query',
    () async {
      final old = Completer<String>();
      final current = Completer<String>();
      response = () => old.future;
      final stale = feed.poll(_here, _now);
      expect(feed.busy, isTrue);
      expect(feed.shouldPoll(_here, _after(60)), isFalse);
      feed.clear();
      response = () => current.future;
      final next = feed.poll(_here, _after(1));
      old.complete(_reply(mobile: _now));
      await stale;
      expect(feed.busy, isTrue);
      expect(feed.fresh(_here, _after(1)), isFalse);
      current.complete(_reply(rows: []));
      await next;
      expect(feed.busy, isFalse);
      expect(feed.fresh(_here, _after(1)), isTrue);
      expect(feed.nearby(_here, _after(1)), isEmpty);
    },
  );
}
