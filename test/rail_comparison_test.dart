import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/parking_choice.dart';
import 'package:priobike/drive/parking_compare.dart';
import 'package:priobike/drive/parking_facility.dart';
import 'package:priobike/drive/rail_comparison.dart';
import 'package:priobike/drive/rail_connection.dart';
import 'door_page_test.dart' show sampleChoice;

RailComparison railQuote(DateTime now) {
  DateTime at(int minute) => now.add(Duration(minutes: minute));
  RailConnection leg(String name, int from, int to) =>
      RailConnection(label: name, depart: at(from), arrive: at(to), changes: 0);
  final trip = RailJourney(
    gate: at(10),
    until: at(100),
    access: 8,
    finish: 2,
    returnWalk: 3,
    exitWalk: 6,
    visit: 10,
    price: 700,
    stepFree: false,
    closure: false,
    outbound: [leg('A', 20, 30), leg('B', 32, 42)],
    inbound: [leg('C', 46, 56), leg('D', 65, 72)],
  );
  return RailComparison(
    trip,
    source: 'Fahrplan ohne aktuelle Echtzeitmeldung',
    ticket: 400,
    car: 100,
    search: 2,
    delay: 5,
    risk: .5,
    expires: at(15),
  );
}

void main() {
  test(
    'a missed train changes arrival and return, including expected time cost',
    () {
      final now = DateTime.utc(2026, 1, 1, 12);
      final quote = railQuote(now);
      RailResult evaluate(int offset) => quote.evaluate(
        start: now.add(Duration(minutes: offset)),
        gate: now.add(Duration(minutes: offset + 10)),
        stay: 90,
        deadline: 35,
        price: 200,
      );
      final r = evaluate(0);
      expect(r.normal.out.label, 'A');
      expect(r.normal.back.label, 'C');
      expect(r.delayed.out.label, 'B');
      expect(r.delayed.back.label, 'D');
      expect(r.value.money, 700);
      expect(r.value.onTime, .5);
      expect(r.value.expected, 38);
      expect(r.value.back, 20);
      expect(r.value.lateBack, 24);
      expect(r.value.expectedBack, 22);
      expect(r.value.weighted(12, 0), 1900);
      expect(evaluate(3).normal.out.label, 'B');
      expect(evaluate(9), isNotNull);
      expect(() => evaluate(10), throwsFormatException);
      expect(() => evaluate(15), throwsFormatException);
    },
  );
  test('no delayed return precludes a recommendation', () {
    final now = DateTime.utc(2026, 1, 1, 12);
    final quote = railQuote(now);
    quote.journey.inbound.removeLast();
    expect(
      () => quote.evaluate(
        start: now,
        gate: now.add(const Duration(minutes: 10)),
        stay: 90,
        deadline: 40,
        price: 200,
      ),
      throwsFormatException,
    );
  });
  test('a later express can be the earliest return', () {
    final now = DateTime.utc(2026, 1, 1, 12);
    final quote = railQuote(now);
    quote.journey.inbound.add(
      RailConnection(
        label: 'Express',
        depart: now.add(const Duration(minutes: 48)),
        arrive: now.add(const Duration(minutes: 53)),
        changes: 0,
      ),
    );
    final r = quote.evaluate(
      start: now,
      gate: now.add(const Duration(minutes: 10)),
      stay: 90,
      deadline: 35,
      price: 200,
    );
    expect(r.normal.back.label, 'Express');
    expect(r.value.back, 17);
    expect(r.delayed.back.label, 'D');
  });
  testWidgets(
    'a remembered timetable needs no duplicate entries, manual input stays available',
    (t) async {
      t.view.physicalSize = const Size(920, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = sampleChoice(), now = DateTime.now();
      final garage = ParkFacility(
        CityFeature(
          'station',
          {'name': 'Umstieg', 'ticket_1_tag': '2'},
          {'geom': s.entry},
        ),
        s.garage.goal,
        parkRide: true,
      );
      final p = ParkingChoice(
        garage: garage,
        entry: s.entry,
        exit: s.exit,
        checked: now,
        arrival: now.add(const Duration(minutes: 10)),
        stay: 90,
        roads: s.roads,
        accessible: false,
        charger: false,
        userPrice: null,
      );
      await t.pumpWidget(
        MaterialApp(home: ParkingCompare([p], railPlans: {p: railQuote(now)})),
      );
      expect(find.byType(TextField), findsNWidgets(3));
      expect(
        find.text('Fahrplan ohne aktuelle Echtzeitmeldung'),
        findsOneWidget,
      );
      await t.enterText(find.byType(TextField).first, '35');
      await t.tap(find.text('Auswahl bewerten'));
      await t.pumpAndSettle();
      expect(find.textContaining('Gesamt 7,00 €'), findsOneWidget);
      expect(find.textContaining('Verzögert B'), findsOneWidget);
      await t.pump(const Duration(minutes: 16));
      expect(find.textContaining('Gesamt 7,00 €'), findsNothing);
      expect(
        find.text('Fahrplan veraltet. P+R erneut prüfen.'),
        findsOneWidget,
      );
      await t.tap(find.text('Eigene Bahnzeiten verwenden'));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(11));
      expect(find.textContaining('Gesamt 7,00 €'), findsNothing);
    },
  );
}
