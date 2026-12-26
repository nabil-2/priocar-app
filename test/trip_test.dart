import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:priobike/drive/trip_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Gps extends GeolocatorPlatform {
  final stream = StreamController<Position>.broadcast();
  Duration? interval;
  LocationAccuracyStatus precision = LocationAccuracyStatus.precise;
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => precision;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    interval = (locationSettings as AndroidSettings).intervalDuration;
    return stream.stream;
  }
}

class _Trip extends Drive {
  _Trip() : super(feed: CameraFeed(endpoint: 'native'));
  @override
  DateTime now = DateTime.utc(2026, 12, 21, 11);
}

class _StatusTrip extends _Trip {
  @override
  double? currentSpeedKmh = 18;
  @override
  bool usingVehicleSpeed = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Gps gps;
  late GeolocatorPlatform old;
  late _Trip d;
  final updates = <Map>[];
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    old = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    d = _Trip();
    updates.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'startTrip') return true;
      if (call.method == 'panel') updates.add(call.arguments as Map);
      return null;
    });
  });
  tearDown(() {
    d.dispose();
    gps.stream.close();
    GeolocatorPlatform.instance = old;
    messenger.setMockMethodCallHandler(channel, null);
  });

  for (final (width, height, scale, brightness) in [
    (320, 570, 1.65, Brightness.dark),
    (412, 850, 1.0, Brightness.light),
  ]) {
    testWidgets(
      'trip settings and help in ${brightness.name} mode fit ${width}dp at text scale $scale',
      (tester) async {
        tester.view.physicalSize = Size(width.toDouble(), height.toDouble());
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(theme: driveTheme(brightness), home: SettingsPage(d)),
        );
        Future<void> tap(String label) async {
          final target = find.text(label);
          await tester.scrollUntilVisible(
            target,
            180,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          await Scrollable.ensureVisible(tester.element(target), alignment: .5);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        Future<void> back() async {
          await tester.pageBack();
          await tester.pumpAndSettle();
        }

        await tap('Android Auto');
        await tap('PrioCar Navi · Vollbild');
        expect(find.textContaining('Google-Play-Test'), findsOneWidget);
        await tap('PrioCar Navi · Vollbild');
        await tap('Fahrzeugdaten');
        expect(find.text('Keine Fahrzeugdaten verfügbar.'), findsOneWidget);
        await tap('Fahrzeugdaten');
        await tap('Anzeige im Auto einrichten');
        expect(find.textContaining('PrioCar-Widget'), findsOneWidget);
        await tap('Grün');
        await tap('So liest du die Anzeige');
        expect(find.textContaining('Gelbbeginn'), findsOneWidget);
        expect(d.tripActive, isFalse);
        await back();

        await tap('Ton bei Grün');
        expect(d.greenChime, isTrue);
        await tap('Obergrenze der Temposchätzung');
        await tap('40 km/h');
        expect(d.cap, 40);
        await tap('Karte & Navigation');
        expect(find.text('Karte bedienen'), findsOneWidget);
        await back();
        await tap('Standort & Dienste');
        expect(find.textContaining('GPS-Spuren'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Softwarelizenzen'), 250);
        await tester.pumpAndSettle();
        expect(find.text('Softwarelizenzen').hitTestable(), findsOneWidget);
        await tester.scrollUntilVisible(
          find.textContaining('Datenlizenz Deutschland – Namensnennung 2.0'),
          250,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Datenlizenz Deutschland – Namensnennung 2.0'),
          findsOneWidget,
        );
        await back();
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'vehicle status polls only when visible and expanded, including live fallback',
    (t) async {
      d.dispose();
      final drive = _StatusTrip();
      d = drive;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var reads = 0;
      Map<String, Object>? status = {'projected': true};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'vehicleStatus') return null;
        reads++;
        return status;
      });
      await t.pumpWidget(MaterialApp(theme: driveTheme(), home: TripPage(d)));
      await t.pump(const Duration(seconds: 1));
      expect(reads, 0);
      expect(find.text('18 km/h · GPS'), findsOneWidget);
      final tile = find.text('Fahrzeugdaten');
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(reads, greaterThan(0));
      expect(
        find.descendant(
          of: find.widgetWithText(ExpansionTile, 'Fahrzeugdaten'),
          matching: find.text('Android Auto'),
        ),
        findsOneWidget,
      );
      expect(find.text('Keine Fahrzeugdaten verfügbar.'), findsOneWidget);
      status = {'speedSource': 'USB', 'speedAge': 90};
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(find.text('18 km/h · GPS'), findsOneWidget);
      expect(find.text('Alternative Tempoquelle'), findsOneWidget);
      expect(find.text('Keine Fahrzeugdaten verfügbar.'), findsNothing);
      drive.currentSpeedKmh = null;
      drive.notifyListeners();
      await t.pump();
      expect(find.text('Tempo nicht verfügbar'), findsOneWidget);
      expect(
        find.text('Fahrzeugtempo verfügbar. Warte auf GPS.'),
        findsOneWidget,
      );
      drive.currentSpeedKmh = 18;
      drive.usingVehicleSpeed = true;
      for (final source in [
        'Android Auto',
        'Android Automotive',
        'USB',
        'can0',
        'can1',
      ]) {
        status = {
          'speedSource': source,
          'speedAge': 100,
          'reverse': true,
          'night': false,
          'lights': 13,
          if (source.startsWith('can') || source == 'USB') 'can': source,
        };
        await t.pump(const Duration(milliseconds: 500));
        await t.pumpAndSettle();
        expect(find.text('18 km/h · Fahrzeug'), findsOneWidget);
        final label = source.startsWith('can') ? 'SocketCAN · $source' : source;
        expect(find.text('$label · vor 100 ms'), findsOneWidget);
        expect(find.text('Eingelegt'), findsOneWidget);
        expect(find.text('Hell'), findsOneWidget);
        expect(
          find.text('Blinker links · Bremslicht · Abblendlicht'),
          findsOneWidget,
        );
      }
      final beforePause = reads;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 2));
      expect(reads, beforePause);
      drive.usingVehicleSpeed = false;
      status = null;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('18 km/h · GPS'), findsOneWidget);
      expect(find.text('Keine Fahrzeugdaten verfügbar.'), findsOneWidget);
      expect(find.text('Eingelegt'), findsNothing);
      await t.tap(tile);
      await t.pumpAndSettle();
      final closed = reads;
      await t.pump(const Duration(seconds: 2));
      expect(reads, closed);
      d.example();
      await t.pump();
      await t.tap(tile);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      expect(reads, closed);
      expect(
        find.text('Das Beispiel verwendet keine Fahrzeugdaten.'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'approximate permission offers settings without starting a trip',
    (tester) async {
      gps.precision = LocationAccuracyStatus.reduced;
      await d.startGps();
      expect(d.needsSettings, true);
      expect(d.location, contains('Genauen Standort'));
      expect(await d.startTrip(), false);
      expect(d.tripActive, false);
      expect(gps.interval, isNull);
      gps.precision = LocationAccuracyStatus.precise;
      await d.startGps();
      expect(d.needsSettings, false);
      expect(gps.interval, isNotNull);
    },
  );
  testWidgets(
    'a late native startup cannot enable media after switching to demo',
    (tester) async {
      final reply = Completer<bool>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'startTrip') return reply.future;
        return null;
      });
      final pending = d.startTrip();
      await tester.pump();
      expect(calls, ['startTrip']);
      d.example();
      reply.complete(true);
      expect(await pending, false);
      await tester.pump(const Duration(seconds: 1));
      expect(calls, contains('stopTrip'));
      expect(calls, isNot(contains('panel')));
      expect(d.tripActive, false);
      expect(d.demo, true);
    },
  );

  testWidgets('a slower GPS request preserves the running trip and panel', (
    tester,
  ) async {
    expect(await d.startTrip(), isTrue);
    await tester.pump();
    expect(gps.interval, const Duration(milliseconds: 250));
    d.setPerformanceMode(false);
    await tester.pump();
    expect(gps.stream.hasListener, isTrue);
    expect(gps.interval, const Duration(milliseconds: 500));
    expect(d.tripActive, isTrue);
    await tester.pump(const Duration(milliseconds: 500));
    expect(updates, hasLength(2));
    d.setPerformanceMode(true);
    await tester.pump();
    expect(gps.interval, const Duration(milliseconds: 250));
    expect(d.tripActive, isTrue);
    d.stopTrip(native: true);
  });

  testWidgets(
    '500 ms heartbeat survives a hidden activity and stops with the trip',
    (tester) async {
      await tester.pump(const Duration(seconds: 1));
      expect(updates, isEmpty);
      expect(await d.startTrip(), isTrue);
      await tester.pump();
      expect(updates, hasLength(1));
      expect(gps.interval, const Duration(milliseconds: 250));
      d.active(false);
      await tester.pump(const Duration(milliseconds: 499));
      expect(updates, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(updates, hasLength(2));
      await tester.pump(const Duration(milliseconds: 500));
      expect(updates, hasLength(3));
      expect(gps.stream.hasListener, isTrue, reason: d.location);
      d.stopTrip(native: true);
      await tester.pump(const Duration(seconds: 1));
      expect(gps.stream.hasListener, isFalse);
      expect(updates, hasLength(3));
      expect(d.tripActive, isFalse);
    },
  );
  testWidgets('camera fields require consent and a fresh GPS fix', (
    tester,
  ) async {
    await d.startTrip();
    await tester.pump();
    expect(gps.stream.hasListener, isTrue, reason: d.location);
    await tester.pump();
    const position = LatLng(53.54435, 10.01925);
    gps.stream.add(
      Position(
        longitude: position.longitude,
        latitude: position.latitude,
        timestamp: d.now,
        accuracy: 4,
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
    await tester.pump();
    final warning = CameraHit(
      Camera(position, 'Fest · 50 km/h', street: 'Testweg', direction: 135),
      207.8,
    );
    d.warning = warning;
    expect(d.panel, isEmpty);
    d.setWarnings(true, mode: CameraMode.direct);
    await tester.pump();
    d.warning = warning;
    await tester.pump(const Duration(milliseconds: 500));
    expect(updates.last, {
      'metres': 208,
      'street': 'Testweg',
      'direction': 135.0,
    });
    d.now = d.now.add(const Duration(milliseconds: 2201));
    await tester.pump(const Duration(milliseconds: 500));
    expect(updates.last, isEmpty);
    d.setWarnings(false);
    expect(d.panel, isEmpty);
    d.stopTrip();
    await tester.pump();
  });
  test('the built-in simulated drive cannot be sent to a head unit', () async {
    d.demo = true;
    expect(await d.startTrip(), isFalse);
    expect(d.panel, isEmpty);
    expect(updates, isEmpty);
  });
}
