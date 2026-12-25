import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/google_guidance.dart';
import 'package:priobike/drive/google_messages.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const guide = MethodChannel('priocar/guide/1');
  const config = MethodChannel('priocar/google');
  const device = MethodChannel('priocar/device');
  const destination = Place('Willy-Brandt-Straße', hamburg);
  final events = <String>[];
  final outgoing = <MethodCall>[];
  late GoogleSession session;

  Future<void> native(String event, [Object? arg]) async {
    await messenger.handlePlatformMessage(
      guide.name,
      guide.codec.encodeMethodCall(MethodCall(event, arg)),
      (_) {},
    );
  }

  setUp(() {
    events.clear();
    outgoing.clear();
    messenger.setMockMethodCallHandler(device, (_) async => null);
    messenger.setMockMethodCallHandler(guide, (call) async {
      outgoing.add(call);
      return call.method == 'start' ? true : null;
    });
    session = GoogleSession(guide, () => events.add('guiding'), events.add);
  });

  tearDown(() async {
    await session.close();
    for (final channel in [guide, config, device]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test(
    'guidance captures just the first departure time without another request',
    () async {
      await session.start(destination);
      await native('guiding', 1680);
      await native('guiding', 1490);
      expect(session.departureSeconds, 1680);
      expect(outgoing.map((c) => c.method), ['start']);
    },
  );

  test(
    'traffic switches in place without requesting another Google route',
    () async {
      await session.start(destination, terrain: true, traffic: true);
      await native('guiding');
      await session.traffic(false);
      await session.traffic(true);
      await native('ended', 'closed');
      await session.traffic(false);
      expect(outgoing.first.arguments, containsPair('traffic', true));
      expect(outgoing.first.arguments, containsPair('terrain', true));
      expect(outgoing.map((c) => c.method), ['start', 'traffic', 'traffic']);
      expect(outgoing.skip(1).map((c) => c.arguments), [false, true]);
    },
  );

  test(
    'layer changes before and during guidance never submit a new destination',
    () async {
      await session.layers(BaseMap.terrain, false);
      await session.start(destination);
      await session.layers(BaseMap.satellite, false);
      await native('guiding');
      await session.layers(BaseMap.terrain, true);
      await native('ended', 'closed');
      await session.layers(BaseMap.standard, true);
      expect(outgoing.map((c) => c.method), ['start', 'layers', 'layers']);
      expect(outgoing[1].arguments, {
        'satellite': true,
        'terrain': false,
        'buildings3d': false,
      });
      expect(outgoing[2].arguments, {
        'satellite': false,
        'terrain': true,
        'buildings3d': true,
      });
    },
  );

  test('a personal nickname is not passed to the navigation SDK', () async {
    final library = PlaceLibrary.memory();
    await library.save(destination, label: 'Mein Treffpunkt');
    final selected = library.saved.single.place;
    await library.unsave(selected);
    await session.start(selected);
    expect(outgoing.single.arguments['title'], destination.name);
    await library.record(selected);
    expect(library.recent.single.place.name, destination.name);
  });

  test(
    'one route request per session and no credential in route updates',
    () async {
      await session.start(destination);
      await native('guiding');
      await native('guiding');
      await session.start(destination);
      await session.pins(null);
      await session.pins([]);
      await session.pins([]);
      expect(outgoing.first.arguments, {
        'lat': hamburg.latitude,
        'lon': hamburg.longitude,
        'title': destination.name,
      });
      expect(events, ['guiding']);
      await session.close();
      await session.close();
      await session.pins([]);
      await native('guiding');
      expect(events, ['guiding']);
      expect(outgoing.map((c) => c.method), ['start', 'pins', 'pins', 'stop']);
    },
  );

  test(
    'turn matching follows the native path and drops it on reroute',
    () async {
      final received = <DriveRoute?>[];
      session = GoogleSession(
        guide,
        () {},
        events.add,
        onPath: (data) {
          received.add(DriveRoute.fromGuidance(data));
        },
      );
      final coords = Float64List.fromList([
        53.55,
        10,
        53.55,
        10,
        53.55,
        10.002,
        53.551,
        10.002,
      ]);
      await session.start(destination);
      await native('path', coords);
      expect(received.single?.points, hasLength(3));
      expect(received.single?.points.last.longitude, 10.002);
      await native('path');
      expect(received.last, isNull);
      await native('ended', 'closed');
      await native('path', coords);
      expect(received, hasLength(2));
      expect(DriveRoute.fromGuidance(Float64List(3)), isNull);
      expect(
        DriveRoute.fromGuidance(Float64List.fromList([0, 1, 100, 2])),
        isNull,
      );
      expect(
        DriveRoute.fromGuidance(Float64List.fromList([0, 1, double.nan, 2])),
        isNull,
      );
      expect(DriveRoute.fromGuidance(Float64List(4)), isNull);
      expect(outgoing.map((c) => c.method), ['start']);
    },
  );

  test('native arrival ends guidance and ignores late callbacks', () async {
    await session.start(destination);
    await native('guiding');
    await native('ended', 'arrived');
    await native('guiding');
    await native('ended', 'network');
    await session.close();
    expect(events, ['guiding', 'arrived']);
    expect(outgoing.length, 1);
  });

  test('SDK errors offer a way out without an automatic route retry', () async {
    await session.start(destination);
    await native('ended', 'quota');
    await session.start(destination);
    expect(events, ['quota']);
    expect(googleMessage(events.single), contains('Kontingent'));
    expect(outgoing.length, 1);
  });

  test('channel errors do not display platform details', () async {
    messenger.setMockMethodCallHandler(
      guide,
      (_) async => throw PlatformException(
        code: 'internal',
        message: 'sensitive detail',
      ),
    );
    await session.start(destination);
    expect(events, ['unavailable']);
    expect(googleMessage('sensitive detail'), isNot(contains('sensitive')));
  });

  test('a cancelled request cannot update the next session', () async {
    final called = Completer<bool>();
    messenger.setMockMethodCallHandler(guide, (call) async {
      if (call.method == 'start') return called.future;
      return null;
    });
    final result = session.start(destination);
    await session.close();
    called.complete(false);
    await result;
    expect(events, isEmpty);
  });

  test(
    'the local map and routing stay paired during demos and local routes',
    () async {
      final d = Drive();
      addTearDown(d.dispose);
      final calls = <String>[];
      messenger.setMockMethodCallHandler(config, (call) async {
        calls.add(call.method);
        return {'saved': true, 'enabled': call.method == 'status'};
      });
      expect(d.googleMap, isFalse);
      await d.configureGoogle('status');
      expect(d.useGoogleRoute, isTrue);
      d.demo = true;
      expect(d.googleMap, isFalse);
      expect(d.useGoogleRoute, isFalse);
      d.demo = false;
      d.destination = destination;
      expect(d.googleMap, isFalse);
      await d.configureGoogle('delete');
      expect(calls, ['status']);
      d.destination = null;
      await d.configureGoogle('disable');
      expect(d.googleSaved, isTrue);
      expect(d.googleMap, isFalse);
    },
  );

  testWidgets(
    'one SDK view survives rebuilds and a failed route offers explicit local fallback',
    (tester) async {
      final drive = Drive(places: PlaceLibrary.memory())..googleEnabled = true;
      final calls = <String>[];
      final platform = SystemChannels.platform_views;
      MethodChannel? sdk;
      messenger.setMockMethodCallHandler(platform, (call) async {
        if (call.method != 'create') return null;
        final data = call.arguments as Map;
        expect(data['viewType'], 'priocar/guidance');
        expect(data['hybrid'], isTrue);
        sdk = MethodChannel("priocar/guide/${data['id']}");
        messenger.setMockMethodCallHandler(sdk!, (incoming) async {
          calls.add(incoming.method);
          return incoming.method == 'start' ? true : null;
        });
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(platform, null);
        if (sdk != null) messenger.setMockMethodCallHandler(sdk!, null);
        drive.dispose();
      });
      Future<void> post(String event, [String? arg]) async {
        await messenger.handlePlatformMessage(
          sdk!.name,
          sdk!.codec.encodeMethodCall(MethodCall(event, arg)),
          (_) {},
        );
        await tester.pump();
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: GoogleGuidance(drive, destination),
        ),
      );
      await tester.pump();
      expect(calls.where((e) => e == 'start'), hasLength(1));
      expect(drive.places.recent, isEmpty);
      expect(find.text('Google berechnet die Route …'), findsOneWidget);
      await post('guiding');
      await post('guiding');
      expect(drive.places.find(destination)?.visits, 1);
      expect(find.text(destination.name), findsNothing);
      expect(find.text('Google berechnet die Route …'), findsNothing);
      expect(find.byTooltip('Navigation beenden'), findsOneWidget);
      await tester.tap(find.byTooltip('Kartenebenen'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Satellit'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('3D-Gebäude'));
      await tester.pumpAndSettle();
      expect(drive.satellite, isTrue);
      expect(drive.buildings3d, isFalse);
      expect(calls.where((e) => e == 'layers'), hasLength(2));
      await tester.tap(find.byTooltip('Kartenebenen'));
      await tester.pumpAndSettle();
      drive.setLive(false);
      await tester.pump();
      expect(calls.where((e) => e == 'start'), hasLength(1));
      await post('ended', 'quota');
      expect(drive.places.find(destination)?.visits, 1);
      expect(find.text('Standardroute berechnen'), findsOneWidget);
      expect(find.text('In Google Maps starten'), findsOneWidget);
      expect(find.textContaining('Kontingent'), findsOneWidget);
      expect(drive.route, isNull);
      expect(calls.where((e) => e == 'start'), hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
