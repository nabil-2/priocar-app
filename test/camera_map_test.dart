import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/camera_map.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/sheets.dart';

class _Browse extends Drive {
  _Browse() : super(places: PlaceLibrary.memory());

  final data = Completer<CameraIndex>();
  @override
  Future<CameraIndex> fixedCameraCatalog() => data.future;
  bool direct = false;
  bool moving = false;
  @override
  bool get parked => !moving;
  bool ready = true;
  @override
  bool get readyForRoute => ready;
  @override
  DateTime now = DateTime.utc(2026, 12, 24);
  RouteCameraData cached = const RouteCameraData([Camera(hamburg, 'Fest')]);
  Completer<RouteCameraData>? pending;
  @override
  CameraMode get cameraMode => direct ? CameraMode.direct : CameraMode.offline;
  final queries = <(List<double>, bool)>[];
  @override
  Future<RouteCameraData?> routeCameraLookup(
    List<double> bounds, {
    required bool refresh,
  }) async {
    queries.add((bounds, refresh));
    if (pending case final delayed?) return delayed.future;
    return cached;
  }
}

void main() {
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
    'dense overviews remain bounded and zooming in shows every distinct site',
    () {
      final cameras = [
        for (int i = 0; i < 10000; i++)
          Camera(LatLng((i ~/ 100) / 100, (i % 100) / 100), 'Fest'),
      ];
      final view = cameraSites(cameras, [0, 0, 1, 1]);
      expect(view.total, 10000);
      expect(view.sites, hasLength(240));
      final same = Camera(cameras.first.point, 'Mobil', mobile: true);
      final close = cameraSites([...cameras.take(17), same], [0, 0, 1, 1]);
      expect(close.total, 17);
      expect(close.sites, hasLength(17));
      expect(close.sites.first, same);
    },
  );

  for (final direct in [false, true]) {
    testWidgets(
      'map browses local sites without moving GPS, starting a route or changing consent (direct=$direct)',
      (t) async {
        final drive = _Browse()..direct = direct;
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
          MaterialApp(theme: driveTheme(), home: CameraMapPage(drive)),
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
        await signal('bounds', [52, 12, 53, 14, 12]);
        await signal('bounds', [53, 9, 54, 10, 12]);
        if (!direct) {
          drive.data.complete(
            CameraIndex(const [
              Camera(LatLng(52.5, 13), 'Berlin'),
              Camera(hamburg, 'Hier'),
            ]),
          );
          await t.pumpAndSettle();
          expect(drive.queries, isEmpty);
        } else {
          expect(drive.queries.last.$1, [53, 9, 54, 10]);
          expect(drive.queries.last.$2, isFalse);
        }
        expect(find.textContaining('1 Standort'), findsOneWidget);
        final pins = frames.last['pins'] as List;
        expect((pins.single as List).skip(1).take(2), [
          hamburg.latitude,
          hamburg.longitude,
        ]);
        await t.pumpWidget(
          MaterialApp(
            theme: driveTheme(Brightness.dark),
            home: CameraMapPage(drive),
          ),
        );
        await t.pumpAndSettle();
        expect(appearances, [true]);
        expect(frames.where((f) => f.containsKey('camera')), hasLength(1));
        drive.moving = true;
        drive.notifyListeners();
        await t.pump();
        final stoppedAt = drive.queries.length;
        await signal('bounds', [53, 9, 54, 10, 12]);
        expect(frames.last['pins'], isEmpty);
        expect(find.textContaining('Nur im Stand'), findsOneWidget);
        expect(drive.queries, hasLength(stoppedAt));
        drive.moving = false;
        drive.notifyListeners();
        await t.pump();
        expect(frames.last['pins'], hasLength(1));
        if (direct) {
          drive.cached = RouteCameraData(
            const [
              Camera(hamburg, 'Fest'),
              Camera(hamburg, 'Mobil', mobile: true),
            ],
            mobile: drive.now.subtract(const Duration(minutes: 9, seconds: 58)),
          );
          String icon() =>
              ((frames.last['pins'] as List).single as List)[3] as String;
          await signal('bounds', [53, 9, 54, 10, 12]);
          expect(icon(), 'mobile');
          await t.pump(const Duration(seconds: 2));
          expect(icon(), 'camera');
          final delayed = drive.pending = Completer<RouteCameraData>();
          await signal('bounds', [53, 9, 54, 10, 12]);
          drive.ready = false;
          drive.notifyListeners();
          await t.pump();
          expect(frames.last['pins'], isEmpty);
          expect(find.textContaining('Warte auf GPS'), findsOneWidget);
          drive.pending = null;
          drive.now = drive.now.add(const Duration(seconds: 3));
          drive.ready = true;
          drive.notifyListeners();
          await t.pump();
          expect(icon(), 'camera');
          delayed.complete(
            RouteCameraData(const [
              Camera(hamburg, 'Mobil', mobile: true),
            ], mobile: drive.now),
          );
          await t.pump();
          expect(icon(), 'camera');
          drive.demo = true;
          drive.notifyListeners();
          await t.pump();
          expect(frames.last['pins'], isEmpty);
          drive.demo = false;
          drive.notifyListeners();
          await t.pump();
        }
        await signal('bounds', [25, -90, 57, 90, 4]);
        expect(frames.last['pins'], isEmpty);
        expect(find.textContaining('heranzoomen'), findsOneWidget);
        expect(drive.warnings, isFalse);
        expect(drive.here, isNull);
        expect(drive.route, isNull);
        drive.cached = RouteCameraData(const [
          Camera(hamburg, 'Mobil', mobile: true),
        ], mobile: drive.now);
        await signal('bounds', [53, 9, 54, 10, 12]);
        expect(frames.last['pins'], hasLength(1));
        await signal('failed');
        expect(find.byType(AndroidView), findsNothing);
        expect(find.text('Karte neu laden'), findsOneWidget);
        expect(find.textContaining('1 Standort'), findsNothing);
        final attempts = drive.queries.length;
        await t.pump(const Duration(minutes: 11));
        expect(drive.queries, hasLength(attempts));
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
