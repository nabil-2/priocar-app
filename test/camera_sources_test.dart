import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/sheets.dart';

const _device = MethodChannel('priocar/device');
// There is a bundled camera 111 m north of this point on Amsinckstraße.
const _here = LatLng(53.542973, 10.020577);
final _now = DateTime.utc(2026, 12, 21, 12);

String _original({bool empty = false}) => jsonEncode({
  'rows': [
    if (!empty)
      {
        'id': 42,
        'lat': _here.latitude + .003,
        'lon': _here.longitude,
        'type': 7,
        'speed': 50,
        'mobile': false,
        'street': '',
      },
  ],
  'fixed': 0,
  'mobile': 0,
  'busy': false,
});

// Drive the production matching code without platform GPS, a timer or network.
class _Drive extends Drive {
  _Drive({String endpoint = 'native'})
    : super(feed: CameraFeed(endpoint: endpoint)) {
    here = _here;
    heading = 0;
    kmh = 45;
    live = false;
  }

  @override
  DateTime now = _now;

  @override
  bool get located => here != null;

  void advance(int seconds) {
    now = now.add(Duration(seconds: seconds));
    setLive(false);
  }

  Future<void> loadOffline() async {
    final ready = Completer<void>();
    void listen() {
      if (!ready.isCompleted && (nearby.isNotEmpty || camerasFailed)) {
        ready.complete();
      }
    }

    addListener(listen);
    setWarnings(true);
    await ready.future.timeout(const Duration(seconds: 10));
    removeListener(listen);
    expect(camerasFailed, isFalse);
    expect(warning?.camera.origin, CameraOrigin.offline);
    expect(street, 'Amsinckstraße');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late Future<String?> Function() nearby;
  late Future<Object?> Function() dash;

  setUp(() {
    calls = [];
    nearby = () async => _original();
    dash = () async => null;
    messenger.setMockMethodCallHandler(_device, (call) async {
      calls.add(call.method);
      if (call.method == 'nearby') return nearby();
      if (call.method == 'camera') return dash();
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_device, null));

  test(
    'direct mode excludes loaded offline markers while waiting, after failure and on empty replies',
    () async {
      final d = _Drive();
      addTearDown(d.dispose);
      await d.loadOffline();
      expect(calls, isEmpty);
      final first = Completer<String?>();
      nearby = () => first.future;
      d.setWarnings(true, mode: CameraMode.direct);
      expect(d.nearby, isEmpty);
      expect(d.warning, isNull);
      expect(d.hasDirectData, isFalse);
      expect(d.sourceStatus, contains('Abruf'));
      first.complete(null);
      await Future<void>.delayed(Duration.zero);
      expect(d.sourceStatus, 'Blitzer.de nicht verfügbar');
      expect(d.warning, isNull);
      expect(d.nearby, isEmpty);

      nearby = () async => _original(empty: true);
      d.advance(4);
      await Future<void>.delayed(Duration.zero);
      expect(d.hasDirectData, isTrue);
      expect(d.nearby, isEmpty);
      expect(d.warning, isNull);

      nearby = () async => _original();
      d.advance(4);
      await Future<void>.delayed(Duration.zero);
      expect(d.nearby.single.origin, CameraOrigin.direct);
      expect(d.warning?.camera.origin, CameraOrigin.direct);
      expect(d.warning?.meters, closeTo(334, 1));
      expect(d.street, 'Straße unbekannt');
      expect(calls, ['nearby', 'nearby', 'nearby']);

      nearby = () async => throw PlatformException(code: 'database');
      d.advance(4);
      await Future<void>.delayed(Duration.zero);
      expect(d.sourceStatus, 'Blitzer.de nicht verfügbar');
      expect(d.warning, isNull);
      expect(d.nearby, isEmpty);
      d.setWarnings(true, mode: CameraMode.offline);
      expect(d.warning?.camera.origin, CameraOrigin.offline);
      expect(calls.last, 'stopCameras');
      expect(calls, isNot(contains('camera')));
    },
  );

  test(
    'a Dash request from the old session cannot block or finish the new one',
    () async {
      final d = _Drive();
      addTearDown(d.dispose);
      await d.loadOffline();
      final old = Completer<Object?>();
      final recent = Completer<Object?>();
      dash = () => old.future;
      d.setWarnings(true, mode: CameraMode.dash);
      d.setWarnings(false);
      dash = () => recent.future;
      d.setWarnings(true, mode: CameraMode.dash);
      expect(calls, ['camera', 'camera']);
      old.complete(null);
      await Future<void>.delayed(Duration.zero);
      d.advance(3);
      expect(calls, ['camera', 'camera']);
      recent.complete({
        'lat': _here.latitude + .001,
        'lon': _here.longitude,
        'updated': d.now.millisecondsSinceEpoch,
        'street': 'Aktuell',
      });
      await Future<void>.delayed(Duration.zero);
      expect(d.street, 'Aktuell');
      expect(d.warning?.camera.origin, CameraOrigin.dash);
    },
  );

  test(
    'Dash is queried only after explicit selection and a late reply cannot cross modes',
    () async {
      final d = _Drive();
      addTearDown(d.dispose);
      await d.loadOffline();
      final pending = Completer<Object?>();
      dash = () => pending.future;
      d.advance(3);
      expect(calls, isEmpty);
      d.setWarnings(true, mode: CameraMode.dash);
      expect(calls, ['camera']);
      d.setWarnings(true, mode: CameraMode.direct);
      pending.complete({
        'lat': _here.latitude + .001,
        'lon': _here.longitude,
        'updated': d.now.millisecondsSinceEpoch,
        'street': 'Dash',
      });
      await Future<void>.delayed(Duration.zero);
      expect(d.dashAvailable, isFalse);
      expect(d.warning?.camera.origin, CameraOrigin.direct);
      expect(d.nearby.single.origin, CameraOrigin.direct);
      d.advance(3);
      d.setWarnings(false);
      d.advance(30);
      expect(d.warning, isNull);
      expect(d.nearby, isEmpty);
      expect(calls, ['camera', 'nearby', 'stopCameras']);
    },
  );

  test('unavailable direct mode never enables another camera source', () async {
    final d = _Drive(endpoint: '');
    addTearDown(d.dispose);
    await d.loadOffline();
    d.setWarnings(true, mode: CameraMode.direct);
    d.advance(20);
    expect(d.warnings, isFalse);
    expect(d.nearby, isEmpty);
    expect(d.warning, isNull);
    expect(calls, isEmpty);
  });

  testWidgets(
    'camera source disclosures stay reachable without opting in at large text size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 570);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final d = _Drive();
      addTearDown(d.dispose);
      await tester.pumpWidget(
        MaterialApp(theme: driveTheme(), home: SettingsPage(d)),
      );
      final toggle = find.text('Blitzer auf der Karte');
      await tester.scrollUntilVisible(toggle, 150);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.textContaining('Installationskennung'), findsOneWidget);
      expect(find.textContaining('§ 23 Abs. 1c'), findsOneWidget);
      final last = find.text('Mit Blitzer.de Dash koppeln');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      expect(d.warnings, isFalse);
      expect(calls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'only choosing the direct button starts the updater and switching off stops it',
    (tester) async {
      final d = _Drive();
      await tester.pumpWidget(MaterialApp(home: SettingsPage(d)));
      final toggle = find.text('Blitzer auf der Karte');
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tester.scrollUntilVisible(toggle, 150);
      await tap(toggle);
      expect(find.textContaining('Installationskennung'), findsOneWidget);
      expect(find.text('Mit Blitzer.de Dash koppeln'), findsOneWidget);
      expect(d.warnings, isFalse);
      expect(calls, isEmpty);
      await tap(find.text('Abbrechen'));
      expect(calls, isEmpty);
      await tap(toggle);
      await tap(find.widgetWithText(FilledButton, 'Blitzer.de direkt'));
      expect(d.cameraMode, CameraMode.direct);
      expect(d.warnings, isTrue);
      expect(d.warning?.camera.origin, CameraOrigin.direct);
      expect(calls, ['nearby']);
      await tap(find.text('Datenquelle wechseln'));
      await tap(find.text('Abbrechen'));
      expect(d.cameraMode, CameraMode.direct);
      expect(calls, ['nearby']);
      await tester.scrollUntilVisible(toggle, -150);
      await tap(toggle);
      expect(d.warnings, isFalse);
      expect(calls, ['nearby', 'stopCameras']);
      await tester.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );
}
