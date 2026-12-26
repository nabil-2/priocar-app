import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/parking_choice.dart';
import 'package:priobike/drive/parking_compare.dart';
import 'package:priobike/drive/parking_facility.dart';
import 'door_page_test.dart' show sampleChoice;

void main() {
  testWidgets(
    'P+R comparison includes platform access, return and actual ticket price',
    (t) async {
      t.view.physicalSize = const Size(920, 3200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = sampleChoice(), now = DateTime.now();
      final pr = ParkFacility(
        CityFeature(
          'station',
          {'name': 'Umstieg', 'ticket_1_tag': '2'},
          {'geom': s.entry},
        ),
        s.garage.goal,
        parkRide: true,
      );
      expect(pr.priceFor(now, 1440), 200);
      expect(pr.priceFor(now, 1441), isNull);
      ParkingChoice pick(ParkFacility g) => ParkingChoice(
        garage: g,
        entry: s.entry,
        exit: s.exit,
        checked: now,
        arrival: now.add(const Duration(minutes: 10)),
        stay: 90,
        roads: s.roads,
        accessible: false,
        charger: false,
        userPrice: g.parkRide ? null : 500,
      );
      await t.pumpWidget(
        MaterialApp(home: ParkingCompare([pick(s.garage), pick(pr)])),
      );
      final inputs = find.byType(TextField);
      for (final e in [
        '40',
        '',
        '',
        '1',
        '5',
        '10',
        '50',
        '1',
        '2',
        '10',
        '50',
        '4',
        '12',
        '12',
        '5',
      ].asMap().entries) {
        await t.enterText(inputs.at(e.key), e.value);
      }
      await t.tap(find.text('Auswahl bewerten'));
      await t.pumpAndSettle();
      expect(find.text('P+R-Wege prüfen.'), findsOneWidget);
      await t.enterText(inputs.last, '10');
      await t.tap(find.text('Auswahl bewerten'));
      await t.pumpAndSettle();
      expect(find.textContaining('Gesamt 7,00 €'), findsOneWidget);
      expect(find.textContaining('Gesamt 6,00 €'), findsOneWidget);
      expect(find.text('Günstigste Wahl'), findsOneWidget);
    },
  );
}
