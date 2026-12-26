import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/car_profiles.dart';
import 'package:priobike/drive/car_profiles_page.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/vehicle_probe.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'a pair of identical models still requires explicit confirmation',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(1000, 1900);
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
        return {'make': 'W', 'model': 'K', 'year': 2024};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(VehicleProbe.channel, null),
      );
      final profiles = [
        for (final name in ['Links', 'Rechts'])
          CarProfile(
            alias: name,
            facts: (make: 'W', model: 'K', year: 2024),
            height: 2.1,
            power: CarPower.petrol,
            reserve: 10,
            slow: 5,
            fast: 7,
            plug: '',
            body: Vehicle.golf6r,
          ),
      ];
      expect(await ProfileBook(profiles, null).save(), isTrue);
      await t.pumpWidget(MaterialApp(home: CarProfilesPage(drive)));
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      await t.tap(find.text('Modell von Android Auto prüfen'));
      await t.pumpAndSettle();
      expect(calls, ['identify']);
      expect(find.text('Mögliche Übereinstimmung'), findsNWidgets(2));
      expect(drive.garage.vehicle, Vehicle.arrow);
      await t.tap(find.text('Auswählen').last);
      await t.pumpAndSettle();
      expect(drive.garage.vehicle, Vehicle.arrow);
      await t.tap(find.text('Bestätigen'));
      await t.pumpAndSettle();
      expect(drive.garage.vehicle, Vehicle.golf6r);
      expect((await ProfileBook.load()).active, 'Rechts');
      await t.pumpWidget(const SizedBox());
    },
  );
}
