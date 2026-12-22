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

  int gpsRequests = 0;
  @override
  Future<void> startGps({bool ask = false}) async {
    if (ask) gpsRequests++;
  }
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
  String? launchedDestination;

  setUp(() {
    routes = _Routes();
    accepted = true;
    launches = 0;
    launchedDestination = null;
    messenger.setMockMethodCallHandler(shares, (_) async => null);
    messenger.setMockMethodCallHandler(device, (_) async => null);
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      launchedDestination = Uri.parse(
        (call.arguments as Map)['url'],
      ).queryParameters['destination'];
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

  testWidgets(
    'destination can fold away without changing the route, saved place or Maps choice',
    (tester) async {
      tester.view.physicalSize = const Size(412, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await show(tester);
      await share(tester);
      final options = find.byTooltip('Optionen für Google Maps');
      await tester.tap(options);
      await tester.pumpAndSettle();
      await tap(tester, 'Fahrtanzeige vor Maps starten');
      final title = find.byTooltip('Mehr Karte anzeigen');
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      final height = tester.getSize(find.byType(AndroidView)).height;
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(AndroidView)).height,
        greaterThan(height + 80),
      );
      expect(find.text('Route starten'), findsNothing);
      expect(find.text('Hauptbahnhof'), findsOneWidget);
      expect(find.byTooltip('Ort speichern'), findsOneWidget);
      expect(find.byTooltip('Verwerfen'), findsOneWidget);
      await tester.tap(find.byTooltip('Zielvorschau öffnen'));
      await tester.pumpAndSettle();
      expect(find.text('Route starten'), findsOneWidget);
      expect(find.text('Mit Fahrtanzeige'), findsOneWidget);
      expect(drive.tripActive, isFalse);
      expect(launches, 0);
      expect(routes.requests, 0);
      await close(tester);
    },
  );

  testWidgets('day and night changes keep the same map, pin and provider', (
    tester,
  ) async {
    final platform = tester.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.light;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    await show(tester);
    await share(tester);
    final original = tester.state(find.byType(AndroidView));
    final modeChanges = <bool>[];
    messenger.setMockMethodCallHandler(road, (call) async {
      if (call.method == 'appearance') modeChanges.add(call.arguments as bool);
      return null;
    });
    for (final mode in [Brightness.dark, Brightness.light]) {
      platform.platformBrightnessTestValue = mode;
      await tester.pumpAndSettle();
      final title = find.text('Hauptbahnhof');
      expect(Theme.of(tester.element(title)).brightness, mode);
      expect(tester.state(find.byType(AndroidView)), same(original));
      expect(find.text('Route starten'), findsOneWidget);
    }
    expect(modeChanges, [true, false]);
    expect(routes.requests, 0);
    expect(launches, 0);
    await close(tester);
  });

  testWidgets(
    'slow map feedback disappears when tiles arrive and does not time out afterwards',
    (tester) async {
      await show(tester);
      final loading = find.text('Karte wird geladen …');
      expect(loading, findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(loading, findsOneWidget);
      await post(road, 'loaded');
      await tester.pumpAndSettle();
      expect(loading, findsNothing);
      await tester.pump(const Duration(seconds: 20));
      expect(find.text('Karte neu laden'), findsNothing);
      expect(find.byTooltip('Zentrieren'), findsOneWidget);
      await close(tester);
    },
  );

  testWidgets('Maps options and consent stay in view on a short panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(540, 330);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester);
    await share(tester);
    final options = find.byTooltip('Optionen für Google Maps');
    await tester.ensureVisible(options);
    await tester.tap(options);
    await tester.pumpAndSettle();
    final check = find.text('Fahrtanzeige vor Maps starten');
    expect(check.hitTestable(), findsOneWidget);
    await tester.tap(check);
    await tester.pumpAndSettle();
    final privacy = find.textContaining('Sperrbildschirm');
    expect(privacy.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(privacy).dy, lessThanOrEqualTo(330));
    await tester.ensureVisible(options);
    await tester.tap(options);
    await tester.pumpAndSettle();
    expect(find.text('Mit Fahrtanzeige'), findsOneWidget);
    expect(drive.tripActive, isFalse);
    expect(launches, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Ziel suchen'), findsOneWidget);
    await share(tester);
    expect(find.text('Mit Fahrtanzeige'), findsNothing);
    expect(check, findsNothing);
    expect(routes.requests, 0);
    await close(tester);
  });

  testWidgets('invalid Maps link leaves the current search selectable', (
    tester,
  ) async {
    await show(tester);
    await drive.places.save(target, tag: PlaceTag.home);
    await tap(tester, 'Ziel suchen');
    await share(tester, 'not a destination');
    await tap(tester, 'Zuhause');
    expect(find.text('Route starten'), findsOneWidget);
    expect(routes.requests, 0);
    await close(tester);
  });

  testWidgets('exit simulation checks GPS again despite old permission flags', (
    tester,
  ) async {
    await show(tester, demo: true);
    drive.needsService = true;
    drive.needsSettings = true;
    await tap(tester, 'Zum GPS');
    expect(drive.gpsRequests, 1);
    await share(tester);
    await tap(tester, 'Zum GPS');
    expect(drive.gpsRequests, 2);
    await close(tester);
  });

  testWidgets(
    'route actions share a baseline when they fit and stack for large text',
    (tester) async {
      tester.view.physicalSize = const Size(680, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester, demo: true);
      await share(tester);
      final start = find.text('Beispielroute starten');
      final compare = find.text('Routen vergleichen');
      expect(
        tester.getCenter(start).dy,
        closeTo(tester.getCenter(compare).dy, 1),
      );
      expect(
        tester.getRect(start).right,
        lessThan(tester.getRect(compare).left),
      );
      tester.view.physicalSize = const Size(320, 570);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      await tester.pumpAndSettle();
      expect(
        tester.getBottomRight(start).dy,
        lessThan(tester.getTopLeft(compare).dy),
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    },
  );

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

  testWidgets(
    'map entrance can be edited in motion and shares the address history',
    (tester) async {
      await show(tester);
      drive.kmh = 36;
      await share(tester);
      await tester.tap(find.byTooltip('Ort speichern'));
      await tester.pumpAndSettle();
      await tap(tester, 'Einfahrt merken');
      await tap(tester, 'Auf Karte markieren');
      await post(road, 'choose', [53.5509, 10.0103]);
      await tester.pumpAndSettle();
      await tap(tester, 'Punkt übernehmen');
      await tap(tester, 'Als Standard verwenden');
      await tap(tester, 'Speichern');
      final entry = drive.places.saved.single;
      expect(entry.defaultTarget.point, const LatLng(53.5509, 10.0103));
      expect(entry.place.point, target.point);
      expect(drive.places.recent, isEmpty);
      await tap(tester, 'Einfahrt');
      await tap(tester, 'In Google Maps starten');
      expect(launchedDestination, '53.5509,10.0103');
      final address = find.widgetWithText(ChoiceChip, 'Adresse');
      await tester.ensureVisible(address);
      await tester.tap(address);
      await tester.pumpAndSettle();
      await tap(tester, 'In Google Maps starten');
      expect(launchedDestination, '53.55,10.01');
      expect(drive.places.recent.single.visits, 1);
      await tap(tester, 'Einfahrt');
      await drive.places.save(target, clearEntrance: true);
      await tester.pumpAndSettle();
      expect(find.text('Einfahrt'), findsNothing);
      await tap(tester, 'In Google Maps starten');
      expect(launchedDestination, '53.55,10.01');
      await close(tester);
    },
  );

  testWidgets(
    'a moving GPS fix can add an optional arrival without changing the address',
    (tester) async {
      await show(tester);
      drive.kmh = 36;
      await share(tester);
      await tester.tap(find.byTooltip('Ort speichern'));
      await tester.pumpAndSettle();
      await tap(tester, 'Einfahrt merken');
      await tap(tester, 'Aktuellen Standort übernehmen');
      await tap(tester, 'Speichern');
      expect(drive.places.saved.single.defaultTarget.point, target.point);
      expect(drive.places.saved.single.atEntrance.point, hamburg);
      drive.here = const LatLng(53.5315, 9.991);
      await tap(tester, 'Einfahrt');
      await tap(tester, 'Route starten');
      expect(drive.destination?.point, hamburg);
      expect(drive.places.recent.single.original.point, target.point);
      await close(tester);
    },
  );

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
