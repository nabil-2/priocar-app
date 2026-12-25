import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/landmark_tour.dart';

import 'preview_platform.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this.data);
  final String data;

  // AssetBundle.loadString moves UTF-8 decoding to an isolate above 50 KiB.
  // The fake test clock cannot wait for an isolate. The fixture is text.
  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      key == 'assets/hamburg.json'
      ? Future.value(data)
      : super.loadString(key, cache: cache);

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = PreviewPlatform();
  final source = File('assets/hamburg.json').readAsStringSync();
  final places = (jsonDecode(source) as List).cast<Map>();
  const elphi = 'Elbphilharmonie';
  setUp(platform.install);
  tearDown(platform.remove);

  Future<void> start(
    WidgetTester t, {
    bool reduced = false,
    bool accessible = false,
    bool fast = true,
    Size size = const Size(1000, 626),
    String? data,
  }) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            disableAnimations: reduced,
            accessibleNavigation: accessible,
          ),
          child: DefaultAssetBundle(
            bundle: _Bundle(data ?? source),
            child: LandmarkTour(performanceMode: fast),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  List camera() => platform.frames.last['camera'] as List;

  Future<void> stop(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  }

  testWidgets('tour credits remain accessible after the label fades', (
    t,
  ) async {
    await start(t, reduced: true);
    expect(find.text('© OpenStreetMap'), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.text('© OpenStreetMap'), findsNothing);
    await t.tap(find.byTooltip('Kartendaten und Lizenzen'));
    await t.pumpAndSettle();
    expect(find.text('Kartendaten und Lizenzen'), findsOneWidget);
    expect(find.text('© OpenMapTiles'), findsOneWidget);
    await stop(t);
  });

  testWidgets(
    'Hamburg tour aims at half-height, orbits by elapsed time and pauses',
    (t) async {
      await start(t);
      expect(find.text(elphi), findsOneWidget);
      expect(platform.channels, hasLength(1));
      expect(platform.frames.last['performanceMode'], isTrue);
      expect(platform.frames.last['buildings3d'], isTrue);
      expect(platform.frames.last.containsKey('pins'), isFalse);
      expect(
        t.widget<AndroidView>(find.byType(AndroidView)).viewType,
        'priocar/road',
      );
      final first = camera();
      expect(first.take(5), everyElement(isA<double>()));
      expect(first[2], inInclusiveRange(17.5, 18.3));
      expect(first.sublist(5), [false, false]);
      final elb = places.first;
      final north = (first[0] - elb['lat']) * 111319.49;
      final east =
          (first[1] - elb['lon']) *
          111319.49 *
          math.cos(elb['lat'] * math.pi / 180);
      expect(math.atan2(east, north) * 180 / math.pi, closeTo(first[3], .001));
      expect(
        math.sqrt(north * north + east * east),
        closeTo(.49 * elb['height'] * math.tan(first[4] * math.pi / 180), .01),
      );

      await platform.send('loaded');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(camera()[3], closeTo(first[3] + .26, .01));
      await t.tapAt(const Offset(350, 180));
      await t.pump();
      final count = platform.frames.length;
      expect(find.byTooltip('Drehung starten'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(platform.frames, hasLength(count));
      await t.tap(find.byTooltip('Nachtansicht'));
      await t.pump();
      expect(platform.night, [true]);
      expect(platform.channels, hasLength(1));
      await t.tap(find.byTooltip('Tagansicht'));
      await t.pump();
      expect(platform.night, [true, false]);
      await stop(t);
    },
  );

  testWidgets(
    'Selection flies, wraps, searches umlauts and preserves a single map',
    (t) async {
      await start(t, size: const Size(320, 610));
      await platform.send('loaded');
      await t.pump();
      await t.tap(find.byTooltip('Vorheriger Ort'));
      await t.pump();
      expect(find.text(places.last['name']), findsOneWidget);
      expect(camera().last, isTrue);
      final count = platform.frames.length;
      await t.pump(const Duration(milliseconds: 1500));
      expect(platform.frames, hasLength(count));
      await t.tap(find.byTooltip('Nächster Ort'));
      await t.pump();
      expect(find.text(elphi), findsOneWidget);
      await t.tap(find.byTooltip('Ort suchen'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'nichts hiervon');
      await t.pump();
      expect(find.text('Keine Treffer'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'tuerme tanz');
      await t.pump();
      await t.tap(find.text('Tanzende Türme'));
      await t.pumpAndSettle();
      expect(find.text('Tanzende Türme'), findsOneWidget);
      expect(
        camera()[3],
        places.firstWhere((e) => e['name'] == 'Tanzende Türme')['bearing'],
      );
      expect(platform.channels, hasLength(1));
      await stop(t);
    },
  );

  for (final paused in [false, true]) {
    testWidgets(
      'List selection, Play/Pause and both arrows preserve each flight (paused=$paused)',
      (t) async {
        await start(t, fast: !paused);
        await platform.send('loaded');
        await t.pump();
        if (paused) {
          await t.tap(find.byTooltip('Drehung pausieren'));
          await t.pump();
        }
        await t.tap(find.byTooltip('Ort suchen'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), 'tuerme tanz');
        await t.pump();
        final before = platform.frames.length;
        await t.tap(find.text('Tanzende Türme'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 80));
        expect(
          platform.frames,
          hasLength(before),
          reason: 'The list still covers the map',
        );
        await t.pumpAndSettle();
        expect(find.text('Tanzende Türme'), findsOneWidget);
        int request() {
          expect(camera().last, isTrue);
          return platform.frames.last['tourFlight'] as int;
        }

        final selected = request();
        for (final action
            in paused
                ? ['Drehung starten', 'Drehung pausieren']
                : ['Drehung pausieren', 'Drehung starten']) {
          await t.tap(find.byTooltip(action));
          await t.pump();
        }
        final during = platform.frames.length;
        await t.pump(const Duration(seconds: 3));
        await t.pump(const Duration(milliseconds: 60));
        expect(
          platform.frames,
          hasLength(during),
          reason: 'Orbit must wait even for a slow map',
        );
        await t.tap(find.byTooltip('Nächster Ort'));
        await t.pump();
        final next = request();
        expect(next, greaterThan(selected));
        await platform.send('tourArrived', selected);
        await t.pump();
        await t.pump(const Duration(milliseconds: 90));
        expect(
          request(),
          next,
          reason: 'An old arrival cannot start the orbit',
        );
        await t.tap(find.byTooltip('Vorheriger Ort'));
        await t.pump();
        final previous = request();
        expect(previous, greaterThan(next));
        expect(find.text('Tanzende Türme'), findsOneWidget);
        await platform.send('tourArrived', next);
        await platform.send('tourArrived', previous);
        await t.pump();
        await t.pump(const Duration(milliseconds: 80));
        if (paused) {
          expect(request(), previous);
          await t.tap(find.byTooltip('Drehung starten'));
          await t.pump();
          await t.pump(const Duration(milliseconds: 80));
        }
        expect(camera().last, isFalse);
        expect(platform.frames.last.containsKey('tourFlight'), isFalse);
        for (int i = 0; i < 24; i++) {
          await t.tap(
            find.byTooltip(i % 3 == 0 ? 'Vorheriger Ort' : 'Nächster Ort'),
          );
          await t.pump();
          final id = request();
          expect(id, greaterThan(previous));
          await platform.send('tourArrived', id);
          await t.pump();
        }
        expect(platform.channels, hasLength(1));
        await stop(t);
      },
    );
  }

  testWidgets(
    'Accessible navigation pauses automatic rotation but preserves manual flights',
    (t) async {
      await start(t, accessible: true);
      await platform.send('loaded');
      await t.pump();
      expect(find.byTooltip('Drehung starten'), findsOneWidget);
      await t.tap(find.byTooltip('Nächster Ort'));
      await t.pump();
      expect(camera().last, isTrue);
      expect(platform.frames.last['tourFlight'], isA<int>());
      await stop(t);
    },
  );

  testWidgets(
    'Borough filters apply to the arrows and can be reset from an empty search',
    (t) async {
      final data = jsonEncode([
        {...places.first, 'district': 'Hamburg-Mitte', 'quarter': 'HafenCity'},
        {...places[1], 'name': 'Haus 1', 'district': 'Altona'},
        {...places[2], 'name': 'Haus 2', 'district': 'Harburg'},
        {...places[3], 'name': 'Haus 3', 'district': 'Altona'},
      ]);
      await start(t, reduced: true, data: data, size: const Size(568, 280));
      await platform.send('loaded');
      await t.tap(find.byTooltip('Ort suchen'));
      await t.pumpAndSettle();
      expect(find.text('HafenCity · Hamburg-Mitte'), findsOneWidget);
      expect(find.text('4 Orte'), findsOneWidget);
      await t.tap(find.byTooltip('Bezirk wählen'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(PopupMenuItem<String>, 'Altona'));
      await t.pumpAndSettle();
      expect(find.text('2 Orte'), findsOneWidget);
      expect(find.text('Haus 2'), findsNothing);
      await t.tap(find.text('Haus 3'));
      await t.pumpAndSettle();
      expect(find.text('Bezirk Altona  ·  2 / 2'), findsOneWidget);
      expect(camera()[3], places[3]['bearing']);
      await t.tap(find.byTooltip('Nächster Ort'));
      await t.pumpAndSettle();
      expect(find.text('Haus 1'), findsOneWidget);
      await t.tap(find.byTooltip('Vorheriger Ort'));
      await t.pumpAndSettle();
      expect(find.text('Haus 3'), findsOneWidget);

      await t.tap(find.byTooltip('Ort suchen'));
      await t.pumpAndSettle();
      expect(find.text('2 Orte'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'hafencity');
      await t.pumpAndSettle();
      await t.tap(find.text('In allen Bezirken suchen'));
      await t.pumpAndSettle();
      expect(find.text('1 Ort'), findsOneWidget);
      await t.tap(find.text(elphi));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Vorheriger Ort'));
      await t.pumpAndSettle();
      expect(find.text('Haus 3'), findsOneWidget);
      expect(platform.channels, hasLength(1));
      await stop(t);
    },
  );

  testWidgets(
    'Local search ranks titles, matches neighbourhoods and handles a long list',
    (t) async {
      final data = jsonEncode([
        for (var i = 1; i <= 500; i++)
          {
            ...places.first,
            'name': 'Ort $i',
            'district': 'Hamburg-Nord',
            'quarter': 'Groß Borstel',
          },
        {...places[1], 'name': 'Groß Borstel', 'district': 'Hamburg-Nord'},
        {
          ...places[2],
          'name': 'Café Große Freiheit',
          'district': 'Hamburg-Mitte',
          'quarter': 'St. Pauli',
        },
      ]);
      await start(t, reduced: true, data: data, size: const Size(320, 610));
      await platform.send('loaded');
      await t.tap(find.byTooltip('Ort suchen'));
      await t.pumpAndSettle();
      expect(find.text('502 Orte'), findsOneWidget);
      expect(find.byType(ListTile).evaluate().length, lessThan(30));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -450));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'mitte grosse cafe\u0301');
      await t.pump();
      expect(find.text('Café Große Freiheit'), findsOneWidget);
      await t.tap(find.byTooltip('Suche löschen'));
      await t.pump();
      expect(find.text('502 Orte'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'gross borstel');
      await t.pump();
      expect(find.text('501 Orte'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.text('Groß Borstel'), findsOneWidget);
      expect(camera()[3], places[1]['bearing']);
      await stop(t);
    },
  );

  testWidgets(
    'Reduced motion avoids automatic orbit and flights; manual tilt and zoom work',
    (t) async {
      await start(t, reduced: true, size: const Size(568, 280));
      await platform.send('loaded');
      await t.pumpAndSettle();
      expect(find.byTooltip('Drehung starten'), findsOneWidget);
      await t.tap(find.byTooltip('Nächster Ort'));
      await t.pumpAndSettle();
      final first = camera();
      expect(first.last, isFalse);
      await t.dragFrom(const Offset(180, 135), const Offset(120, -74));
      await t.pump();
      expect(camera()[3], isNot(first[3]));
      expect(camera()[4], lessThan(first[4]));
      final zoom = camera()[2];
      final a = await t.startGesture(const Offset(203, 112), pointer: 1);
      final b = await t.startGesture(const Offset(305, 112), pointer: 2);
      for (final d in [25.0, 45.0, 65.0]) {
        await a.moveTo(Offset(203 - d, 112));
        await b.moveTo(Offset(305 + d, 112));
        await t.pump();
      }
      await a.up();
      await b.up();
      expect(camera()[2], greaterThan(zoom));
      await stop(t);
    },
  );

  testWidgets('Low power cadence and retry after native load failure', (
    t,
  ) async {
    await start(t, fast: false);
    expect(platform.frames.last['performanceMode'], isFalse);
    await platform.send('failed');
    await t.pump();
    await t.tap(find.text('Karte neu laden'));
    await t.pumpAndSettle();
    expect(platform.channels, hasLength(2));
    await platform.send('loaded');
    await t.pump();
    final count = platform.frames.length;
    await t.pump(const Duration(milliseconds: 17));
    expect(platform.frames, hasLength(count));
    await t.pump(const Duration(milliseconds: 17));
    expect(platform.frames, hasLength(count + 1));
    await stop(t);
  });

  testWidgets('An unavailable catalog never opens Android map', (t) async {
    await start(t, data: '[]');
    expect(find.text('Die Orte konnten nicht geladen werden.'), findsOneWidget);
    expect(platform.channels, isEmpty);
    await stop(t);
  });

  testWidgets(
    'Every catalog entry is reachable with a valid camera on a head unit',
    (t) async {
      await start(t, reduced: true, fast: false, size: const Size(640, 320));
      await platform.send('loaded');
      await t.pump();
      final poses = <List>[];
      for (final place in places) {
        expect(find.text(place['name']), findsOneWidget);
        final pose = camera();
        expect(pose.take(5), everyElement(isA<double>()));
        expect(pose[2], inInclusiveRange(15.6, 22.5));
        expect(pose[3], place['bearing']);
        expect(pose.last, isFalse);
        poses.add(pose);
        await t.tap(find.byTooltip('Nächster Ort'));
        await t.pump();
      }
      expect(find.text(elphi), findsOneWidget);
      expect(platform.channels, hasLength(1));
      await stop(t);
      // Optional input for the Android contact sheet. Use exactly the cameras
      // sent by the widget, including head-unit insets and zoom constraints.
      final path = Platform.environment['PRIOCAR_TOUR_POSES'];
      if (path != null) File(path).writeAsStringSync(jsonEncode(poses));
    },
  );
}
