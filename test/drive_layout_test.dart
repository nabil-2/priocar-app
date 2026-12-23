import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/main.dart' show PrioCar;

void main() {
  testWidgets(
    'opening and closing a destination keeps the same landscape map',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const device = MethodChannel('priocar/device');
      const shares = MethodChannel('priocar/maps_share');
      final maps = <MethodChannel>[];
      final cameras = <List<Object?>>[];
      final drive = Drive();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 480);
      addTearDown(() {
        tester.view.reset();
        drive.dispose();
        for (final channel in [
          device,
          shares,
          SystemChannels.platform_views,
          ...maps,
        ]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
      messenger.setMockMethodCallHandler(device, (_) async => null);
      messenger.setMockMethodCallHandler(shares, (_) async => null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        final args = call.arguments;
        if (call.method == 'resize') {
          return {'width': args['width'], 'height': args['height']};
        }
        if (call.method != 'create') return null;
        expect(args['viewType'], 'priocar/road');
        final map = MethodChannel("priocar/road/${args['id']}");
        maps.add(map);
        messenger.setMockMethodCallHandler(map, (call) async {
          if (call.method == 'render' && call.arguments['camera'] is List) {
            cameras.add(call.arguments['camera'] as List<Object?>);
          }
          return null;
        });
        return 1;
      });
      drive.example();
      await tester.pumpWidget(PrioCar(drive));
      await tester.pumpAndSettle();
      final surface = find.byType(AndroidView);
      final original = tester.state(surface);
      final width = tester.getSize(surface).width;
      await tester.tap(find.byTooltip('Nordansicht'));
      await tester.pumpAndSettle();

      Future<void> send(String event, Object value) async {
        final road = maps.single;
        await messenger.handlePlatformMessage(
          road.name,
          road.codec.encodeMethodCall(MethodCall(event, value)),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      final zoom = (cameras.last[2] as double) + .75;
      await send('zoom', .75);
      expect(cameras.last[2], closeTo(zoom, 1e-8));
      for (final point in [
        [53.55, 10.01],
        [53.54, 10.02],
      ]) {
        await send('choose', point);
        expect(tester.getSize(surface).width, lessThan(width));
        expect(tester.state(surface), same(original));
        expect(cameras.last.take(2), point);
        expect(cameras.last.last, isTrue);
      }

      await tester.tap(find.byTooltip('Verwerfen'));
      await tester.pumpAndSettle();
      expect(tester.getSize(surface).width, width);
      expect(tester.state(surface), same(original));
      expect(maps, hasLength(1));
      expect(cameras.last.last, isTrue);
      expect(find.text('3D'), findsOneWidget);
      expect(cameras.last[2], closeTo(zoom, 1e-8));
      expect(cameras.last.take(2), [
        drive.here!.latitude,
        drive.here!.longitude,
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
