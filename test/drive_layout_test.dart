import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/maneuver.dart';
import 'package:priobike/main.dart' show PrioCar;

void main() {
  testWidgets(
    'map fills the window, only controls avoid cutouts and the home handle',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final (size, padding, wide, navigation) in [
        (
          const Size(375, 816),
          const EdgeInsets.only(top: 36, bottom: 24),
          false,
          false,
        ),
        (
          const Size(816, 375),
          const EdgeInsets.fromLTRB(48, 24, 0, 24),
          false,
          false,
        ),
        (
          const Size(816, 375),
          const EdgeInsets.fromLTRB(0, 24, 48, 22),
          true,
          true,
        ),
        (
          const Size(816, 375),
          const EdgeInsets.fromLTRB(48, 28, 0, 24),
          true,
          true,
        ),
        (
          const Size(816, 375),
          const EdgeInsets.fromLTRB(48, 24, 48, 0),
          true,
          true,
        ),
        (
          const Size(360, 680),
          const EdgeInsets.only(top: 28, bottom: 48),
          false,
          true,
        ),
      ]) {
        tester.view.physicalSize = size;
        final surface = GlobalKey(),
            control = GlobalKey(),
            buttons = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: padding,
                viewPadding: padding,
              ),
              child: Scaffold(
                body: DriveLayout(
                  wide: wide,
                  navigating: navigation,
                  hasPanel: navigation,
                  header: navigation
                      ? const SafeArea(
                          bottom: false,
                          child: SizedBox(height: 72),
                        )
                      : const SizedBox.shrink(),
                  map: ColoredBox(
                    key: surface,
                    color: Colors.green,
                    child: SafeArea(child: SizedBox.expand(key: control)),
                  ),
                  panel: (_) => SizedBox(
                    key: buttons,
                    height: 80,
                    width: double.infinity,
                  ),
                ),
              ),
            ),
          ),
        );
        final map = tester.getRect(find.byKey(surface));
        final safe = padding.deflateRect(Offset.zero & size);
        expect(map.left, 0);
        if (!navigation) expect(map, Offset.zero & size);
        if (wide) {
          expect(map.bottom, size.height);
          expect(map.top, 0);
        }
        if (!wide) expect(map.right, size.width);
        final content = tester.getRect(find.byKey(control));
        expect(content, safe.intersect(map));
        if (navigation) {
          final actions = tester.getRect(find.byKey(buttons));
          expect(actions, safe.intersect(actions));
          expect(actions.overlaps(map), isFalse);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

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
      tester.view.padding = const FakeViewPadding(
        left: 42,
        top: 24,
        bottom: 22,
        right: 12,
      );
      tester.view.viewPadding = tester.view.padding;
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
          expect(args['width'], greaterThan(0));
          expect(args['height'], greaterThan(0));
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
      expect(width, 800);
      expect(tester.getTopLeft(surface), Offset.zero);
      expect(tester.getTopLeft(find.text('Ziel suchen')).dx, greaterThan(42));
      expect(
        tester.getBottomRight(find.byTooltip('Kartenebenen')).dx,
        lessThan(788),
      );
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
      tester.view.padding = const FakeViewPadding(
        left: 12,
        top: 24,
        bottom: 22,
        right: 42,
      );
      tester.view.viewPadding = tester.view.padding;
      await tester.pumpAndSettle();
      expect(tester.state(surface), same(original));
      expect(tester.getSize(surface).width, width);
      expect(cameras.last[2], closeTo(zoom, 1e-8));
      expect(
        tester.getBottomRight(find.byTooltip('Kartenebenen')).dx,
        lessThan(758),
      );
      for (final point in [
        [53.55, 10.01],
        [53.54, 10.02],
      ]) {
        await send('choose', point);
        expect(tester.getSize(surface).width, lessThan(width));
        expect(tester.getTopLeft(surface), Offset.zero);
        expect(tester.getSize(surface).height, 480);
        expect(
          tester.getTopRight(find.byTooltip('Verwerfen')).dx,
          lessThanOrEqualTo(788),
        );
        expect(tester.state(surface), same(original));
        expect(cameras.last.take(2), point);
        expect(cameras.last.last, isTrue);
      }

      // Android shrinks the activity during the Home gesture. A native
      // picture covers Flutter while the destination is still selected.
      for (final size in [
        const Size(214, 128),
        const Size(148, 88),
        const Size(800, 480),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getSize(surface).isEmpty, isFalse);
        expect(tester.state(surface), same(original));
        expect(maps, hasLength(1));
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
