import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/cameras.dart';

const _point = LatLng(53.55, 9.99);
final _now = DateTime.utc(2026, 12, 21);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('priocar/device');

  Future<Camera> camera(Map<String, Object?> fields) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'nearby');
      expect(call.arguments['heading'], 192.0);
      return jsonEncode({
        'fixed': 0,
        'mobile': _now.millisecondsSinceEpoch,
        'busy': false,
        'rows': [
          {
            'id': 42,
            'lat': _point.latitude,
            'lon': _point.longitude,
            'type': 7,
            'mobile': false,
            ...fields,
          },
        ],
      });
    });
    final feed = CameraFeed(endpoint: 'native');
    await feed.poll(_point, _now, heading: 192);
    return feed.nearby(_point, _now).single;
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('preserves monitored travel direction, including due north', () async {
    expect((await camera({'direction': 0})).direction, 0.0);
    expect((await camera({'direction': 359.5})).direction, 359.5);
    final report = await camera({'id': -3, 'mobile': true, 'direction': 90});
    expect(report.mobile, isTrue);
    expect(report.direction, 90.0);
  });

  test(
    'never substitutes GPS bearing, raw heading or a malformed value',
    () async {
      expect((await camera({})).direction, isNull);
      expect((await camera({'hdg': 25, 'hdgtype': 0})).direction, isNull);
      for (final invalid in [null, -1, 360, 721, '90', false]) {
        final row = await camera({'direction': invalid});
        expect(row.direction, isNull);
        expect(row.point, _point);
      }
    },
  );

  test('offline and Dash positions alone have no known direction', () {
    final offline = CameraIndex.decode(['[[53550000,9990000,0]]', '{}']);
    expect(offline.items.single.direction, isNull);
    final dash = Camera.fromDash({
      'lat': _point.latitude,
      'lon': _point.longitude,
      'updated': _now.millisecondsSinceEpoch,
    }, _now);
    expect(dash!.direction, isNull);
  });
}
