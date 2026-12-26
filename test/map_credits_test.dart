import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/aerial_sources.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:priobike/drive/route.dart';

class _Drive extends Drive {
  _Drive() : super(places: PlaceLibrary.memory());

  @override
  bool get located => here != null;
  @override
  bool tomTom = false;

  void fix(double speed) {
    here = LatLng(53.5 + speed / 100000, 10.1);
    kmh = speed;
    accuracy = 4;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const launcher = MethodChannel('plugins.flutter.io/url_launcher');
  late _Drive drive;
  final road = <MethodChannel>[];
  final launched = <String>[];
  final tiles = find.text('© OpenMapTiles');
  final osm = find.text('© OpenStreetMap');
  final center = find.byTooltip('Zentrieren');

  setUp(() {
    drive = _Drive();
    messenger.setMockMethodCallHandler(launcher, (call) async {
      expect(call.method, 'launch');
      launched.add((call.arguments as Map)['url'] as String);
      return true;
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
      expect(data['viewType'], 'priocar/road');
      final channel = MethodChannel("priocar/road/${data['id']}");
      road.add(channel);
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      return data['hybrid'] == true ? null : 1;
    });
  });
  tearDown(() {
    drive.dispose();
    for (final channel in [launcher, SystemChannels.platform_views, ...road]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    road.clear();
    launched.clear();
  });

  Future<void> start(WidgetTester t, {Size size = const Size(380, 420)}) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: drive,
            builder: (_, _) => RoadMap(drive, (_) {}),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> signal(WidgetTester t, String event, [Object? data]) async {
    final channel = road.last;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(event, data)),
      (_) {},
    );
    await t.pump();
  }

  test('all land services carry a source, active year and licence', () {
    final rows = aerialSources(2027);
    final services = rows.where((row) => row.$3.endsWith('GetCapabilities'));
    expect(services, hasLength(15));
    expect(
      services.map((row) => Uri.parse(row.$3).host).toSet(),
      hasLength(15),
    );
    expect(services.every((row) => row.$3.startsWith('https://')), isTrue);
    final credits = rows.map((row) => row.$2).join(' ');
    for (final name in [
      'Geoportal Berlin',
      'LGLN (2027)',
      'GeoBasis-DE/M-V 2027',
      'LVermGeo SH/CC BY 4.0',
      '© BKG (2026)',
      'dl-de/zero-2-0',
      'dl-de/by-2-0',
    ]) {
      expect(credits, contains(name));
    }
  });

  testWidgets(
    'aerial credits follow the visible surface only in satellite mode',
    (t) async {
      drive.fix(15);
      await start(t, size: const Size(370, 600));
      await signal(t, 'loaded');
      await signal(t, 'aerialCredit', 'Late state');
      expect(find.textContaining('Late state'), findsNothing);
      drive.setBaseMap(BaseMap.satellite);
      await t.pumpAndSettle();
      await signal(t, 'aerialCredit', 'GeoSN');
      await t.pump(const Duration(seconds: 7));
      expect(find.textContaining('GeoSN'), findsOneWidget);
      await signal(t, 'aerialCredit', 'LGLN');
      expect(find.textContaining('GeoSN'), findsNothing);
      expect(find.textContaining('LGLN'), findsOneWidget);
      await t.tap(find.textContaining('LGLN'));
      await t.pumpAndSettle();
      expect(find.text('Luftbilder · Berlin und Brandenburg'), findsOneWidget);
      await t.tap(find.byTooltip('Schließen'));
      await t.pumpAndSettle();
      expect(find.text('Kartendaten und Lizenzen'), findsNothing);
      drive.setBaseMap(BaseMap.standard);
      await t.pumpAndSettle();
      await signal(t, 'aerialCredit', 'GeoSN');
      expect(find.textContaining('GeoSN'), findsNothing);
      expect(find.textContaining('LGLN'), findsNothing);
      expect(road, hasLength(1));
      expect(launched, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'traffic status follows the active source and never enables a paid API',
    (t) async {
      await start(t, size: const Size(370, 600));
      await signal(t, 'loaded');
      await t.tap(find.byTooltip('Kartenebenen'));
      await t.pumpAndSettle();
      await t.tap(find.text('Verkehrslage'));
      await t.pumpAndSettle();
      expect(drive.showTraffic, isTrue);
      expect(drive.tomTom, isFalse);
      for (final (state, text) in [
        ('loading', 'werden geladen'),
        ('zoom', 'näher'),
        ('region', 'keine offene'),
        ('empty', 'Keine aktuellen'),
        ('old', 'zu alt'),
        ('unavailable', 'automatisch erneut'),
      ]) {
        await signal(t, 'trafficState', [state, null, 0, 0]);
        await t.pumpAndSettle();
        expect(drive.trafficDetail, contains(text));
        expect(find.text(drive.trafficDetail), findsOneWidget);
      }
      final stamp = DateTime(2026, 12, 26, 17, 15).millisecondsSinceEpoch;
      await signal(t, 'trafficState', ['ready', 'Köln', 1, stamp]);
      expect(drive.trafficDetail, contains('1 Abschnitt im Abrufgebiet'));
      expect(drive.trafficDetail, contains('Datenabruf 17:15 Uhr'));
      await signal(t, 'trafficState', ['ready', 'Hamburg', 2993, stamp]);
      expect(drive.trafficDetail, contains('2993 Abschnitte'));
      expect(drive.trafficDetail, contains('17:15 Uhr'));
      await signal(t, 'trafficState', ['cached', 'Hamburg', 2993, stamp]);
      expect(drive.trafficDetail, contains('fehlgeschlagen'));
      await signal(t, 'trafficState', ['ready', 'unknown', 0, -1]);
      expect(drive.trafficStatus?.state, 'cached');
      await t.tap(find.text('Verkehrslage'));
      await t.pumpAndSettle();
      expect(drive.trafficStatus, isNull);
      await signal(t, 'trafficState', ['ready', 'Hamburg', 100, stamp]);
      drive.setTraffic(true);
      expect(drive.trafficStatus, isNull);
      drive.offlineMode = true;
      await signal(t, 'trafficState', ['ready', 'Hamburg', 100, stamp]);
      expect(drive.trafficStatus, isNull);
      expect(drive.trafficDetail, 'Nur online verfügbar');
      drive.offlineMode = false;
      drive.tomTom = true;
      await signal(t, 'trafficState', ['empty', null, 0, 0]);
      expect(drive.trafficDetail, contains('TomTom'));
      expect(drive.trafficStatus, isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a second viewport has its own area, keeping the main measurement in settings',
    (t) async {
      drive.setTraffic(true);
      await start(t, size: const Size(370, 600));
      await signal(t, 'loaded');
      final stamp = DateTime(2026, 12, 26, 17, 15).millisecondsSinceEpoch;
      await signal(t, 'trafficState', ['ready', 'Hamburg', 2993, stamp]);
      expect(drive.trafficDetail, contains('Hamburg'));
      final navigator = Navigator.of(t.element(find.byType(RoadMap)));
      navigator.push<void>(
        MaterialPageRoute(
          builder: (context) => Scaffold(body: RoadMap(drive, (_) {})),
        ),
      );
      await t.pumpAndSettle();
      expect(road, hasLength(2));
      await signal(t, 'loaded');
      await signal(t, 'trafficState', ['region', null, 0, 0]);
      expect(find.textContaining('Verkehr Hamburg'), findsNothing);
      expect(find.textContaining('keine Abdeckung'), findsOneWidget);
      await t.tap(find.byTooltip('Kartenebenen'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('keine offene Verkehrsquelle'),
        findsOneWidget,
      );
      await signal(t, 'trafficState', ['ready', 'Bordeaux', 15, stamp]);
      await t.pumpAndSettle();
      expect(find.textContaining('Bordeaux · 15 Abschnitte'), findsOneWidget);
      expect(drive.trafficDetail, contains('Hamburg'));
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      navigator.pop();
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Kartenebenen'));
      await t.pumpAndSettle();
      expect(find.textContaining('Hamburg · 2993 Abschnitte'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'ready starts one five-second display that survives GPS changes and repeated loaded events',
    (t) async {
      await start(t);
      await t.pump(const Duration(seconds: 6));
      expect(tiles, findsNothing);
      expect(osm, findsNothing);
      final button = t.getCenter(center);
      await signal(t, 'loaded');
      expect(tiles, findsOneWidget);
      expect(osm, findsOneWidget);
      expect(find.text('OpenFreeMap'), findsNothing);
      final position = t.getCenter(tiles);
      await t.pump(const Duration(seconds: 3));
      drive.fix(15);
      await t.pump();
      await signal(t, 'loaded');
      drive.fix(16);
      await t.pump(const Duration(milliseconds: 1999));
      expect(t.getCenter(tiles), position);
      expect(t.getCenter(center), button);
      expect(tiles.hitTestable(), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1));
      expect(tiles, findsOneWidget);
      expect(tiles.hitTestable(), findsNothing);
      await t.pumpAndSettle();
      expect(tiles, findsNothing);
      expect(osm, findsNothing);
      expect(t.getCenter(center), button);
      drive.fix(17);
      await signal(t, 'loaded');
      expect(tiles, findsNothing);
      expect(road, hasLength(1));
    },
  );

  testWidgets(
    'both initial credits link directly and leave map buttons usable on a short map',
    (t) async {
      drive.fix(18);
      await start(t, size: const Size(320, 110));
      await signal(t, 'loaded');
      expect(center.hitTestable(), findsOneWidget);
      await t.tap(tiles);
      await t.pump();
      await t.tap(osm);
      await t.pump();
      expect(launched, ['https://openmaptiles.org/', copyrightUrl]);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 6));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'layer picker, two direct overview actions and fading traffic credits share a small map',
    (t) async {
      drive.fix(18);
      drive.route = DriveRoute.fromOsrm({
        'code': 'Ok',
        'routes': [
          {
            'geometry': {
              'coordinates': [
                [10.1, 53.5],
                [10.2, 53.55],
              ],
            },
          },
        ],
      });
      final route = drive.route;
      drive.setTraffic(true);
      await start(t, size: const Size(320, 220));
      await signal(t, 'loaded');
      expect(find.text(drive.layerCredit!), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.text(drive.layerCredit!), findsNothing);
      for (final name in [
        'Gesamte Route',
        'Restliche Route',
        'Zurück zur Navigation',
        'Kartenebenen',
      ]) {
        await t.tap(find.byTooltip(name));
        await t.pumpAndSettle();
      }
      await t.tap(find.byTooltip('Satellit'));
      await t.pumpAndSettle();
      expect(drive.baseMap, BaseMap.satellite);
      await t.tap(find.byTooltip('Gelände'));
      await t.pumpAndSettle();
      expect(drive.baseMap, BaseMap.terrain);
      await t.tap(find.byTooltip('3D-Gebäude'));
      await t.pumpAndSettle();
      expect(drive.buildings3d, isFalse);
      expect(drive.route, same(route));
      expect(road, hasLength(1));
      await t.tap(find.byTooltip('Kartendaten und Lizenzen'));
      await t.pumpAndSettle();
      expect(find.text('Kartendaten und Lizenzen'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('compass and both route actions stay vertical across overview, '
      'return, rotation and small map layouts', (t) async {
    drive.fix(18);
    drive.route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [10.1, 53.5],
              [10.2, 53.5],
            ],
          },
        },
      ],
    });
    await start(t);
    List<dynamic>? lastCamera;
    messenger.setMockMethodCallHandler(road.last, (call) async {
      if (call.method == 'render') {
        final camera = (call.arguments as Map)['camera'];
        if (camera is List) lastCamera = camera;
      }
      return null;
    });
    await signal(t, 'loaded');
    final north = find.byTooltip('Nach Norden ausrichten');
    final all = find.byTooltip('Gesamte Route');
    final rest = find.byTooltip('Restliche Route');
    for (final size in [
      const Size(390, 424),
      const Size(320, 220),
      const Size(720, 194),
      const Size(360, 640),
    ]) {
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final x = t.getCenter(north).dx;
      for (final tap in [
        rest,
        all,
        rest,
        find.byTooltip('Zurück zur Navigation'),
      ]) {
        for (final button in [north, all, rest]) {
          expect(button.hitTestable(), findsOneWidget);
          expect(t.getCenter(button).dx, x);
        }
        expect(t.getCenter(all).dy - t.getCenter(north).dy, 48);
        expect(t.getCenter(rest).dy - t.getCenter(all).dy, 48);
        await t.tap(tap);
        await t.pumpAndSettle();
        if (tap == all && size.width == 320) {
          final camera = lastCamera!;
          final scale = 256 * math.pow(2, camera[2] as double) / 360;
          final end = size.width / 2 + (10.2 - (camera[1] as double)) * scale;
          expect(end, lessThan(t.getTopLeft(north).dx - 10));
        }
        expect(t.takeException(), isNull);
      }
    }
    expect(road, hasLength(1));
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a short route view leaves a readable TomTom attribution slot', (
    t,
  ) async {
    drive.fix(18);
    drive.tomTom = true;
    drive.setTraffic(true);
    drive.route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [10.1, 53.5],
              [10.2, 53.55],
            ],
          },
        },
      ],
    });
    await start(t, size: const Size(320, 80));
    await signal(t, 'loaded');
    await t.pump(const Duration(seconds: 6));
    final credit = find.text(drive.layerCredit!);
    expect(credit.hitTestable(), findsOneWidget);
    expect(t.getRect(credit).width, greaterThan(78));
    expect(t.getTopLeft(credit).dy, greaterThan(t.getBottomLeft(center).dy));
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'a manual reload starts a fresh display on the replacement map only',
    (t) async {
      await start(t);
      await signal(t, 'loaded');
      await t.pump(const Duration(seconds: 4));
      await signal(t, 'failed');
      await t.tap(find.text('Karte neu laden'));
      await t.pumpAndSettle();
      expect(road, hasLength(2));
      expect(tiles, findsNothing);
      await signal(t, 'loaded');
      await t.pump(const Duration(seconds: 2));
      expect(tiles, findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      expect(tiles, findsNothing);
    },
  );

  testWidgets(
    'credits sheet keeps all source and license links accessible in a small window',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 360));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMapCredits(context),
                child: const Text('Kartenquellen'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Kartenquellen'));
      await t.pumpAndSettle();
      expect(find.text('Kartendaten und Lizenzen'), findsOneWidget);
      for (final label in [
        '© OpenMapTiles',
        'CC BY 4.0',
        credits,
        'OpenFreeMap',
      ]) {
        final target = find.text(label);
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }
      expect(launched, [
        'https://openmaptiles.org/',
        'https://creativecommons.org/licenses/by/4.0/',
        copyrightUrl,
        'https://openfreemap.org/',
      ]);
      final close = find.byTooltip('Schließen');
      await t.ensureVisible(close);
      await t.pumpAndSettle();
      await t.tap(close);
      await t.pumpAndSettle();
      expect(find.text('Kartendaten und Lizenzen'), findsNothing);
    },
  );
}
