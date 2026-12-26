import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/maneuver.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/signals.dart';
import 'package:priobike/main.dart' show Dashboard, PrioCar;

RouteProgress _path({
  LaneGuidance? guidance,
  String modifier = '',
  String instruction = 'Rechts abbiegen · Willy-Brandt-Straße',
  bool off = false,
  double remaining = 3420,
}) => RouteProgress(
  remaining: const [],
  offRoute: off,
  meters: remaining,
  instruction: instruction,
  turnMeters: 170,
  street: 'Kanalstraße',
  guidance: guidance,
  modifier: modifier,
);

class _Drive extends Drive {
  @override
  DateTime now = DateTime.utc(2026, 12, 21, 12);
  @override
  bool get located => progress != null;
  @override
  bool get warnings => warning != null;
  @override
  SpeedBand? get speed => const SpeedBand(24, 28);
  @override
  void stopRoute() => destination = null;
}

void _alerts(Drive d, {int stream = 10}) {
  d.accuracy = 3;
  d.kmh = 30;
  final lanes = LaneCatalog.fromJson({
    'names': {'42': 'Neuer Wall / Stadthausbrücke'},
    'lanes': [
      [stream, '42', '1', '2', '3', 'K1', 10, 53, 10, 53, 10, 53, 10, 53],
    ],
  });
  d.approach = Approach(lanes.lanes.single, 95);
  SignalEvent ago(int seconds, Phase phase) =>
      SignalEvent(d.now.subtract(Duration(seconds: seconds)), phase);
  d.history = History([
    for (final offset in [230, 170, 110, 50]) ...[
      ago(offset, Phase.green),
      ago(offset - 20, Phase.amber),
      ago(offset - 23, Phase.red),
      if (offset > 50) ago(offset - 58, Phase.prepare),
    ],
  ], d.now);
  d.warning = const CameraHit(
    Camera(hamburg, 'Fest · 50 km/h', street: 'Am Sandtorkai'),
    450,
  );
}

const _map = Key('map bounds');

void main() {
  late _Drive d;
  late List<String> calls;

  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUp(() {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    d = _Drive()
      ..location = 'GPS-Signal fehlt'
      ..destination = const Place('Hamburger Rathaus, Hamburg', hamburg)
      ..progress = _path();
    calls = [];
  });
  tearDown(() {
    d.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> render(
    WidgetTester tester,
    Size size, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: Scaffold(
            body: DriveLayout(
              navigating: true,
              map: const ColoredBox(key: _map, color: Colors.blueGrey),
              header: ManeuverBanner(
                path: d.progress,
                destination: d.destination!.name,
                location: d.location,
              ),
              panel: (wide) => NavigationSummary(
                d,
                wide: wide,
                onSearch: () => calls.add('search'),
                onSettings: () => calls.add('settings'),
                onMaps: () => calls.add('maps'),
                onGps: () => calls.add('gps'),
                onRetry: () => calls.add('retry'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'earlier lane choice keeps the turn, fits car screens and clears on GPS loss',
    (tester) async {
      const guide = LaneGuidance(80, [
        TurnLane([LaneArrow.left], null),
        TurnLane([LaneArrow.straight, LaneArrow.right], LaneArrow.straight),
        TurnLane([LaneArrow.none], LaneArrow.none),
        TurnLane([LaneArrow.uRight], null),
      ]);
      for (final size in [
        const Size(393, 810),
        const Size(800, 480),
        const Size(480, 300),
      ]) {
        d.progress = _path(guidance: guide);
        await render(tester, size, scale: 1.8);
        expect(find.text('170 m'), findsOneWidget);
        expect(find.textContaining('80 m'), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            RegExp(
              'Spurwahl in 80 m.*Spur 2 geradeaus oder rechts, empfohlen geradeaus',
            ),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        d.progress = _path(guidance: guide, off: true);
        await render(tester, size);
        expect(find.textContaining('80 m'), findsNothing);
        d.progress = null;
        await render(tester, size);
        expect(find.textContaining('80 m'), findsNothing);
      }
    },
  );

  testWidgets(
    'right-hand U-turn marker follows the current marked branch only',
    (tester) async {
      d.progress = _path(
        instruction: 'Wenden',
        modifier: 'uturn',
        guidance: const LaneGuidance(170, [
          TurnLane([LaneArrow.straight], null),
          TurnLane([LaneArrow.right, LaneArrow.uRight], LaneArrow.uRight),
        ]),
      );
      await render(tester, const Size(393, 810));
      expect(find.byIcon(Icons.u_turn_right), findsOneWidget);
    },
  );

  testWidgets(
    'turn and matching lanes share a single distance even with eight lanes',
    (tester) async {
      d.progress = _path(
        guidance: LaneGuidance(170, [
          for (final arrow in LaneArrow.values.take(8))
            TurnLane([arrow], arrow == LaneArrow.right ? arrow : null),
        ]),
      );
      await render(tester, const Size(480, 300));
      expect(find.textContaining('170 m'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Spurwahl in 170 m.*Spur 8')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'separates the next street and turn distance from the destination',
    (tester) async {
      await render(tester, const Size(393, 810));
      expect(find.byIcon(Icons.turn_right), findsOneWidget);
      expect(find.text('170 m'), findsOneWidget);
      expect(find.text('Rechts'), findsOneWidget);
      expect(find.text('Willy-Brandt-Straße'), findsOneWidget);
      expect(find.text('Kanalstraße'), findsNothing);
      expect(find.text('3,4 km'), findsOneWidget);
      expect(find.text(d.destination!.name), findsNothing);
      expect(find.textContaining('Ampel'), findsNothing);
      expect(find.byType(SignalSummary), findsNothing);
      expect(tester.getSize(find.byKey(_map)).height, greaterThan(520));
      await tester.tap(find.byTooltip('Ziel ändern'));
      await tester.tap(find.byTooltip('Routenoptionen'));
      await tester.pumpAndSettle();
      expect(find.text(d.destination!.name), findsOneWidget);
      await tester.tap(find.text('Kartendaten'));
      await tester.pumpAndSettle();
      expect(find.text('Kartendaten und Lizenzen'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Routenoptionen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('In Google Maps starten'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Routenoptionen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fahrt & Daten'));
      await tester.pumpAndSettle();
      expect(calls, ['search', 'maps', 'settings']);
      await tester.tap(find.byTooltip('Route beenden'));
      expect(d.destination, isNull);
    },
  );

  testWidgets(
    'off-route and GPS loss replace stale guidance, arrival shows a flag',
    (tester) async {
      const size = Size(360, 720);
      d.progress = _path(off: true);
      await render(tester, size);
      expect(find.text('Route verlassen'), findsOneWidget);
      expect(find.text('170 m'), findsNothing);
      await tester.tap(find.text('Neu berechnen'));
      d.progress = null;
      await render(tester, size);
      expect(find.text('GPS-Signal fehlt'), findsOneWidget);
      expect(find.text('Route pausiert'), findsOneWidget);
      await tester.tap(find.text('Standort verwenden'));
      expect(calls, ['retry', 'gps']);
      d.progress = _path(remaining: 8);
      await render(tester, size);
      expect(find.text('Ziel erreicht'), findsOneWidget);
      expect(find.byIcon(Icons.flag_rounded), findsOneWidget);
    },
  );

  testWidgets('PiP keeps a live map behind lanes and simultaneous alerts', (
    tester,
  ) async {
    const shares = MethodChannel('priocar/maps_share');
    final maps = <MethodChannel>[];
    addTearDown(() {
      tester.view.reset();
      for (final item in [shares, SystemChannels.platform_views, ...maps]) {
        messenger.setMockMethodCallHandler(item, null);
      }
    });
    messenger.setMockMethodCallHandler(shares, (_) async => null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      final args = call.arguments;
      if (call.method == 'resize') {
        return {'width': args['width'], 'height': args['height']};
      }
      if (call.method != 'create') return null;
      final map = MethodChannel("priocar/road/${args['id']}");
      maps.add(map);
      messenger.setMockMethodCallHandler(map, (_) async => null);
      return 1;
    });
    _alerts(d);
    d.demo = true;
    d.progress = _path(
      guidance: const LaneGuidance(170, [
        TurnLane([LaneArrow.straight], null),
        TurnLane([LaneArrow.right], LaneArrow.right),
      ]),
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 790);
    await tester.pumpWidget(PrioCar(d));
    await tester.pumpAndSettle();
    final map = find.byType(AndroidView);
    final original = tester.state(map);
    expect(find.text('450 m · Fest · 50 km/h'), findsOneWidget);
    expect(find.text('≈ 14 s'), findsOneWidget);
    for (final (size, inset) in const [
      (Size(435, 261), 0.0),
      (Size(450, 270), 28.0),
      (Size(163, 98), 0.0),
      (Size(500, 300), 28.0),
      (Size(390, 790), 28.0),
    ]) {
      tester.view.physicalSize = size;
      tester.view.padding = FakeViewPadding(top: inset, bottom: inset);
      tester.view.viewPadding = tester.view.padding;
      final keyboard = size.width == 450 ? 140.0 : 0.0;
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final media = MediaQuery.of(tester.element(find.byType(Dashboard)));
      final factor = size.width / media.size.width;
      expect(media.padding.top * factor, closeTo(inset, .01));
      expect(media.viewPadding.bottom * factor, closeTo(inset, .01));
      expect(media.viewInsets.bottom * factor, closeTo(keyboard, .01));
      expect(tester.getSize(map).height, greaterThan(0), reason: '$size');
      expect(tester.state(map), same(original));
      expect(maps, hasLength(1));
      expect(
        find.bySemanticsLabel(RegExp('Spurwahl in 170 m.*Spur 2')),
        findsOneWidget,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('simultaneous alerts leave the map and its attribution clear', (
    tester,
  ) async {
    _alerts(d);
    d.demo = true;
    await render(tester, const Size(390, 790));
    expect(find.text('450 m · Fest · 50 km/h'), findsOneWidget);
    expect(find.text('95 m'), findsOneWidget);
    expect(find.text('≈ 24–28'), findsOneWidget);
    expect(find.text('≈ 14 s'), findsOneWidget);
    expect(find.text('Grün geschätzt in 14–25 s'), findsNothing);
    expect(find.textContaining('Ampel beachten'), findsNothing);
    final signal = find.bySemanticsLabel(
      RegExp('Rot.*Bis zum Grünfenster etwa 14 Sekunden'),
    );
    final info = tester.getSemantics(signal).getSemanticsData();
    expect(info.label, contains('Neuer Wall / Stadthausbrücke'));
    expect(info.label, contains('24–28 km/h'));
    expect(info.flagsCollection.isButton, isFalse);
    expect(info.flagsCollection.hasExpandedState, isFalse);
    expect(info.hasAction(SemanticsAction.tap), isFalse);
    expect(info.hint, isEmpty);
    expect(find.byIcon(Icons.expand_more_rounded), findsNothing);
    expect(tester.getSize(find.byKey(_map)).height, greaterThan(440));
    final bounds = tester.getRect(find.byKey(_map));
    for (final text in ['95 m', '≈ 14 s', '≈ 24–28']) {
      await tester.tap(find.text(text));
      await tester.pump();
      expect(tester.getRect(find.byKey(_map)), bounds);
      expect(tester.getSemantics(signal).label, info.label);
      expect(find.text('Rot · Neuer Wall / Stadthausbrücke'), findsNothing);
      expect(find.text('Grün geschätzt in 14–25 s'), findsNothing);
      expect(find.textContaining('Ampel beachten'), findsNothing);
    }
    await tester.tap(find.text('Zum GPS'));
    expect(calls, ['gps']);
  });

  testWidgets('uncertain navigation estimates show their qualification', (
    tester,
  ) async {
    _alerts(d);
    d.demo = true;
    d.history = History(d.history!.events.skip(4).toList(), d.now);
    await render(tester, const Size(390, 790));
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.textContaining('Unsicher ·'), findsNothing);
    expect(find.textContaining('Ampel beachten'), findsNothing);
    await tester.tap(find.text('95 m'));
    await tester.pump();
    expect(find.textContaining('Unsicher ·'), findsNothing);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Unsicher')), findsOneWidget);
    expect(find.text('≈ 24–28'), findsNothing);
  });

  testWidgets(
    'narrow panels show uncertainty on the speed line without scrolling',
    (tester) async {
      _alerts(d);
      d.demo = true;
      d.warning = null;
      d.history = History(d.history!.events.skip(4).toList(), d.now);
      for (final size in const [Size(320, 544), Size(560, 295)]) {
        await render(tester, size, scale: 1.3);
        final speed = find.text('Ø ${d.phoneEstimate.kmh!.label}');
        final label = find.byIcon(Icons.warning_amber_rounded);
        expect(label.hitTestable(), findsOneWidget);
        expect(speed.hitTestable(), findsOneWidget);
        expect(
          tester.getCenter(label).dy,
          closeTo(tester.getCenter(speed).dy, 1),
        );
        expect(find.textContaining('Unsicher ·'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('the compact countdown follows the clock and the next signal', (
    tester,
  ) async {
    _alerts(d);
    d.demo = true;
    const size = Size(400, 780);
    await render(tester, size);
    expect(find.text('≈ 14 s'), findsOneWidget);
    d.now = d.now.add(const Duration(seconds: 1));
    await render(tester, size);
    expect(find.text('≈ 13 s'), findsOneWidget);
    _alerts(d, stream: 11);
    await render(tester, size);
    expect(find.textContaining('Obergrenze'), findsNothing);
    expect(find.text('≈ 14 s'), findsOneWidget);
  });

  testWidgets('no match removes the entire alert area and frees the map', (
    tester,
  ) async {
    const size = Size(390, 790);
    _alerts(d);
    d.demo = true;
    await render(tester, size);
    final withAlerts = tester.getSize(find.byKey(_map)).height;
    d.warning = null;
    d.approach = null;
    await render(tester, size);
    expect(
      tester.getSize(find.byKey(_map)).height,
      greaterThan(withAlerts + 90),
    );
    expect(find.byType(SignalSummary), findsNothing);
    expect(find.byType(CameraNotice), findsNothing);
    expect(find.text(d.signalStatus), findsNothing);
    expect(find.text('3,4 km'), findsOneWidget);
    expect(find.byTooltip('Route beenden').hitTestable(), findsOneWidget);
  });

  testWidgets('stale phases remove estimates without hiding the camera', (
    tester,
  ) async {
    _alerts(d);
    d.demo = true;
    d.now = d.now.add(const Duration(seconds: 10));
    await render(tester, const Size(750, 320));
    expect(find.text('95 m'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Daten zu alt')), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('Vergleich'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_off_outlined), findsOneWidget);
    expect(find.byIcon(Icons.timer_outlined), findsNothing);
    expect(find.textContaining('≈'), findsNothing);
    expect(find.text('≈ 24–28'), findsNothing);
    expect(find.text('450 m · Fest · 50 km/h'), findsOneWidget);
    expect(find.text('Neuer Wall / Stadthausbrücke'), findsNothing);
  });

  testWidgets('long street names and large type keep map and controls separate', (
    tester,
  ) async {
    _alerts(d);
    d.demo = true;
    d.progress = _path(
      instruction:
          'Im Kreisverkehr die 3. Ausfahrt nehmen · Straße der Deutschen Einheit / Rathausplatz',
    );
    for (final size in const [
      Size(320, 480),
      Size(640, 280),
      Size(270, 390),
      Size(520, 260),
    ]) {
      await render(tester, size, scale: 1.8);
      expect(tester.takeException(), isNull);
      final map = tester.getRect(find.byKey(_map));
      expect(map.height, greaterThan(60));
      expect(
        map.overlaps(tester.getRect(find.byType(ManeuverBanner))),
        isFalse,
      );
      expect(
        map.overlaps(tester.getRect(find.byType(NavigationSummary))),
        isFalse,
      );
      expect(find.text('3. Ausfahrt'), findsOneWidget);
      expect(find.byTooltip('Route beenden').hitTestable(), findsOneWidget);
    }
  });

  testWidgets('a final turn within 20 metres stays visible until passed', (
    tester,
  ) async {
    d.progress = const RouteProgress(
      remaining: [],
      offRoute: false,
      meters: 18,
      turnMeters: 7,
      instruction: 'Rechts abbiegen · Am Markt',
      street: 'Kanalstraße',
      type: 'turn',
      modifier: 'right',
    );
    await render(tester, const Size(360, 720));
    expect(find.text('Ziel erreicht'), findsNothing);
    expect(find.text('Rechts'), findsOneWidget);
    expect(find.byIcon(Icons.turn_right), findsOneWidget);
  });
}
