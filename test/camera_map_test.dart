import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/map_layers.dart';
import 'package:priobike/drive/camera_viewport.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/sheets.dart';

class _Browse extends Drive {
  _Browse() : super(places: PlaceLibrary.memory());

  final data = Completer<CameraIndex>();
  bool missingAsset = false;
  @override
  Future<CameraIndex> fixedCameraCatalog() {
    if (missingAsset) throw FlutterError('Missing fixed camera asset');
    return data.future;
  }

  bool enabled = true;
  @override
  bool get warnings => enabled;
  @override
  void setWarnings(bool enabled, {CameraMode mode = CameraMode.offline}) {
    this.enabled = enabled;
    direct = enabled && mode == CameraMode.direct;
    notifyListeners();
  }

  bool direct = false;
  bool moving = false;
  @override
  bool get parked => !moving;
  bool installed = false;
  @override
  bool get supportsDirect => installed;
  @override
  DateTime now = DateTime.utc(2026, 12, 24);
  CameraMapData? cached = CameraMapData(_site);
  Completer<CameraMapData?>? pending;
  @override
  CameraMode get cameraMode => direct ? CameraMode.direct : CameraMode.offline;
  final queries = <(List<double>, bool)>[];
  @override
  Future<CameraMapData?> cameraMapLookup(List<double> bounds) async {
    queries.add((bounds, browseMobile));
    if (pending case final delayed?) return delayed.future;
    return cached;
  }
}

final _site = Float64List.fromList([hamburg.latitude, hamburg.longitude]);

void main() {
  testWidgets('one accessible switch in settings and no separate browser', (
    tester,
  ) async {
    final drive = _Browse();
    addTearDown(drive.dispose);
    await tester.pumpWidget(
      MaterialApp(theme: driveTheme(), home: SettingsPage(drive)),
    );
    final button = find.text('Blitzer auf der Karte');
    await tester.scrollUntilVisible(button, 190);
    await tester.pumpAndSettle();
    final node = tester.getSemantics(button);
    expect(node.rect.height, greaterThanOrEqualTo(48));
    expect(node.label, contains('Blitzer auf der Karte'));
    expect(find.text('Blitzer auf Karte ansehen'), findsNothing);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(drive.warnings, isFalse);
  });

  test(
    'viewport crosses the date line, includes its edges and excludes other longitudes',
    () {
      final catalog = CameraIndex([
        for (final p in const [
          LatLng(0, 170),
          LatLng(1, -178),
          LatLng(1, -100),
          LatLng(2, 175),
          LatLng(3, -170),
          LatLng(4, -175),
        ])
          Camera(p, 'Fest'),
      ]);
      for (final end in [-170.0, 190.0]) {
        final rows = catalog.inBounds(0, 170, 3, end);
        expect(rows.map((c) => c.point.longitude), [170, -178, 175, -170]);
      }
      expect(catalog.inBounds(1, -180, 2, 180).length, 3);
    },
  );

  test(
    'dense views keep every site at its exact point with no zoom cutoff',
    () {
      final points = Float64List.fromList([
        for (int i = 0; i < 10000; i++) ...[(i ~/ 100) / 100, (i % 100) / 100],
      ]);
      for (final zoom in [2.0, 9.0, 13.0]) {
        final view = cameraSites((
          osm: points,
          region: [0, 0, 1, 1, zoom],
          local: CameraMapData(
            Float64List.fromList([.56, .87, .78, .901, 5, 6]),
            reports: Float64List.fromList([.56, .87, .55, .56, .56, .87]),
          ),
        ));
        expect(view.all.total, 10001);
        expect(view.all.mobile, 2);
        expect(view.all.pins, isEmpty);
        final features = jsonDecode(view.all.dots!)['features'] as List;
        expect(features, hasLength(2));
        final fixed = features.first['geometry']['coordinates'] as List;
        expect(fixed, hasLength(10001));
        for (int i = 0; i < 10000; i++) {
          if (fixed[i][0] != points[2 * i + 1] ||
              fixed[i][1] != points[2 * i]) {
            fail('Changed coordinates at $i');
          }
        }
        expect(fixed.last, [.901, .78]);
        expect(features.last['geometry']['coordinates'], [
          [.87, .56],
          [.56, .55],
        ]);
        expect(jsonDecode(view.fixed.dots!)['features'], [features.first]);
      }
    },
  );

  test(
    'unwrapped viewport shares a date-line marker and rejects bad coordinates',
    () {
      final selection = cameraSites((
        osm: Float64List.fromList([5, 180, 5, -180, 5, -177, 6, 170, 15, 162]),
        region: [5, 170, 15, 190, 12],
        local: CameraMapData(
          Float64List.fromList([7, -170, 5, double.nan, 7, 182]),
          reports: Float64List.fromList([5, 180, 15, 175, 16, -175]),
        ),
      ));
      expect(selection.fixed.total, 4);
      expect(selection.all.total, 5);
      expect(selection.all.pins, hasLength(5));
      expect(selection.all.mobile, 2);
      expect(selection.fixed.pins.first[3], 'camera');
      expect(selection.all.pins.last[3], 'mobile');
    },
  );

  test('overlapping camera pins keep exact sites and separate when zoomed', () {
    CameraView view(double zoom) => cameraSites((
      osm: Float64List.fromList([53.55, 9.95, 53.55, 9.9503, 53.58, 9.99]),
      region: [53.0, 9.0, 54.0, 10.0, zoom],
      local: CameraMapData(
        Float64List(0),
        reports: Float64List.fromList([53.55, 9.9503]),
      ),
    ));
    final near = view(12);
    expect(near.all.pins.map((row) => row[4]), [0, 1, 2]);
    expect(near.all.pins.last[3], 'mobile');
    expect(near.fixed.pins.map((row) => row[4]), [2, 0, 1]);
    expect(view(19).all.pins.map((row) => row[4]), [1, 1, 1]);
    expect(near.all.pins.map((row) => row[2]), [9.95, 9.99, 9.9503]);
  });

  for (final (installed, direct, missing) in [
    (false, false, false),
    (true, false, false),
    (true, true, false),
    (true, false, true),
  ]) {
    testWidgets(
      'map browses local sites without moving GPS, starting a route or changing consent (installed=$installed, direct=$direct, missing=$missing)',
      (t) async {
        final drive = _Browse()
          ..installed = installed
          ..missingAsset = missing
          ..direct = direct;
        final messenger = t.binding.defaultBinaryMessenger;
        late MethodChannel channel;
        final frames = <Map>[];
        final appearances = <bool>[];
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
          call,
        ) async {
          if (call.method == 'resize') return call.arguments;
          if (call.method != 'create') return null;
          final params = call.arguments as Map;
          final creation =
              const StandardMessageCodec().decodeMessage(
                    ByteData.sublistView(params["params"] as Uint8List),
                  )
                  as Map;
          expect(creation['watchBounds'], isTrue);
          channel = MethodChannel("priocar/road/${params['id']}");
          messenger.setMockMethodCallHandler(channel, (event) async {
            if (event.method == 'render') frames.add(event.arguments as Map);
            if (event.method == 'appearance') {
              appearances.add(event.arguments as bool);
            }
            return null;
          });
          return 1;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            SystemChannels.platform_views,
            null,
          );
          messenger.setMockMethodCallHandler(channel, null);
          drive.dispose();
        });
        await t.pumpWidget(
          MaterialApp(
            theme: driveTheme(),
            home: Scaffold(
              body: RoadMap(drive, (_) => fail("unexpected location change")),
            ),
          ),
        );
        await t.pump();
        await t.pump();
        Future<void> signal(String event, [List<double>? args]) async {
          await messenger.handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(event, args)),
            (_) {},
          );
          await t.pump();
        }

        await signal('loaded');
        String? status() =>
            t.widget<MapLayers>(find.byType(MapLayers)).cameraStatus?.value;
        await signal('bounds', [1, 0, double.nan, 2, 14]);
        await signal('bounds', [7, 0, 3, 5, 14]);
        expect(drive.queries, isEmpty);
        await signal('bounds', [52, 12, 53, 14, 12]);
        await signal('bounds', [53, 9, 54, 10, 12]);
        drive.data.complete(
          CameraIndex(const [
            Camera(LatLng(52.5, 13), 'Berlin'),
            Camera(hamburg, 'Hier'),
          ]),
        );
        await t.pumpAndSettle();
        if (missing) {
          expect(status(), contains('OpenStreetMap nicht verfügbar'));
          expect(status(), contains('Blitzer.de'));
          expect(frames.last['cameraPins'], hasLength(1));
          drive.missingAsset = false;
          await t.pump(const Duration(seconds: 30));
          await t.pumpAndSettle();
        }
        if (!installed) {
          expect(drive.queries, isEmpty);
        } else {
          expect(drive.queries.last.$1, [53, 9, 54, 10]);
          expect(drive.queries.last.$2, direct);
          expect(status(), contains('OpenStreetMap + Blitzer.de'));
        }
        expect(status(), contains('1 Standort'));
        final initialQueries = drive.queries.length;
        await t.pump(const Duration(seconds: 30));
        expect(drive.queries.length, initialQueries + (direct ? 1 : 0));
        final pins = frames.last['cameraPins'] as List;
        expect((pins.single as List).skip(1).take(2), [
          hamburg.latitude,
          hamburg.longitude,
        ]);
        await t.pumpWidget(
          MaterialApp(
            theme: driveTheme(Brightness.dark),
            home: Scaffold(
              body: RoadMap(drive, (_) => fail("unexpected location change")),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(appearances, [true]);
        expect(frames.where((f) => f.containsKey('camera')), hasLength(1));
        // Vehicle motion and a layer update must not erase the existing map.
        drive.moving = true;
        drive.notifyListeners();
        await signal('bounds', [53, 9, 54, 10, 12]);
        expect(frames.last['cameraPins'], hasLength(1));
        expect(frames.last.containsKey('camera'), isFalse);
        expect(frames.last.containsKey('pins'), isFalse);
        drive.moving = false;
        drive.notifyListeners();
        await t.pump();
        if (installed) {
          drive.cached = CameraMapData(
            Float64List.fromList([53.55, 9.98, 53.66, 10.01]),
          );
          await signal('bounds', [53, 9, 54, 10, 12]);
          expect(frames.last['cameraPins'], hasLength(2));
          expect(status(), contains('2 Standorte'));
          drive.cached = null;
          await signal('bounds', [53, 9, 54, 10, 12]);
          expect(frames.last['cameraPins'], hasLength(1));
          expect(status(), contains('Blitzer.de nicht verfügbar'));
          drive.cached = CameraMapData(_site);
        }
        if (direct) {
          drive.cached = CameraMapData(
            _site,
            reports: _site,
            mobile: drive.now.subtract(const Duration(minutes: 9, seconds: 58)),
          );
          String icon() =>
              ((frames.last['cameraPins'] as List).single as List)[3] as String;
          await signal('bounds', [53, 9, 54, 10, 12]);
          expect(icon(), 'mobile');
          expect(status(), contains('1 mobil'));
          await t.pump(const Duration(seconds: 2));
          expect(icon(), 'camera');
          final delayed = drive.pending = Completer<CameraMapData?>();
          await signal('bounds', [53, 9, 54, 10, 12]);
          drive.direct = false;
          drive.notifyListeners();
          await t.pump();
          expect(frames.last['cameraPins'], isEmpty);
          drive.pending = null;
          drive.now = drive.now.add(const Duration(seconds: 3));
          delayed.complete(
            CameraMapData(_site, reports: _site, mobile: drive.now),
          );
          await t.pump();
          expect(icon(), 'camera');
          drive.direct = true;
          drive.demo = true;
          drive.notifyListeners();
          await signal('bounds', [53, 9, 54, 10, 12]);
          expect(icon(), 'camera');
          expect(drive.queries.last.$2, isFalse);
          drive.demo = false;
          drive.notifyListeners();
          await t.pump();
        }
        await signal('bounds', [25, -90, 57, 90, 4]);
        expect(frames.last['cameraPins'], isEmpty);
        expect(frames.last['cameraDots'], isA<String>());
        expect(status(), contains('2 Standorte'));
        await signal('bounds');
        expect(frames.last['cameraDots'], isNull);
        expect(status(), contains('zoomen'));
        final globeQueries = drive.queries.length;
        await t.pump(const Duration(minutes: 2));
        expect(drive.queries.length, globeQueries);
        await signal('bounds', [25, -90, 57, 90, 4]);
        expect(frames.last['cameraDots'], isA<String>());
        expect(status(), contains('2 Standorte'));
        expect(drive.warnings, isTrue);
        expect(drive.here, isNull);
        expect(drive.route, isNull);
        drive.cached = CameraMapData(_site, reports: _site, mobile: drive.now);
        await signal('bounds', [53, 9, 54, 10, 12]);
        expect(frames.last['cameraPins'], hasLength(1));
        expect(frames.last['cameraDots'], isNull);
        final android = t.element(find.byType(AndroidView));
        final beforeToggle = frames
            .where((f) => f.containsKey("camera"))
            .length;
        await t.tap(find.byTooltip('Kartenebenen'));
        await t.pumpAndSettle();
        expect(find.textContaining('1 Standort'), findsNothing);
        await t.tap(find.byTooltip('Datenstand'));
        await t.pumpAndSettle();
        expect(find.textContaining('1 Standort'), findsOneWidget);
        await t.tap(find.byTooltip('Blitzer'));
        await t.pumpAndSettle();
        expect(drive.warnings, isFalse);
        expect(frames.last['cameraPins'], isEmpty);
        expect(frames.last['cameraDots'], isNull);
        final parkedQueries = drive.queries.length;
        await signal('bounds', [53, 9, 54, 10, 12]);
        await t.pump(const Duration(minutes: 1));
        expect(drive.queries.length, parkedQueries);
        await t.tap(find.byTooltip('Kartenebenen'));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Blitzer'));
        await t.pumpAndSettle();
        expect(find.text('Blitzer einblenden?'), findsOneWidget);
        expect(drive.warnings, isFalse);
        await t.ensureVisible(find.text('Nur Offline-Karte'));
        await t.tap(find.text('Nur Offline-Karte'));
        await t.pumpAndSettle();
        expect(drive.warnings, isTrue);
        expect(drive.browseMobile, isFalse);
        expect((frames.last['cameraPins'] as List).single[3], 'camera');
        expect(t.element(find.byType(AndroidView)), same(android));
        expect(
          frames.where((f) => f.containsKey('camera')),
          hasLength(beforeToggle),
        );
        await signal('failed');
        expect(find.byType(MapAttribution), findsOneWidget);
        expect(t.element(find.byType(AndroidView)), same(android));
        expect(find.text('Karte neu laden'), findsOneWidget);
        expect(find.textContaining('1 Standort'), findsNothing);
        expect(frames.last['cameraPins'], isEmpty);
        final attempts = drive.queries.length;
        await signal('bounds', [53, 9, 54, 10, 12]);
        await t.pump(const Duration(minutes: 11));
        expect(drive.queries, hasLength(attempts));
        drive.setWarnings(false);
        drive.setTraffic(true);
        await t.pump();
        expect(frames.last['traffic'], isTrue);
        await signal('loaded');
        expect(find.text('Karte neu laden'), findsNothing);
        expect(t.element(find.byType(AndroidView)), same(android));
        expect(drive.queries, hasLength(attempts));
        drive.setWarnings(true);
        await t.pump();
        expect(frames.last['cameraPins'], hasLength(1));
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
