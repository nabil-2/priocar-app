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

  @override
  String? maneuverToRepeat;

  @override
  bool projecting = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const follow = LogicalKeyboardKey.navigateIn;
  const north = LogicalKeyboardKey.navigateOut;
  const repeat = LogicalKeyboardKey.navigateNext;
  const device = MethodChannel('priocar/device');
  const prompt = 'In 245 Metern links abbiegen.';
  // Head units choose their own scan codes. Only Android's logical key matters.
  const scan = PhysicalKeyboardKey.f9;
  late _Drive drive;
  late MethodChannel channel;
  final cameras = <List>[];
  final orientation = <Map>[];
  bool acceptOrientation = true;
  final spoken = <Object?>[];

  setUp(() {
    drive = _Drive();
    acceptOrientation = true;
    messenger.setMockMethodCallHandler(device, (call) async {
      if (call.method == 'repeatManeuver') spoken.add(call.arguments);
      return null;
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
      channel = MethodChannel("priocar/road/${data['id']}");
      messenger.setMockMethodCallHandler(channel, (event) async {
        if (event.method == 'orient') {
          orientation.add(event.arguments as Map);
          return acceptOrientation;
        }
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
    messenger.setMockMethodCallHandler(device, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    cameras.clear();
    spoken.clear();
    orientation.clear();
  });

  Future<void> signal(WidgetTester t, String event, [Object? value]) async {
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(event, value)),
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
    'tilt from 2D restores the course and remembers the gesture for 3D',
    (t) async {
      await start(t);
      await signal(t, 'zoom', -.75);
      final zoom = cameras.last[2];
      await t.tap(find.text('2D'));
      await t.pump();
      expect(find.text('3D'), findsOneWidget);
      await signal(t, 'tilt', 27.5);
      expect(find.text('2D'), findsOneWidget);
      expect(cameras.last.skip(2).take(4), [zoom, 75.0, 27.5, true]);
      await signal(t, 'tilt', 0);
      expect(find.text('3D'), findsOneWidget);
      expect(cameras.last.skip(2).take(4), [zoom, 0.0, 0.0, false]);
      await t.tap(find.text('3D'));
      await t.pump();
      expect(cameras.last.skip(2).take(4), [zoom, 75.0, 27.5, true]);
      await press(t, north);
      await press(t, follow);
      expect(cameras.last[4], 27.5);
    },
  );

  testWidgets(
    'tilting a panned map updates the mode button without resuming follow',
    (t) async {
      await start(t);
      await signal(t, 'gesture');
      await signal(t, 'tilt', 0.0);
      expect(find.text('3D'), findsOneWidget);
      await signal(t, 'tilt', 42);
      expect(find.text('2D'), findsOneWidget);
      expect(find.byIcon(Icons.my_location), findsOneWidget);
      expect(cameras, isEmpty);
      await t.tap(find.byTooltip('Zentrieren'));
      await t.pump();
      expect(cameras.single.skip(3).take(3), [75.0, 42.0, true]);
    },
  );

  testWidgets('a declined pitch change leaves the visible mode intact', (
    t,
  ) async {
    await start(t);
    await signal(t, 'gesture');
    cameras.clear();
    acceptOrientation = false;
    await t.tap(find.text('2D'));
    await t.pump();
    expect(find.text('2D'), findsOneWidget);
    acceptOrientation = true;
    await t.tap(find.text('2D'));
    await t.pump();
    expect(orientation, [
      {'north': false, 'tilt': 0.0},
      {'north': false, 'tilt': 0.0},
    ]);
    expect(find.text('3D'), findsOneWidget);
    expect(cameras, isEmpty);
  });

  testWidgets(
    'compass and pitch keep a manually rotated map at the explored point',
    (t) async {
      await start(t);
      await t.tap(find.text('2D'));
      await t.pump();
      cameras.clear();
      await signal(t, 'bearing', 73.0);
      await signal(t, 'gesture');
      drive.setBuildings3d(false);
      await t.pump();
      await t.tap(find.byTooltip('Nach Norden ausrichten'));
      await t.pump();
      expect(orientation.single, {'north': true});
      await t.tap(find.text('3D'));
      await t.pump();
      expect(orientation.last, {'north': false, 'tilt': 50.0});
      expect(find.byTooltip('Karte von oben'), findsOneWidget);
      expect(cameras, isEmpty);
      await t.tap(find.byTooltip('Zentrieren'));
      await t.pump();
      expect(cameras.single[4], 50.0);
    },
  );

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
    expect(spoken, isEmpty);
  });

  testWidgets('NAVIGATE_NEXT reads a current phone maneuver once per press', (
    t,
  ) async {
    await start(t);
    expect(await press(t, repeat), isFalse);
    drive.maneuverToRepeat = prompt;
    expect(
      await t.sendKeyDownEvent(repeat, platform: 'android', physicalKey: scan),
      isTrue,
    );
    await t.sendKeyRepeatEvent(repeat, platform: 'android', physicalKey: scan);
    await t.sendKeyUpEvent(repeat, platform: 'android', physicalKey: scan);
    for (final key in [
      LogicalKeyboardKey.mediaTrackNext,
      LogicalKeyboardKey.mediaPlayPause,
      LogicalKeyboardKey.navigatePrevious,
      LogicalKeyboardKey.enter,
    ]) {
      await press(t, key);
    }
    expect(spoken, [prompt]);
    drive.projecting = true;
    expect(await press(t, repeat), isFalse);
    drive.projecting = false;
    drive.maneuverToRepeat = null;
    expect(await press(t, repeat), isFalse);
    expect(spoken, [prompt]);
    expect(cameras, isEmpty);
    drive.maneuverToRepeat = 'Das Ziel liegt in 70 Metern.';
    expect(await press(t, repeat), isTrue);
    expect(spoken, [prompt, 'Das Ziel liegt in 70 Metern.']);
  });

  testWidgets('dialogs, settings routes and text entry keep control of keys', (
    t,
  ) async {
    await start(t, input: true);
    drive.maneuverToRepeat = prompt;
    final context = t.element(find.byType(RoadMap));
    showMapCredits(context);
    await t.pumpAndSettle();
    await press(t, north);
    await press(t, repeat);
    Navigator.of(context).pop();
    await t.pumpAndSettle();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Einstellungen')),
      ),
    );
    await t.pumpAndSettle();
    await press(t, follow);
    await press(t, repeat);
    Navigator.of(context).pop();
    await t.pumpAndSettle();
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    await press(t, north);
    await press(t, repeat);
    expect(spoken, isEmpty);
    expect(cameras, isEmpty);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect(await press(t, north), isTrue);
  });

  testWidgets('wait for map and fix, ignore background and map failures', (
    t,
  ) async {
    await start(t, ready: false);
    drive.maneuverToRepeat = prompt;
    expect(await press(t, repeat), isFalse);
    expect(await press(t, follow), isFalse);
    await signal(t, 'loaded');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(await press(t, repeat), isFalse);
    expect(await press(t, north), isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final point = drive.here;
    drive.here = null;
    expect(await press(t, repeat), isFalse);
    expect(await press(t, north), isFalse);
    drive.here = point;
    await signal(t, 'failed');
    expect(await press(t, repeat), isFalse);
    expect(spoken, isEmpty);
    expect(await press(t, follow), isFalse);
    expect(cameras, isEmpty);
  });

  testWidgets(
    'a landscape cutout and navigation bar move only the picker controls',
    (t) async {
      const size = Size(720, 340);
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.binding.setSurfaceSize(size);
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: size,
              padding: EdgeInsets.fromLTRB(36, 16, 48, 0),
            ),
            child: MapPointPicker(drive, null),
          ),
        ),
      );
      await t.pumpAndSettle();
      await signal(t, 'loaded');
      final pin = find.byKey(const ValueKey('map-selection-pin'));
      expect(t.getSize(find.byType(AndroidView)), size);
      expect(t.getCenter(pin), size.center(Offset.zero));
      for (final finder in [
        find.byType(BackButton),
        find.byTooltip('Nach Norden ausrichten'),
        find.text('3D'),
        find.text('Punkt übernehmen'),
      ]) {
        expect(t.getRect(finder).left, greaterThanOrEqualTo(36));
        expect(t.getRect(finder).right, lessThanOrEqualTo(size.width - 48));
        expect(finder.hitTestable(), findsOneWidget);
      }
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'picker holds its tip at the display centre, ignores long presses and late GPS',
    (t) async {
      addTearDown(() => t.binding.setSurfaceSize(null));
      drive.here = null;
      await t.pumpWidget(
        MaterialApp(theme: driveTheme(), home: MapPointPicker(drive, null)),
      );
      await t.pumpAndSettle();
      await signal(t, 'loaded');
      final pin = find.byKey(const ValueKey('map-selection-pin'));
      for (final size in [const Size(320, 570), const Size(680, 320)]) {
        await t.binding.setSurfaceSize(size);
        await t.pumpAndSettle();
        expect(t.getCenter(pin), size.center(Offset.zero));
        expect(t.getCenter(find.byType(AndroidView)), t.getCenter(pin));
        await signal(t, 'gesture');
        await signal(t, 'tilt', 50);
        await signal(t, 'choose', [53.2, 10.5]);
        drive.here = const LatLng(53.58, 9.91);
        drive.notifyListeners();
        await t.pump();
        expect(t.getCenter(pin), size.center(Offset.zero));
        expect(find.text('Punkt übernehmen').hitTestable(), findsOneWidget);
        expect(cameras, hasLength(1));
        expect(t.takeException(), isNull);
      }
      messenger.setMockMethodCallHandler(channel, (_) async => [91.0, 10.0]);
      await t.tap(find.text('Punkt übernehmen'));
      await t.pumpAndSettle();
      expect(find.textContaining('Karte kurz anhalten'), findsOneWidget);
      expect(pin, findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a picker without a seed or GPS can tilt on the first tap', (
    t,
  ) async {
    drive.here = null;
    await t.pumpWidget(
      MaterialApp(theme: driveTheme(), home: MapPointPicker(drive, null)),
    );
    await t.pumpAndSettle();
    await signal(t, 'loaded');
    expect(cameras.single[4], 0);
    await t.tap(find.text('3D'));
    await t.pump();
    expect(orientation.single, {'north': false, 'tilt': 50.0});
    await t.tap(find.text('2D'));
    await t.pump();
    expect(orientation.last, {'north': false, 'tilt': 0.0});
    drive.here = const LatLng(53.59, 10.13);
    drive.notifyListeners();
    await t.pump();
    expect(cameras, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'seeded map picker updates pitch and credits without recentering',
    (t) async {
      final seed = Place('Ziel', const LatLng(53.59, 10.13));
      await t.pumpWidget(
        MaterialApp(theme: driveTheme(), home: MapPointPicker(drive, seed)),
      );
      await t.pumpAndSettle();
      await signal(t, 'loaded');
      expect(cameras.single.take(2), [53.59, 10.13]);
      expect(cameras.single[4], 0);
      await t.tap(find.text('3D'));
      await t.pump();
      expect(orientation.single, {'north': false, 'tilt': 50.0});
      expect(find.text('2D'), findsOneWidget);
      await signal(t, 'tilt', 0);
      expect(find.text('3D'), findsOneWidget);
      drive.setBaseMap(BaseMap.satellite);
      await t.pumpAndSettle();
      final satellite = drive.layerCredit!;
      expect(find.text(satellite), findsOneWidget);
      drive.setBaseMap(BaseMap.terrain);
      await t.pumpAndSettle();
      expect(find.text(satellite), findsNothing);
      expect(find.text(drive.layerCredit!), findsOneWidget);
      expect(cameras, hasLength(1));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('destination preview remains on its pin', (t) async {
    await start(t, pending: Place('Ziel', const LatLng(53.59, 10.13)));
    drive.maneuverToRepeat = prompt;
    expect(await press(t, repeat), isFalse);
    expect(spoken, isEmpty);
    expect(await press(t, follow), isFalse);
    expect(await press(t, north), isFalse);
    expect(cameras, isEmpty);
  });
}
