import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _start = LatLng(53.5, 10);
const _goal = LatLng(53.501, 10.001);

class _Gps extends GeolocatorPlatform {
  final fixes = StreamController<Position>.broadcast();
  bool permitted = true;
  int starts = 0;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      permitted ? LocationPermission.whileInUse : LocationPermission.denied;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    starts++;
    return fixes.stream;
  }

  void emit(DateTime now) => fixes.add(
    Position(
      longitude: _start.longitude,
      latitude: _start.latitude,
      timestamp: now,
      accuracy: 3,
      altitude: 0,
      altitudeAccuracy: 1,
      heading: 0,
      headingAccuracy: 3,
      speed: 10,
      speedAccuracy: 1,
      hasHeading: true,
      hasSpeed: true,
    ),
  );
}

class _Routes extends RouteService {
  int searches = 0, requests = 0;
  @override
  Future<List<Place>> search(String query, LatLng? near) async {
    searches++;
    return List.generate(8, (i) => Place('$query $i', _goal));
  }

  @override
  Future<DriveRoute> directions(LatLng here, LatLng destination) async {
    requests++;
    return DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'distance': 200,
          'duration': 60,
          'geometry': {
            'coordinates': [
              [10, 53.5],
              [10, 53.501],
              [10.001, 53.501],
            ],
          },
          'legs': [
            {
              'steps': [
                {
                  'name': 'Alte Straße',
                  'maneuver': {
                    'type': 'depart',
                    'location': [10, 53.5],
                  },
                },
                {
                  'name': 'Markt',
                  'maneuver': {
                    'type': 'turn',
                    'modifier': 'right',
                    'location': [10, 53.501],
                  },
                },
              ],
            },
          ],
        },
      ],
    });
  }
}

class _Drive extends Drive {
  _Drive(_Routes routes) : super(services: routes);
  @override
  DateTime now = DateTime.utc(2026, 12, 20, 12);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const host = MethodChannel('priocar/projection');
  const media = MethodChannel('priocar/device');
  const google = MethodChannel('priocar/google');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final frames = <Map>[];
  final outputs = <String>[];
  late _Drive d;
  late _Gps gps;
  late _Routes routes;
  late GeolocatorPlatform old;
  late Completer<bool> ready;

  Future<dynamic> send(String method, [Object? data]) async {
    final reply = Completer<ByteData?>();
    await messenger.handlePlatformMessage(
      host.name,
      codec.encodeMethodCall(MethodCall(method, data)),
      reply.complete,
    );
    final response = await reply.future;
    return response == null ? null : codec.decodeEnvelope(response);
  }

  setUp(() {
    old = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    routes = _Routes();
    d = _Drive(routes);
    frames.clear();
    outputs.clear();
    SharedPreferences.setMockInitialValues({'lights': false});
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    messenger.setMockMethodCallHandler(google, (_) async => null);
    messenger.setMockMethodCallHandler(media, (call) async {
      outputs.add(call.method);
      if (call.method == 'startTrip') return true;
      return null;
    });
    messenger.setMockMethodCallHandler(host, (call) async {
      if (call.method == 'ready') return ready.future;
      if (call.method == 'frame') frames.add(call.arguments as Map);
      return null;
    });
  });
  tearDown(() {
    GeolocatorPlatform.instance = old;
    gps.fixes.close();
    messenger.setMockMessageHandler('flutter/assets', null);
    for (final channel in [host, media, google]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  Future<void> start(WidgetTester tester) async {
    ready = Completer<bool>();
    ready.complete(true);
    await d.start();
    await tester.pump();
    gps.emit(d.now);
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets(
    'attached car owns a heartbeat independent of the media session',
    (tester) async {
      await start(tester);
      expect(frames.last['located'], true);
      expect(frames.last['status'], 'Freie Fahrt');
      expect(frames.last['road']['pins'], isNotEmpty);
      d.active(false);
      final count = frames.length;
      await tester.pump(const Duration(milliseconds: 499));
      expect(frames, hasLength(count));
      await tester.pump(const Duration(milliseconds: 1));
      expect(frames, hasLength(count + 1));
      expect(frames.last['road']['path'], isNull);
      expect(outputs, isNot(contains('panel')));
      expect(d.tripActive, isFalse);
      await send('attach');
      expect(frames.last['road']['camera'], isNotNull);
      expect(frames.last['road']['pins'], isNotEmpty);
      expect(gps.starts, 1);
      expect(gps.fixes.hasListener, isTrue);
      await send('detach');
      expect(gps.fixes.hasListener, isFalse);
      final stopped = frames.length;
      await tester.pump(const Duration(seconds: 1));
      expect(frames, hasLength(stopped));
      await send('attach');
      await tester.pump();
      expect(gps.starts, 2);
      expect(frames.last['located'], false);
      d.dispose();
    },
  );

  testWidgets(
    'removing the phone window restores native GPS on the surviving engine',
    (tester) async {
      await start(tester);
      d.googleEnabled = true;
      d.setGoogleGuidance(true);
      d.guidancePath(Float64List.fromList([53.5, 10, 53.501, 10.001]));
      d.active(false);
      expect(gps.starts, 1);
      d.phoneDetached();
      await tester.pump();
      expect(gps.starts, 2);
      expect(frames.last['google'], false);
      expect(frames.last['located'], false);
      gps.emit(d.now);
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['located'], true);
      expect(frames.last['road']['pins'], isNotEmpty);
      expect(frames.last['road']['path'], isEmpty);
      await send('detach');
      expect(gps.fixes.hasListener, false);
      d.dispose();
    },
  );

  testWidgets(
    'stationary map survives a slow fix but turn and signal data expire',
    (tester) async {
      await start(tester);
      d.kmh = 0;
      await send('route', {'name': 'Ziel', 'lat': 53.501, 'lon': 10.001});
      expect(frames.last['nav'], isNotNull);
      d.now = d.now.add(const Duration(milliseconds: 2201));
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['located'], true);
      expect(frames.last['nav'], isNull);
      expect(frames.last['panel'], isEmpty);
      expect(frames.last['road']['pins'], isNotEmpty);
      d.now = d.now.add(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['located'], false);
      expect(frames.last['road']['pins'], isEmpty);
      d.dispose();
    },
  );

  testWidgets(
    'explicit search, route, reroute and stop share the local route',
    (tester) async {
      await start(tester);
      expect(await send('search', ' '), isEmpty);
      final results = await send('search', ' Markt ') as List;
      expect(results, hasLength(5));
      expect(results.first, {'name': 'Markt 0', 'lat': 53.501, 'lon': 10.001});
      expect(routes.searches, 1);
      expect(
        await send('route', {'name': 'Ziel', 'lat': double.nan, 'lon': 10}),
        isA<String>(),
      );
      expect(await send('reroute'), isA<String>());
      expect(routes.requests, 0);
      expect(await send('route', results.first), isNull);
      expect(d.destination?.name, 'Markt 0');
      expect(frames.last['road']['path'], hasLength(6));
      expect(frames.last['road']['steps'], hasLength(2));
      expect(frames.last['road']['distance'], 200.0);
      expect(frames.last['road']['steps'][1][3], 'turn');
      final nav = frames.last['nav'] as Map;
      expect(nav['cue'], 'Rechts abbiegen · Markt');
      expect(nav['street'], 'Alte Straße');
      expect(nav['type'], 'turn');
      expect(nav['modifier'], 'right');
      expect(nav['remaining'], 200.0);
      expect(nav['remainingSeconds'], 60.0);
      expect(nav['turnSeconds'], closeTo(nav['turn'] * .3, .01));
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['path'], isNull);
      expect(routes.requests, 1);
      expect(await send('reroute'), isNull);
      expect(routes.requests, 2);
      await send('stop');
      expect(d.destination, isNull);
      expect(frames.last.containsKey('nav'), false);
      expect(frames.last['road']['path'], isEmpty);
      d.dispose();
    },
  );

  testWidgets('GPS loss, Google guidance and demo clear sensitive map data', (
    tester,
  ) async {
    await start(tester);
    d.googleEnabled = true;
    expect(frames.last['google'], false);
    d.setGoogleGuidance(true);
    d.guidancePath(Float64List.fromList([53.5, 10, 53.501, 10.001]));
    await tester.pump(const Duration(milliseconds: 500));
    expect(frames.last['google'], true);
    expect(frames.last['road']['camera'], isNull);
    expect(frames.last['road']['path'], isEmpty);
    expect(frames.last['road']['pins'], isEmpty);
    expect(frames.last['nav'], isNull);
    d.guidancePath(null);
    await tester.pump(const Duration(milliseconds: 500));
    expect(frames.last['google'], true);
    expect(
      await send('route', {'name': 'Ort', 'lat': 53.5, 'lon': 10}),
      isA<String>(),
    );
    expect(routes.requests, 0);
    d.setGoogleGuidance(false);
    expect(frames.last['road']['pins'], isNotEmpty);
    d.now = d.now.add(const Duration(milliseconds: 2201));
    await tester.pump(const Duration(milliseconds: 500));
    expect(frames.last['located'], false);
    expect(frames.last['road']['pins'], isEmpty);
    expect(frames.last['panel'], isEmpty);
    d.example();
    expect(frames.last['demo'], true);
    expect(frames.last['located'], false);
    expect(frames.last['road']['camera'], isNull);
    expect(await send('search', 'Fake'), isEmpty);
    expect(routes.searches, 0);
    d.dispose();
  });

  testWidgets(
    'detach overrides a delayed ready, permission recovery needs no new engine',
    (tester) async {
      gps.permitted = false;
      ready = Completer<bool>();
      await d.start();
      await send('detach');
      ready.complete(true);
      await tester.pump(const Duration(seconds: 1));
      expect(frames, isEmpty);
      d.active(false);
      await send('attach');
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['status'], contains('erlauben'));
      expect(gps.starts, 0);
      gps.permitted = true;
      d.active(true);
      await tester.pump();
      expect(gps.starts, 1);
      expect(await d.startTrip(), true);
      d.active(false);
      await send('detach');
      expect(gps.fixes.hasListener, true);
      d.stopTrip(native: true);
      expect(gps.fixes.hasListener, false);
      d.dispose();
    },
  );
}
