import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:priobike/drive/drive.dart';

void main() {
  test(
    'directions reflect the maneuver even when road names mention a side',
    () {
      RouteProgress path(
        String text, {
        double meters = 500,
        bool off = false,
      }) => RouteProgress(
        remaining: const [],
        offRoute: off,
        meters: meters,
        instruction: text,
        turnMeters: 60,
        street: 'Linksweg',
      );
      expect(turnIcon(path('Links abbiegen · Rechtsweg')), Icons.turn_left);
      expect(
        turnIcon(path('Rechts halten · Linksweg')),
        Icons.turn_slight_right_rounded,
      );
      expect(turnIcon(path('Geradeaus · Rechtsweg')), Icons.straight);
      expect(
        turnIcon(path('Im Kreisverkehr die 3. Ausfahrt nehmen')),
        Icons.roundabout_right,
      );
      expect(turnIcon(path('Links abbiegen', off: true)), Icons.route_rounded);
      expect(turnIcon(path('Ziel erreicht', meters: 3)), Icons.flag_rounded);
    },
  );
  test('range labels in German', () {
    expect(meters(71.1), '71 m');
    expect(meters(2814), '2,8 km');
  });
  testWidgets('camera consent is opt-in and cancellation leaves it disabled', (
    tester,
  ) async {
    final d = Drive();
    expect(d.warnings, isFalse);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(d)));
    await tester.scrollUntilVisible(find.text('Blitzer auf der Karte'), 150);
    await Scrollable.ensureVisible(
      tester.element(find.text('Blitzer auf der Karte')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blitzer auf der Karte'));
    await tester.pumpAndSettle();
    expect(find.text('Blitzer einblenden?'), findsOneWidget);
    expect(d.warnings, isFalse);
    await tester.tap(find.text('Abbrechen'));
    await tester.pumpAndSettle();
    expect(d.warnings, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    d.dispose();
  });
  testWidgets('search without a request gives sharing instructions', (
    tester,
  ) async {
    final d = Drive();
    await tester.pumpWidget(
      MaterialApp(home: SearchPage(d, query: 'Hamburg Rathaus')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hamburg Rathaus'), findsOneWidget);
    expect(find.text('Aus Google Maps übernehmen'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    d.dispose();
  });
}
