import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/vehicle_probe_page.dart';
import 'package:priobike/drive/vehicle_probe.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

void main() {
  testWidgets('explicit start only. A host permission request is not a grant', (
    t,
  ) async {
    t.view.physicalSize = const Size(910, 1700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final drive = Drive(
      services: RouteService(),
      places: PlaceLibrary.memory(),
    );
    addTearDown(drive.dispose);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(VehicleProbe.channel, (c) async {
      calls.add(c.method);
      if (c.method == 'mileage') return true;
      return {
        'projection': true,
        'mileage': false,
        'running': c.method == 'start',
      };
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(VehicleProbe.channel, null),
    );
    await t.pumpWidget(MaterialApp(home: VehicleProbePage(drive)));
    await t.pumpAndSettle();
    expect(calls, ['read']);
    await t.tap(find.text('60 Sekunden messen'));
    await t.pump();
    expect(calls, ['read']);
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    await t.tap(find.text('Kilometerstand beim Host anfragen'));
    await t.pumpAndSettle();
    expect(
      find.text('Android Auto · Kilometerstand · Nicht freigegeben'),
      findsOneWidget,
    );
    expect(calls, contains('mileage'));
    await t.tap(find.text('60 Sekunden messen'));
    await t.pump();
    await t.pump();
    expect(find.text('Messung beenden'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    expect(calls.last, 'stop');
  });
}
