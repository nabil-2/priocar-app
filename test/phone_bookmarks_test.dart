import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/main.dart' show PrioCar;

class _Routes extends RouteService {
  int requests = 0;

  @override
  Future<DriveRoute> directions(LatLng here, LatLng destination) async {
    requests++;
    return DriveRoute.fromGuidance(
      Float64List.fromList([
        here.latitude,
        here.longitude,
        destination.latitude,
        destination.longitude,
      ]),
    )!;
  }
}

class _Drive extends Drive {
  _Drive(_Routes routes)
    : super(services: routes, places: PlaceLibrary.memory());

  @override
  bool get located => here != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const shares = MethodChannel('priocar/maps_share');
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  const device = MethodChannel('priocar/device');
  const target = Place('Hauptbahnhof', LatLng(53.55, 10.01));
  const link = 'geo:0,0?q=53.55,10.01(Hauptbahnhof)';
  late _Routes routes;
  late _Drive drive;
  late MethodChannel road;
  late MethodChannel guide;
  final channels = <MethodChannel>[];
  late bool accepted;
  late int launches;

  setUp(() {
    routes = _Routes();
    accepted = true;
    launches = 0;
    messenger.setMockMethodCallHandler(shares, (_) async => null);
    messenger.setMockMethodCallHandler(device, (_) async => null);
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      launches++;
      return accepted;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'resize') {
        final data = call.arguments as Map;
        return {'width': data['width'], 'height': data['height']};
      }
      if (call.method != 'create') return null;
      final data = call.arguments as Map;
      if (data['viewType'] == 'priocar/guidance') {
        guide = MethodChannel("priocar/guide/${data['id']}");
        channels.add(guide);
        messenger.setMockMethodCallHandler(
          guide,
          (call) async => call.method == 'start' ? true : null,
        );
      } else {
        road = MethodChannel("priocar/road/${data['id']}");
        channels.add(road);
        messenger.setMockMethodCallHandler(road, (_) async => null);
      }
      return data['hybrid'] == true ? null : 1;
    });
  });

  tearDown(() {
    drive.dispose();
    for (final channel in [
      shares,
      device,
      launcher,
      SystemChannels.platform_views,
      ...channels,
    ]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    channels.clear();
  });

  Future<void> post(MethodChannel channel, String event, [Object? data]) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(event, data)),
        (_) {},
      );

  Future<void> share(WidgetTester tester, [String text = link]) async {
    await messenger.handlePlatformMessage(
      shares.name,
      shares.codec.encodeSuccessEnvelope(text),
      (_) {},
    );
    await tester.pumpAndSettle();
  }

  Future<void> show(
    WidgetTester tester, {
    bool gps = true,
    bool demo = false,
    bool google = false,
  }) async {
    drive = _Drive(routes)
      ..here = gps ? hamburg : null
      ..demo = demo
      ..googleEnabled = google;
    await tester.pumpWidget(PrioCar(drive));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final action = find.text(label);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('a pin and a shared place can be saved before GPS or routing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(520, 265);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await show(tester, gps: false);
    await post(road, 'choose', [53.56, 10.02]);
    await tester.pumpAndSettle();
    for (final name in ['Kartenpunkt', 'Hauptbahnhof']) {
      if (name == 'Hauptbahnhof') {
        tester.view.physicalSize = const Size(280, 420);
        await share(tester);
      }
      expect(find.text(name), findsWidgets);
      final save = find.byTooltip('Ort speichern');
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Plan $name');
      await tap(tester, 'Speichern');
      expect(find.byTooltip('Gespeicherten Ort bearbeiten'), findsOneWidget);
      expect(find.text('Plan $name'), findsWidgets);
      expect(find.text(name), findsWidgets);
    }
    expect(
      drive.places.saved.map((p) => p.label),
      unorderedEquals(['Plan Kartenpunkt', 'Plan Hauptbahnhof']),
    );
    expect(drive.places.recent, isEmpty);
    expect(drive.route, isNull);
    expect(routes.requests, 0);
    expect(launches, 0);
    await close(tester);
  });

  testWidgets('only a successful Maps launch counts, once per trip', (
    tester,
  ) async {
    await show(tester);
    await share(tester);
    accepted = false;
    await tap(tester, 'In Google Maps starten');
    expect(drive.places.recent, isEmpty);
    expect(find.textContaining('konnte nicht geöffnet'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    accepted = true;
    await tap(tester, 'In Google Maps starten');
    await tap(tester, 'In Google Maps starten');
    expect(launches, 3);
    expect(drive.places.find(target)?.visits, 1);
    await tap(tester, 'Route starten');
    expect(routes.requests, 1);
    expect(drive.places.find(target)?.visits, 1);
    expect(find.byTooltip('Ort speichern').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Routenoptionen'));
    await tester.pumpAndSettle();
    await tap(tester, 'In Google Maps starten');
    expect(launches, 4);
    expect(drive.places.find(target)?.visits, 1);
    await tester.tap(find.byTooltip('Route beenden'));
    await tester.pumpAndSettle();
    await share(tester);
    await tap(tester, 'In Google Maps starten');
    expect(drive.places.find(target)?.visits, 2);
    await close(tester);
  });

  testWidgets('a demo never adds a destination to recent places', (
    tester,
  ) async {
    await show(tester, demo: true);
    await share(tester);
    await tap(tester, 'In Google Maps starten');
    await tap(tester, 'Beispielroute starten');
    expect(launches, 1);
    expect(routes.requests, 1);
    expect(drive.places.recent, isEmpty);
    await close(tester);
  });

  for (final (began, handoff) in [
    (false, false),
    (false, true),
    (true, false),
    (true, true),
  ]) {
    testWidgets(
      'SDK fallback counts once (started $began, external Maps $handoff)',
      (tester) async {
        await show(tester, google: true);
        await share(tester);
        final start = find.text('Google-Navigation starten');
        await tester.ensureVisible(start);
        await tester.tap(start);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(drive.places.recent, isEmpty);
        if (began) {
          await post(guide, 'guiding');
          await post(guide, 'guiding');
        }
        await post(guide, 'ended', 'quota');
        await tester.pumpAndSettle();
        expect(drive.places.find(target)?.visits, began ? 1 : null);
        if (handoff) {
          await tap(tester, 'In Google Maps starten');
          expect(launches, 1);
          expect(drive.places.find(target)?.visits, 1);
        }
        await tap(tester, 'Standardroute berechnen');
        expect(routes.requests, 1);
        expect(drive.destination?.point, target.point);
        expect(drive.places.find(target)?.visits, 1);
        await close(tester);
      },
    );
  }
}
