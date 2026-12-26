import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/handbook.dart';

void main() {
  testWidgets('Hamburg help separates map buildings from the searchable tour', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(theme: driveTheme(Brightness.light), home: const Handbook()),
    );
    await t.enterText(find.byType(TextField), 'Hamburg in 3D');
    await t.pumpAndSettle();
    await t.tap(find.text('Karte & Ansicht'));
    await t.pumpAndSettle();
    final paragraph = find.textContaining('520 Stationen');
    await t.scrollUntilVisible(paragraph, 160);
    final text = t.widget<Text>(paragraph).data!;
    const lite = bool.fromEnvironment('PRIOCAR_LITE');
    expect(text.contains('PrioCar Lite'), lite);
    expect(text.contains('PrioCar Full'), !lite);
    expect(text.contains('250.000 weitere Gebäude'), !lite);
    expect(text, contains('Offlinekarte'));
    expect(t.takeException(), isNull);
  });

  testWidgets('wiper help explains the weather simulation and parked state', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(theme: driveTheme(Brightness.light), home: const Handbook()),
    );
    await t.enterText(find.byType(TextField), 'Scheibenwischer');
    await t.pumpAndSettle();
    await t.tap(find.text('Karte & Ansicht'));
    await t.pumpAndSettle();
    final paragraph = find.textContaining('Frontwischer');
    await t.scrollUntilVisible(paragraph, 160);
    final text = t.widget<Text>(paragraph).data!;
    expect(text, contains('Bewegung reduzieren'));
    expect(text, contains('steuert keine Fahrzeugfunktion'));
    expect(t.takeException(), isNull);
  });

  testWidgets('a keyword opens the matching chapter and readable calculation', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 480));
    addTearDown(() => t.binding.setSurfaceSize(null));
    t.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      MaterialApp(theme: driveTheme(Brightness.dark), home: const Handbook()),
    );
    await t.enterText(find.byType(TextField), ' Grünfenster ');
    await t.pumpAndSettle();
    expect(find.text('Lokales Lernen'), findsNothing);
    await t.tap(find.text('Ampeln & Prognose'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('v = 3,6 × '), 200);
    expect(find.bySemanticsLabel('v = 3,6 × s / t'), findsOneWidget);
    expect(
      t.getBottomLeft(find.text(' s ')).dy,
      lessThan(t.getTopLeft(find.text('t')).dy),
    );
    expect(find.textContaining('70 m in 42 s'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'FOSSGIS');
    await t.pumpAndSettle();
    expect(find.text('Routen & Stopps'), findsOneWidget);
    expect(find.text('Ampeln & Prognose'), findsNothing);
  });

  for (final (chapter, label, top, bottom) in [
    (
      'Lokales Lernen',
      'MAE = Σ |Prognose − Wechsel| / n',
      ' Σ |Prognose − Wechsel| ',
      'n',
    ),
    ('Suche & Verlauf', 'w(t) = 0,5 ^ (t / 30)', ' t ', '30'),
  ]) {
    testWidgets('typesets $chapter and announces the equation', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 480));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(Brightness.light),
          home: const Handbook(),
        ),
      );
      await t.ensureVisible(find.text(chapter));
      await t.pumpAndSettle();
      await t.tap(find.text(chapter));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text(bottom), 200);
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(
        t.getBottomLeft(find.text(top)).dy,
        lessThan(t.getTopLeft(find.text(bottom)).dy),
      );
      expect(t.takeException(), isNull);
    });
  }
}
