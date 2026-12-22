import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/garage_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/sheets.dart';

class _Drive extends Drive {
  _Drive() : super(places: PlaceLibrary.memory());

  @override
  bool parked = true;

  void depart() {
    parked = false;
    notifyListeners();
  }
}

void main() {
  Future<_Drive> open(
    WidgetTester t, {
    Size screen = const Size(380, 660),
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = screen;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final drive = _Drive();
    addTearDown(drive.dispose);
    await t.pumpWidget(
      MaterialApp(theme: driveTheme(brightness), home: GaragePage(drive)),
    );
    await t.pumpAndSettle();
    return drive;
  }

  Future<void> choose(WidgetTester t, Vehicle vehicle) async {
    final label = find.text(vehicle.label);
    await Scrollable.ensureVisible(t.element(label), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(label);
    await t.pumpAndSettle();
  }

  for (final (screen, scale, theme) in const [
    (Size(380, 660), 1.0, Brightness.light),
    (Size(320, 570), 1.8, Brightness.dark),
    (Size(300, 540), 1.0, Brightness.light),
    (Size(720, 340), 1.0, Brightness.dark),
    (Size(640, 320), 2.0, Brightness.light),
  ]) {
    testWidgets('last model reveals all six finishes at $screen, $scale×', (
      t,
    ) async {
      final drive = await open(
        t,
        screen: screen,
        scale: scale,
        brightness: theme,
      );
      const car = Vehicle.golf6r;
      expect(find.bySemanticsLabel('Lackierung'), findsNothing);
      await choose(t, car);
      expect(drive.garage.vehicle, car);
      expect(car.paints, hasLength(6));
      for (final paint in car.paints) {
        final swatch = find.byTooltip(paint.label);
        expect(swatch.hitTestable(), findsOneWidget);
        final target = t.getSize(swatch);
        expect(target.width, greaterThanOrEqualTo(48));
        expect(target.height, greaterThanOrEqualTo(48));
        await t.tap(swatch);
        await t.pumpAndSettle();
        expect(drive.garage.paint, paint);
        expect(find.text(paint.label), findsOneWidget);
        final preview = find.image(AssetImage(car.thumbnail(paint)));
        expect(preview, findsNWidgets(2)); // selected panel and grid
        expect(preview.first.hitTestable(), findsOneWidget);
        final node = t.getSemantics(find.bySemanticsLabel(paint.label));
        expect(node.flagsCollection.isSelected, isTrue);
        expect(node.flagsCollection.isEnabled, isTrue);
        expect(node.flagsCollection.isButton, isTrue);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('each model keeps its own paint and the arrow has no controls', (
    t,
  ) async {
    final drive = await open(t);
    const first = Vehicle.spider;
    const second = Vehicle.s63;
    await choose(t, first);
    await t.tap(find.byTooltip(first.paints.last.label));
    await t.pumpAndSettle();
    await choose(t, second);
    expect(drive.garage.paint, second.paints.first);
    expect(
      find.image(AssetImage(first.thumbnail(first.paints.last))),
      findsOneWidget,
    );
    await choose(t, Vehicle.arrow);
    expect(find.bySemanticsLabel('Lackierung'), findsNothing);
    for (final paint in VehiclePaint.values) {
      expect(find.byTooltip(paint.label), findsNothing);
    }
    await choose(t, first);
    expect(drive.garage.paint, first.paints.last);
    await t.pumpWidget(
      MaterialApp(theme: driveTheme(), home: SettingsPage(drive)),
    );
    await t.pumpAndSettle();
    expect(
      find.text('${first.label} · ${first.paints.last.label}'),
      findsOneWidget,
    );
  });

  testWidgets('paint, car and options still respond after departure', (
    t,
  ) async {
    final drive = await open(t);
    const car = Vehicle.gt3rs;
    await choose(t, car);
    final other = car.paints.last;
    drive.depart();
    await t.pumpAndSettle();
    expect(find.text('Änderungen nur im Stand'), findsNothing);
    final node = t.getSemantics(find.bySemanticsLabel(other.label));
    expect(node.flagsCollection.isEnabled, isTrue);
    await t.tap(find.byTooltip(other.label));
    await t.pumpAndSettle();
    expect(drive.garage.paint, other);
    await choose(t, Vehicle.spider);
    expect(drive.garage.vehicle, Vehicle.spider);
    await choose(t, car);
    expect(drive.garage.paint, other);
    await choose(t, Vehicle.arrow);
    expect(drive.garage.vehicle, Vehicle.arrow);
  });
}
