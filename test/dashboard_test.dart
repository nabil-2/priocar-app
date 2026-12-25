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
  testWidgets(
    'speed cap changes by one, keeps the full range and can be discarded',
    (tester) async {
      final d = Drive();
      addTearDown(d.dispose);
      await tester.pumpWidget(MaterialApp(home: SettingsPage(d)));
      final setting = find.text('Obergrenze der Temposchätzung');
      await tester.scrollUntilVisible(setting, 150);
      await Scrollable.ensureVisible(tester.element(setting), alignment: .5);
      await tester.pumpAndSettle();
      Future<void> tap(Finder item) async {
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap(setting);
      Slider slider() => tester.widget<Slider>(find.byType(Slider));
      expect(slider().min, 20);
      expect(slider().max, 100);
      expect(slider().divisions, 80);
      slider().onChanged!(98);
      await tester.pumpAndSettle();
      final more = find.byTooltip('1 km/h mehr');
      await tap(more);
      expect(slider().value, 99);
      await tap(more);
      expect(slider().value, 100);
      final plus = find.ancestor(of: more, matching: find.byType(IconButton));
      expect(tester.widget<IconButton>(plus).onPressed, isNull);
      await tap(find.byTooltip('1 km/h weniger'));
      expect(slider().value, 99);
      expect(d.cap, 30);
      await tap(find.text('Übernehmen'));
      expect(d.cap, 99);
      await tap(setting);
      expect(slider().value, 99);
      await tap(more);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(d.cap, 99);
      await tap(setting);
      await tap(find.widgetWithText(ActionChip, '100 km/h'));
      expect(d.cap, 100);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'cancelling source selection respects an explicit camera opt-out',
    (tester) async {
      final d = Drive()..setWarnings(false);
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
    },
  );
  testWidgets('prefilled search stays focused without extra instructions', (
    tester,
  ) async {
    final d = Drive();
    await tester.pumpWidget(
      MaterialApp(home: SearchPage(d, query: 'Hamburg Rathaus')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hamburg Rathaus'), findsOneWidget);
    expect(find.text('Aus Google Maps übernehmen'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    d.dispose();
  });
}
