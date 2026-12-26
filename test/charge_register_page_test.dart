import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/charge_register.dart';
import 'package:priobike/drive/charge_ports.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/charge_register_page.dart';
import 'charge_register_test.dart' show center, example;

void main() {
  testWidgets('local selection is opt-in and never assumes the shared power', (
    tester,
  ) async {
    var queries = 0;
    RegisterChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChargeRegisterButton(
            point: center,
            lookup: (p) async {
              expect(p, center);
              queries++;
              return [example()];
            },
            onSelected: (r) => result = r,
          ),
        ),
      ),
    );
    expect(queries, 0);
    await tester.tap(find.text('Laderegister Deutschland'));
    await tester.pumpAndSettle();
    expect(queries, 1);
    expect(find.textContaining('Bundesnetzagentur.de'), findsOneWidget);
    expect(find.textContaining('Verfügbarkeit unbekannt'), findsWidgets);
    expect(find.textContaining('Frei gemeldet'), findsNothing);
    final check = find.text('Zuteilung prüfen').first;
    await tester.ensureVisible(check);
    await tester.pumpAndSettle();
    await tester.tap(check);
    await tester.pumpAndSettle();
    final input = find.byType(TextField);
    expect(
      tester
          .widget<EditableText>(
            find.descendant(of: input, matching: find.byType(EditableText)),
          )
          .controller
          .text,
      isEmpty,
    );
    await tester.enterText(input, '22');
    await tester.tap(find.text('Annahme übernehmen'));
    await tester.pumpAndSettle();
    expect(find.text('Zuteilung und Ladepunkt prüfen.'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(input, '8,5');
    await tester.tap(find.text('Annahme übernehmen'));
    await tester.pumpAndSettle();
    expect(result!.assumedKw, 8.5);
    expect(result!.portKw, 22);
    expect(result!.hamburg, isNull);
    expect(queries, 1);
  });
  testWidgets(
    'preview without a planner callback keeps the assumption on screen',
    (t) async {
      t.view.physicalSize = const Size(375, 1700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChargeRegisterButton(
              point: center,
              lookup: (_) async => [example()],
            ),
          ),
        ),
      );
      await t.tap(find.text('Laderegister Deutschland'));
      await t.pumpAndSettle();
      await t.tap(find.text('Zuteilung prüfen').first);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '7,4');
      await t.tap(find.text('Annahme anzeigen'));
      await t.pumpAndSettle();
      expect(find.text('Eigene Annahme · 7,4 kW'), findsOneWidget);
      expect(find.textContaining('Verfügbarkeit unbekannt'), findsWidgets);
    },
  );
  testWidgets('filter uses only an already fetched matching Hamburg reading', (
    t,
  ) async {
    t.view.physicalSize = const Size(375, 1700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final site = example();
    final live = ChargePort(
      1,
      const Place('Test', center),
      'S_TYPE_2',
      'AVAILABLE',
      DateTime.now(),
      15,
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChargeRegisterButton(
            point: center,
            lookup: (_) async => [site],
            hamburg: [(evse: site.sockets.first.evse!, port: live)],
          ),
        ),
      ),
    );
    await t.tap(find.text('Laderegister Deutschland'));
    await t.pumpAndSettle();
    expect(find.textContaining('Hamburg · Frei gemeldet'), findsOneWidget);
    expect(find.textContaining('Verfügbarkeit unbekannt'), findsOneWidget);
    await t.tap(find.text('Nur in Hamburg frei gemeldet'));
    await t.pumpAndSettle();
    expect(find.textContaining('Verfügbarkeit unbekannt'), findsNothing);
    expect(find.text('Zuteilung prüfen'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
  });
  testWidgets('local maintenance prevents use, filter excludes a low rating', (
    t,
  ) async {
    t.view.physicalSize = const Size(375, 1700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChargeRegisterButton(
            point: center,
            lookup: (_) async => [example(maintenance: true)],
          ),
        ),
      ),
    );
    await t.tap(find.text('Laderegister Deutschland'));
    await t.pumpAndSettle();
    expect(find.textContaining('Im Register in Wartung'), findsOneWidget);
    expect(find.text('Zuteilung prüfen'), findsNothing);
    await t.tap(find.text('Alle Nennleistungen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Stecker ab 50 kW').last);
    await t.pumpAndSettle();
    expect(find.text('Keine passenden Einrichtungen.'), findsOneWidget);
  });
  testWidgets(
    'damaged asset reports a local error without a network fallback',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChargeRegisterButton(
              point: center,
              lookup: (_) async => throw const FormatException(),
            ),
          ),
        ),
      );
      await t.tap(find.text('Laderegister Deutschland'));
      await t.pumpAndSettle();
      expect(find.text('Laderegister lokal nicht lesbar.'), findsOneWidget);
    },
  );
}
