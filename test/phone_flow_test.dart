import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/trip_page.dart';
import 'package:priobike/main.dart' show PrioCar;

class _Routes extends RouteService {
  final response = Completer<DriveRoute>();
  int requests = 0;
  @override
  Future<DriveRoute> directions(LatLng from, LatLng to) {
    requests++;
    return response.future;
  }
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
        DriveRoute.fromGuidance(
          Float64List.fromList([53.5475256, 9.9873799, 53.55, 10.01]),
        )!,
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
    await tester.tap(find.byTooltip('Nordansicht'));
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
