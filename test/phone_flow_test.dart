import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/trip_page.dart';
import 'package:priobike/main.dart' show PrioCar;

class _Routes extends RouteService {
  final response = Completer<DriveRoute>();
  int requests = 0;
  @override
  Future<DriveRoute> directions(
    LatLng from,
    LatLng to, {
    bool Function()? active,
  }) {
    requests++;
    return response.future;
  }
}

class _TripGps extends GeolocatorPlatform {
  final positions = StreamController<Position>();
  int appSettings = 0;
  @override
  Future<bool> openAppSettings() async {
    appSettings++;
    return true;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shares = EventChannel('priocar/maps_share');
  const device = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Drive drive;
  late _Routes routes;
  Future<void> share(String text) => messenger.handlePlatformMessage(
    shares.name,
    shares.codec.encodeSuccessEnvelope(text),
    (_) {},
  );
  final previews = <Map>[];
  final renders = <Map>[];
  final channels = <MethodChannel>[];

  setUp(() {
    routes = _Routes();
    drive = Drive(services: routes);
    previews.clear();
    channels.clear();
    renders.clear();
    messenger.setMockMethodCallHandler(
      const MethodChannel('priocar/maps_share'),
      (call) async => null,
    );
    messenger.setMockMethodCallHandler(device, (call) async {
      if (call.method == 'preview') previews.add(call.arguments as Map);
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'create') {
        final data = call.arguments as Map;
        final road = MethodChannel("priocar/road/${data['id']}");
        channels.add(road);
        messenger.setMockMethodCallHandler(road, (call) async {
          if (call.method == 'render') renders.add(call.arguments as Map);
          if (call.method == 'orient') return true;
          return null;
        });
        return 1;
      }
      if (call.method == 'resize') {
        final data = call.arguments as Map;
        return {'width': data['width'], 'height': data['height']};
      }
      return null;
    });
  });
  tearDown(() {
    drive.dispose();
    for (final channel in [
      ...channels,
      device,
      SystemChannels.platform_views,
    ]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('priocar/maps_share'),
      null,
    );
  });

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(PrioCar(drive));
    await tester.pumpAndSettle();
    expect(renders, isNotEmpty);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets(
    'phone notification works independently of media and recovers after permission changes',
    (tester) async {
      final old = GeolocatorPlatform.instance;
      final gps = _TripGps();
      GeolocatorPlatform.instance = gps;
      addTearDown(() {
        GeolocatorPlatform.instance = old;
        gps.positions.close();
      });
      bool allowed = false;
      int checks = 0, opened = 0;
      final play = <bool>[];
      messenger.setMockMethodCallHandler(device, (call) async {
        switch (call.method) {
          case 'startTrip':
            return true;
          case 'tripNotificationsEnabled':
            checks++;
            return allowed;
          case 'openTripNotifications':
            opened++;
            return opened == 1;
          case 'playPanel':
            play.add(call.arguments as bool);
            return true;
          default:
            return null;
        }
      });
      await tester.pumpWidget(MaterialApp(home: TripPage(drive)));
      await tester.pumpAndSettle();
      final link = find.text('In Android freigeben');
      expect(link, findsNothing);
      expect(checks, 0);
      expect(find.textContaining('ohne Auto'), findsOneWidget);
      expect(
        find.textContaining('Ampel und Blitzer als Kurztext'),
        findsOneWidget,
      );
      expect(find.textContaining('Live-Grafik'), findsOneWidget);
      expect(find.textContaining('Sperrbildschirm'), findsOneWidget);
      await tester.tap(find.text('Fahrtanzeige starten'));
      await tester.pumpAndSettle();
      expect(drive.tripActive, isTrue);
      expect(play, isEmpty);
      expect(link, findsOneWidget);
      expect(opened, 0);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(opened, 1);
      expect(gps.appSettings, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      allowed = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(link, findsNothing);
      // Permission prompts do not always leave and resume the activity.
      allowed = false;
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(link, findsOneWidget);
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(gps.appSettings, 1);
      allowed = true;
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(link, findsNothing);
      for (final button in ['Medienkarte starten', 'Pause']) {
        final action = find.text(button);
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
      }
      expect(play, [true, false]);
      expect(drive.tripActive, isTrue);
      final stop = find.text('Fahrtanzeige beenden');
      await tester.scrollUntilVisible(stop, -120);
      await tester.pumpAndSettle();
      await tester.tap(stop);
      await tester.pumpAndSettle();
      expect(drive.tripActive, isFalse);
      final count = checks;
      await tester.pump(const Duration(seconds: 5));
      expect(checks, count);
      await close(tester);
    },
  );

  testWidgets(
    'a replacement share or discard cancels the submitted route on the phone',
    (tester) async {
      drive.example();
      await start(tester);
      await share('geo:0,0?q=53.55,10.01(Hauptbahnhof)');
      await tester.pumpAndSettle();
      final begin = find.text('Beispielroute starten');
      await tester.ensureVisible(begin);
      await tester.tap(begin);
      await tester.pump();
      expect(drive.working, true);
      await share('geo:0,0?q=53.54,10.02(Berliner Tor)');
      await tester.pumpAndSettle();
      expect(drive.working, false);
      expect(find.text('Berliner Tor'), findsWidgets);
      await tester.ensureVisible(begin);
      await tester.tap(begin);
      await tester.pump();
      expect(routes.requests, 2);
      await tester.tap(find.byTooltip('Verwerfen'));
      routes.response.complete(
        DriveRoute.fromOsrm({
          'code': 'Ok',
          'routes': [
            {
              'geometry': {
                'coordinates': [
                  [9.9873799, 53.5475256],
                  [10.01, 53.55],
                ],
              },
            },
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(drive.destination, isNull);
      expect(drive.route, isNull);
      expect(drive.working, false);
      await close(tester);
    },
  );

  testWidgets(
    'address share needs confirmation, invalid share keeps the preview',
    (tester) async {
      await start(tester);
      await share('https://www.google.com/maps/place/Hamburg+Hbf');
      await tester.pumpAndSettle();
      expect(find.text('Ziel wählen'), findsOneWidget);
      expect(find.text('Hamburg Hbf'), findsOneWidget);
      await share('geo:0,0?q=53.55,10.01(Hauptbahnhof)');
      await tester.pumpAndSettle();
      await share('not a destination');
      await tester.pumpAndSettle();
      expect(find.textContaining('Kein eindeutiges Ziel'), findsOneWidget);
      expect(find.text('Hauptbahnhof'), findsWidgets);
      expect(routes.requests, 0);
      await close(tester);
    },
  );

  testWidgets('choose a planning origin before granting location access', (
    tester,
  ) async {
    await start(tester);
    expect(drive.located, isFalse);
    await tester.tap(find.byTooltip('Route planen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Startpunkt wählen'));
    await tester.pumpAndSettle();
    expect(find.text('Aktueller Standort'), findsOneWidget);
    expect(find.byTooltip('Auf Karte wählen'), findsOneWidget);
    expect(drive.here, isNull);
    expect(routes.requests, 0);
    await close(tester);
  });

  testWidgets(
    'the planner in the search bar retains a selected destination without GPS',
    (t) async {
      await start(t);
      await share('geo:0,0?q=53.55,10.01(Hauptbahnhof)');
      await t.pumpAndSettle();
      expect(drive.located, isFalse);
      await t.tap(find.byTooltip('Route planen'));
      await t.pumpAndSettle();
      expect(find.text('Hauptbahnhof'), findsOneWidget);
      expect(find.byTooltip('Startpunkt wählen'), findsOneWidget);
      expect(find.text('Standort verwenden'), findsOneWidget);
      expect(find.text('Route ansehen'), findsOneWidget);
      expect(routes.requests, 0);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Hauptbahnhof'), findsWidgets);
      expect(routes.requests, 0);
      await close(t);
    },
  );

  testWidgets('compact screen supports map controls, retry and trip preview', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(515, 294));
    tester.platformDispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      return tester.binding.setSurfaceSize(null);
    });
    await start(tester);
    // No fix yet. The initial map is flat even before tiles finish loading.
    expect(find.text('3D'), findsOneWidget);
    await tester.tap(find.byTooltip('Karte in 3D neigen'));
    await tester.pumpAndSettle();
    expect(find.text('2D'), findsOneWidget);
    await tester.tap(find.byTooltip('Karte von oben'));
    await tester.pumpAndSettle();
    expect(find.text('3D'), findsOneWidget);
    await tester.pump(const Duration(seconds: 19));
    final retry = find.text('Karte neu laden');
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(channels.length, 2);
    await tester.tap(find.byTooltip('Fahrt & Daten'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Android Auto'));
    expect(find.textContaining('Handy-Benachrichtigung'), findsOneWidget);
    await tester.tap(find.text('Android Auto'));
    await tester.pumpAndSettle();
    expect(find.byType(TripPage), findsOneWidget);
    expect(previews.single['signal'], 'red');
    await tester.scrollUntilVisible(
      find.text('Grün'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(
      tester.element(find.text('Grün')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Grün'));
    await tester.pumpAndSettle();
    expect(previews.last['signal'], 'green');
    await tester.pump(const Duration(seconds: 2));
    expect(previews, hasLength(2));
    await close(tester);
  });
}
