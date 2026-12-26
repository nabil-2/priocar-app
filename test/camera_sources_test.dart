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

  setUp(() {
    calls = [];
    nearby = () async => _original();
    messenger.setMockMethodCallHandler(_device, (call) async {
      calls.add(call.method);
      if (call.method == 'nearby') return nearby();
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
      expect(calls, ['nearby', 'nearby', 'nearby', 'nearby', 'stopCameras']);
    },
  );

  test(
    'the previous direct session cannot complete or block a new request',
    () async {
      final d = _Drive();
      addTearDown(d.dispose);
      final old = Completer<String?>();
      final recent = Completer<String?>();
      nearby = () => old.future;
      d.setWarnings(true, mode: CameraMode.direct);
      d.setWarnings(false);
      nearby = () => recent.future;
      d.setWarnings(true, mode: CameraMode.direct);
      expect(calls, ['nearby', 'stopCameras', 'nearby']);
      old.complete(_original());
      await Future<void>.delayed(Duration.zero);
      expect(d.hasDirectData, isFalse);
      expect(d.warning, isNull);
      d.advance(5);
      expect(calls, ['nearby', 'stopCameras', 'nearby']);
      recent.complete(_original());
      await Future<void>.delayed(Duration.zero);
      expect(d.warning?.camera.origin, CameraOrigin.direct);
      expect(d.hasDirectData, isTrue);
    },
  );

  test(
    'returning to offline restores local markers and ignores a late direct reply',
    () async {
      final d = _Drive();
      addTearDown(d.dispose);
      await d.loadOffline();
      final local = d.warning!.camera;
      final pending = Completer<String?>();
      nearby = () => pending.future;
      expect(calls, isEmpty);
      d.setWarnings(true, mode: CameraMode.direct);
      expect(calls, ['nearby']);
      expect(d.warning, isNull);
      d.setWarnings(true, mode: CameraMode.offline);
      expect(d.warning?.camera, same(local));
      pending.complete(_original());
      await Future<void>.delayed(Duration.zero);
      d.advance(30);
      expect(d.warning?.camera, same(local));
      expect(d.nearby.map((c) => c.origin), everyElement(CameraOrigin.offline));
      expect(d.hasDirectData, isFalse);
      d.setWarnings(false);
      d.advance(30);
      expect(d.warning, isNull);
      expect(d.nearby, isEmpty);
      expect(calls, ['nearby', 'stopCameras']);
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
    'movement blocks a new source even if the dialog was already open',
    (tester) async {
      final d = _Drive()..setWarnings(false);
      addTearDown(d.dispose);
      await tester.pumpWidget(MaterialApp(home: SettingsPage(d)));
      final toggle = find.text('Blitzer auf der Karte');
      await tester.scrollUntilVisible(toggle, 150);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Blitzer einblenden?'), findsNothing);
      expect(find.textContaining('nur im Stand einrichten'), findsOneWidget);
      d.kmh = 0;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final button = find.widgetWithText(FilledButton, 'Blitzer.de direkt');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      d.kmh = 45;
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(d.warnings, isFalse);
      expect(calls, isEmpty);
    },
  );

  for (final endpoint in ['', 'native']) {
    final direct = endpoint == 'native';
    testWidgets(
      're-enabling offline warnings explains the source and never starts the updater (direct available: $direct)',
      (tester) async {
        // Keep the focus on consent. No decoding on a background isolate in
        // the widget test. Real bundled data is checked in loadOffline above.
        messenger.setMockMessageHandler('flutter/assets', (_) async => null);
        addTearDown(
          () => messenger.setMockMessageHandler('flutter/assets', null),
        );
        final d = _Drive(endpoint: endpoint)
          ..kmh = 0
          ..setWarnings(false);
        addTearDown(d.dispose);
        await tester.pumpWidget(MaterialApp(home: SettingsPage(d)));
        final toggle = find.text('Blitzer auf der Karte');
        await tester.scrollUntilVisible(toggle, 150);
        await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(find.text('Blitzer einblenden?'), findsOneWidget);
        expect(find.textContaining('§ 23 Abs. 1c'), findsOneWidget);
        expect(find.textContaining('Kameraposition'), findsOneWidget);
        final offered = direct ? findsOneWidget : findsNothing;
        expect(find.text('Blitzer.de direkt'), offered);
        expect(find.textContaining('Installationskennung'), offered);
        expect(d.warnings, isFalse);
        expect(calls, isEmpty);

        final offline = find.text('Nur Offline-Karte');
        await tester.ensureVisible(offline);
        await tester.pumpAndSettle();
        await tester.tap(offline);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(d.warnings, isTrue);
        expect(d.cameraMode, CameraMode.offline);
        expect(
          find.text('In Deutschland vor der Fahrt ausschalten.'),
          findsOneWidget,
        );
        expect(find.text('Datenquelle wechseln'), offered);
        expect(calls, isEmpty);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(d.warnings, isFalse);
        expect(find.text('Datenquelle wechseln'), findsNothing);
        expect(calls, isEmpty);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'camera source disclosures stay reachable with warnings disabled at large text size',
    (tester) async {
      tester.view.physicalSize = const Size(320, 570);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.65;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final d = _Drive()
        ..kmh = 0
        ..setWarnings(false);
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
      final last = find.text('Nur Offline-Karte');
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
      final d = _Drive()
        ..kmh = 0
        ..setWarnings(false);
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
      expect(find.text('Nur Offline-Karte'), findsOneWidget);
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
      // Switching off must remain possible while moving.
      d.kmh = 45;
      await tester.scrollUntilVisible(toggle, -150);
      await tap(toggle);
      expect(d.warnings, isFalse);
      expect(calls, ['nearby', 'stopCameras']);
      await tester.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );
}
