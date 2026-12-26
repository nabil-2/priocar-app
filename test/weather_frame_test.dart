import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/atmosphere_panel.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/dwd_weather.dart';
import 'package:priobike/drive/hamburg_crossings.dart';
import 'package:priobike/drive/live_weather.dart';
import 'package:priobike/drive/road_scene.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/route_weather.dart';
import 'package:priobike/drive/weather_frame.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _now = DateTime.utc(2026, 12, 26, 7, 45);
const _home = LatLng(53.55, 9.99);

class _Drive extends Drive {
  @override
  DateTime now = _now;
  @override
  bool get located => here != null;
}

WeatherValue<T> _sample<T>(T value, int minutes) => WeatherValue(
  value: value,
  source: 'Test',
  observedAt: _now,
  receivedAt: _now,
  validUntil: _now.add(Duration(minutes: minutes)),
  status: WeatherStatus.estimated,
);

RouteWeather _weather(Precipitation kind) => RouteWeather(
  validAt: _now,
  latitude: 53.55,
  longitude: 9.99,
  sunAzimuthDeg: 130,
  sunElevationDeg: -1,
  precipitation: _sample(kind, 10),
  intensityMmPerHour: _sample(3.5, 5),
  cloudFraction: _sample(.8, 60),
  windSpeedMps: _sample(4.0, 60),
  windFromDeg: _sample(110.0, 60),
  visibilityKm: _sample(.5, 60),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'weather packet matches Android and respects separate validity intervals',
    () {
      final ms = _now.millisecondsSinceEpoch;
      final w = _weather(Precipitation.graupel);
      Float64List at(int minutes) => weatherPacket(
        w,
        _now.add(Duration(minutes: minutes)),
        covered: true,
        reduced: true,
      );
      expect(at(0), [
        ms,
        130,
        -1,
        1,
        4,
        3.5,
        .8,
        4,
        110,
        .5,
        ms + 600000,
        ms + 300000,
        ms + 3600000,
        1,
        1,
      ]);
      expect(at(5).sublist(4, 6), [4, -1]);
      expect(at(10).sublist(4, 7), [-1, -1, .8]);
      expect(at(60).sublist(4, 13), [-1, -1, -1, -1, -1, -1, 0, 0, 0]);
      expect(at(-1).sublist(4, 13), at(60).sublist(4, 13));
      expect([null, ...Precipitation.values].map(weatherCode), [
        -1,
        0,
        1,
        2,
        3,
        4,
        5,
        6,
      ]);
    },
  );

  for (final phone in [true, false]) {
    test(
      'GPS light deltas survive panning, reset and suspension (phone=$phone)',
      () {
        final d = _Drive()
          ..here = _home
          ..accuracy = 3;
        addTearDown(d.dispose);
        final scene = RoadScene();
        Float64List? frame([Place? pin]) =>
            scene.frame(d, pin, phone: phone)?['weather'] as Float64List?;
        final first = frame()!;
        expect(first[4], -1);
        expect(frame(const Place('Berlin', LatLng(52.52, 13.405))), isNull);
        d.now = _now.add(const Duration(seconds: 30));
        expect(frame()![0], first[0] + 30000);
        d.updateWeather(_weather(Precipitation.sleet));
        expect(frame()![4], 2);
        expect(frame(), isNull);
        d.atmosphere.setReduced(true);
        expect(frame()![14], 1);
        expect(scene.suspend()!['weather'], isEmpty);
        expect(frame()![4], 2);
        scene.reset();
        expect(frame()![4], 2);
        d.atmosphere.setEnabled(false);
        expect(frame(), isEmpty);
        expect(frame(), isNull);
        d.atmosphere.setEnabled(true);
        expect(frame(), hasLength(15));
        d.here = null;
        expect(frame(), isEmpty);
      },
    );
  }

  test('Elbtunnel coverage ends when the route is dropped', () {
    final points = [
      for (final (lat, lon)
          in hamburgCrossings.singleWhere((w) => w.$1 == 3127133).$5)
        LatLng(lat / 1e6, lon / 1e6),
    ];
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              for (final p in points) [p.longitude, p.latitude],
            ],
          },
        },
      ],
    });
    final p = points[points.length ~/ 2];
    final d = _Drive()
      ..here = p
      ..accuracy = 3
      ..route = route
      ..progress = route.progress(p);
    addTearDown(d.dispose);
    final sender = WeatherFrames();
    double covered() {
      final row = <String, Object>{};
      sender.write(d, row);
      return (row['weather'] as Float64List)[13];
    }

    expect(covered(), 1);
    d.route = null;
    expect(covered(), 0);
  });

  test(
    'free driving requires consent and reuses a preview for both displays',
    () async {
      var now = _now;
      var allowed = false;
      final loaded = <DwdField?>[];
      final seen = <DwdField?>[];
      final result = Completer<DwdField>();
      final live = LiveWeather(
        clock: () => now,
        allowed: () => allowed,
        changed: () {},
        publish: seen.add,
        load: (_, previous) {
          loaded.add(previous);
          return result.future;
        },
      );
      addTearDown(live.dispose);
      live.tick();
      allowed = true;
      live.tick();
      expect(loaded, isEmpty);
      final preview = DwdField(now, null, null, null);
      live.accept(preview);
      live.setAutomatic(true);
      live.tick();
      expect(loaded, isEmpty);
      now = now.add(const Duration(minutes: 5));
      allowed = false;
      live.tick();
      expect(loaded, isEmpty);
      allowed = true;
      live.tick();
      live.tick();
      expect(loaded, [preview]);
      final next = DwdField(now, null, null, null);
      result.complete(next);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [preview, next]);
      expect(live.loading, isFalse);
      live.setEnabled(false);
      expect(live.cached, isNull);
      expect(live.automatic, isFalse);
      expect(seen.last, isNull);
    },
  );

  for (final stop in ['background', 'revoke', 'dispose']) {
    test('ignore a delayed reply on $stop', () async {
      final pending = Completer<DwdField>();
      var allowed = true;
      final seen = <DwdField?>[];
      final live = LiveWeather(
        clock: () => _now,
        allowed: () => allowed,
        changed: () {},
        publish: seen.add,
        load: (_, _) => pending.future,
      );
      live.setAutomatic(true);
      live.tick();
      expect(live.loading, isTrue);
      if (stop == 'background') {
        allowed = false;
        live.tick();
      } else if (stop == 'revoke') {
        live.setAutomatic(false);
      } else {
        live.dispose();
      }
      pending.complete(DwdField(_now, null, null, null));
      await Future<void>.delayed(Duration.zero);
      expect(live.loading, isFalse);
      expect(seen.whereType<DwdField>(), isEmpty);
      expect(live.cached, isNull);
      live.dispose();
    });
  }

  test('failed refresh keeps the five-minute request limit', () async {
    var now = _now;
    var calls = 0;
    final live = LiveWeather(
      clock: () => now,
      allowed: () => true,
      changed: () {},
      publish: (_) {},
      load: (_, _) async {
        calls++;
        throw const FormatException();
      },
    );
    addTearDown(live.dispose);
    live.setAutomatic(true);
    live.tick();
    await Future<void>.delayed(Duration.zero);
    expect(live.failed, isTrue);
    now = now.add(const Duration(seconds: 299));
    live.tick();
    expect(calls, 1);
    now = now.add(const Duration(seconds: 1));
    live.tick();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 2);
  });

  test(
    'range fetch reads only the first member and rejects oversize or truncated replies',
    () async {
      Future<Uint8List> read(
        int length, {
        String range = 'bytes 0-519/2000000',
        int size = 4,
      }) => currentRainBytes(
        MockClient((request) async {
          expect(request.url.toString(), dwdRain);
          expect(request.headers['range'], 'bytes=0-1048575');
          final data = Uint8List(length)
            ..setAll(124, size.toRadixString(8).codeUnits);
          return http.Response.bytes(
            data,
            206,
            headers: {'content-range': range},
          );
        }),
      );
      expect(await read(520), hasLength(516));
      await expectLater(
        read(514, range: 'bytes 0-513/2000000'),
        throwsFormatException,
      );
      await expectLater(
        read(520, range: 'bytes 0-519/404'),
        throwsFormatException,
      );
      await expectLater(
        read(520, range: 'bytes 0-unknown'),
        throwsFormatException,
      );
      await expectLater(
        read(520, range: 'bytes 512-1031/2000000'),
        throwsFormatException,
      );
      await expectLater(read(520, size: 1 << 20), throwsFormatException);
      await expectLater(read((1 << 20) + 1), throwsFormatException);
    },
  );

  test(
    'a restart preserves the request deadline and old samples leave memory',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var now = _now;
      var calls = 0;
      final seen = <DwdField?>[];
      var online = true;
      LiveWeather make() => LiveWeather(
        clock: () => now,
        allowed: () => online,
        changed: () {},
        publish: seen.add,
        load: (_, _) async {
          calls++;
          return DwdField(now, null, null, null);
        },
      )..restore(prefs);
      final first = make()
        ..setAutomatic(true)
        ..tick();
      await Future<void>.delayed(Duration.zero);
      first.dispose();
      final restored = make();
      addTearDown(restored.dispose);
      restored.tick();
      expect(calls, 1);
      now = now.add(const Duration(minutes: 5));
      restored.tick();
      await Future<void>.delayed(Duration.zero);
      expect(calls, 2);
      online = false;
      now = now.add(const Duration(minutes: 90));
      restored.tick();
      expect(restored.cached, isNull);
      expect(seen.last, isNull);
    },
  );

  test(
    'online policy gates real free driving even with no offline package',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final d = _Drive()
        ..here = _home
        ..accuracy = 3;
      addTearDown(d.dispose);
      await d.routing.restore(prefs);
      const channel = MethodChannel('priocar/offline');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var online = false;
      var preferOffline = false;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {
          'online': online,
          'preferOffline': preferOffline,
          'available': false,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      expect(d.atmosphere.allowed(), isFalse);
      await d.services.offline!.policy();
      expect(d.atmosphere.allowed(), isFalse);
      online = true;
      preferOffline = true;
      await d.services.offline!.policy();
      expect(d.atmosphere.allowed(), isFalse);
      preferOffline = false;
      await d.services.offline!.policy();
      expect(d.route, isNull);
      expect(d.atmosphere.allowed(), isTrue);
      d.demo = true;
      expect(d.atmosphere.allowed(), isFalse);
      d.demo = false;
      d.routing.municipal = false;
      expect(d.atmosphere.allowed(), isFalse);
      d.routing.municipal = true;
      d.here = const LatLng(0, 0);
      expect(d.atmosphere.allowed(), isFalse);
    },
  );

  test('fresh samples suppress all three automatic DWD requests', () async {
    final at = DateTime.now().toUtc();
    final grid = (at: at, data: ByteData(4));
    final cached = DwdField(at, grid, grid, (
      at: at,
      cloud: .5,
      speed: 1.0,
      from: 90.0,
      visibility: 3.0,
    ));
    var calls = 0;
    final next = await loadCurrentDwd(
      MockClient((_) async {
        calls++;
        return http.Response('', 500);
      }),
      cached,
    );
    expect(calls, 0);
    expect(next.kind, grid);
    expect(next.intensity, grid);
    expect(next.station, cached.station);
  });

  testWidgets(
    'automatic weather is opt-in even on a narrow phone and can be revoked',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final d = _Drive();
      addTearDown(d.dispose);
      d.atmosphere.restore(prefs);
      const channel = MethodChannel('priocar/offline');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {'online': true, 'preferOffline': false},
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await d.services.offline!.policy();
      await tester.binding.setSurfaceSize(const Size(320, 680));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ListView(children: [AtmospherePanel(d)])),
        ),
      );
      Future<void> tap(String caption) async {
        final label = find.text(caption);
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        await tester.tap(label);
        await tester.pumpAndSettle();
      }

      await tap('Tageslicht & Wetter');
      await tap('Bewegung reduzieren');
      expect(d.atmosphere.reduced, isTrue);
      const toggle = 'DWD automatisch aktualisieren';
      await tap(toggle);
      expect(find.textContaining('IP-Adresse'), findsOneWidget);
      expect(d.atmosphere.automatic, isFalse);
      await tap('Abbrechen');
      expect(d.atmosphere.automatic, isFalse);
      await tap(toggle);
      await tap('Aktivieren');
      expect(d.atmosphere.automatic, isTrue);
      final restored = _Drive();
      addTearDown(restored.dispose);
      restored.atmosphere.restore(prefs);
      expect(restored.atmosphere.automatic, isTrue);
      expect(restored.atmosphere.reduced, isTrue);
      await tap(toggle);
      expect(prefs.getBool('atmosphere.automatic'), isFalse);
    },
  );
}
