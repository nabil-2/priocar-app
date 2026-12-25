import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/handbook.dart';

void main() {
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
    await t.scrollUntilVisible(find.text('v = 3,6 × s / t'), 200);
    expect(find.textContaining('70 m in 42 s'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'FOSSGIS');
    await t.pumpAndSettle();
    expect(find.text('Routen & Stopps'), findsOneWidget);
    expect(find.text('Ampeln & Prognose'), findsNothing);
  });
}
