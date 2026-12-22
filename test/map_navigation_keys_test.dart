import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

class _Drive extends Drive {
  _Drive() : super(places: PlaceLibrary.memory()) {
    here = const LatLng(53.55, 10.02);
    kmh = 38;
    accuracy = 4;
    heading = 75;
  }

  @override
  bool get located => here != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const follow = LogicalKeyboardKey.navigateIn;
  const north = LogicalKeyboardKey.navigateOut;
  // Head units choose their own scan codes. Only Android's logical key matters.
  const scan = PhysicalKeyboardKey.f9;
  late _Drive drive;
  late MethodChannel channel;
  final cameras = <List>[];

  setUp(() {
    drive = _Drive();
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'resize') {
        final data = call.arguments as Map;
        return {'width': data['width'], 'height': data['height']};
      }
      if (call.method != 'create') return null;
      final data = call.arguments as Map;
      channel = MethodChannel("priocar/road/${data['id']}");
      messenger.setMockMethodCallHandler(channel, (event) async {
        if (event.method == 'render') {
          final camera = (event.arguments as Map)['camera'];
          if (camera is List) cameras.add(camera);
        }
        return null;
      });
      return data['hybrid'] == true ? null : 1;
    });
  });
  tearDown(() {
    drive.dispose();
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    cameras.clear();
  });

  Future<void> signal(WidgetTester t, String event) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(event)),
      (_) {},
    );
    await t.pump();
  }

  Future<void> start(
    WidgetTester t, {
    Place? pending,
    bool ready = true,
    bool input = false,
  }) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: Scaffold(
          body: Column(
            children: [
              if (input) const TextField(),
              Expanded(child: RoadMap(drive, (_) {}, pending: pending)),
            ],
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    if (ready) await signal(t, 'loaded');
    cameras.clear();
  }

  Future<bool> press(WidgetTester t, LogicalKeyboardKey key) async {
    final handled = await t.sendKeyDownEvent(
      key,
      platform: 'android',
      physicalKey: scan,
    );
    await t.sendKeyUpEvent(key, platform: 'android', physicalKey: scan);
    await t.pump();
    return handled;
  }

  testWidgets(
    'dedicated keys leave explore mode and select an explicit orientation',
    (t) async {
      await start(t);
      await signal(t, 'gesture');
      expect(find.byIcon(Icons.my_location), findsOneWidget);
      expect(await press(t, north), isTrue);
      expect(find.byIcon(Icons.navigation_rounded), findsOneWidget);
      expect(cameras.single.take(2), [53.55, 10.02]);
      expect(cameras.single.skip(3).take(3), [0.0, 0.0, false]);
      await press(t, north);
      expect(cameras.last[5], isFalse);
      await signal(t, 'gesture');
      expect(await press(t, follow), isTrue);
      expect(cameras.last[3], 75.0);
      expect(cameras.last[5], isTrue);
      expect(cameras, hasLength(3));
      await t.pumpWidget(const SizedBox.shrink());
      expect(await press(t, north), isFalse);
    },
  );

  testWidgets('no repeats, media interception or fallback key bindings', (
    t,
  ) async {
    await start(t);
    await t.sendKeyDownEvent(follow, platform: 'android', physicalKey: scan);
    await t.sendKeyRepeatEvent(follow, platform: 'android', physicalKey: scan);
    await t.sendKeyUpEvent(follow, platform: 'android', physicalKey: scan);
    for (final key in [
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.mediaTrackNext,
      LogicalKeyboardKey.navigateNext,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.goBack,
    ]) {
      await press(t, key);
    }
    expect(cameras, hasLength(1));
  });

  testWidgets('dialogs, settings routes and text entry keep control of keys', (
    t,
  ) async {
    await start(t, input: true);
    final context = t.element(find.byType(RoadMap));
    showMapCredits(context);
    await t.pumpAndSettle();
    await press(t, north);
    Navigator.of(context).pop();
    await t.pumpAndSettle();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Einstellungen')),
      ),
    );
    await t.pumpAndSettle();
    await press(t, follow);
    Navigator.of(context).pop();
    await t.pumpAndSettle();
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    await press(t, north);
    expect(cameras, isEmpty);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect(await press(t, north), isTrue);
  });

  testWidgets('wait for map and fix, ignore background and map failures', (
    t,
  ) async {
    await start(t, ready: false);
    expect(await press(t, follow), isFalse);
    await signal(t, 'loaded');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(await press(t, north), isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final point = drive.here;
    drive.here = null;
    expect(await press(t, north), isFalse);
    drive.here = point;
    await signal(t, 'failed');
    expect(await press(t, follow), isFalse);
    expect(cameras, isEmpty);
  });

  testWidgets('destination preview remains on its pin', (t) async {
    await start(t, pending: Place('Ziel', const LatLng(53.59, 10.13)));
    expect(await press(t, follow), isFalse);
    expect(await press(t, north), isFalse);
    expect(cameras, isEmpty);
  });
}
