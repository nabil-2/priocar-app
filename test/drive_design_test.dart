import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/design.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final mode in Brightness.values) {
    testWidgets('driving text stays legible on $mode surfaces', (tester) async {
      final theme = driveTheme(mode);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(body: SectionLabel('Navigation')),
        ),
      );
      final c = tester.element(find.byType(SectionLabel));
      for (final color in [
        c.primaryText,
        c.muted,
        c.accent,
        c.gold,
        c.signalRed,
        c.signalGreen,
      ]) {
        for (final bg in [c.ink, c.surface]) {
          expect(
            contrast(color, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$color on $bg',
          );
        }
      }
      expect(
        contrast(c.accent, theme.colorScheme.onPrimary),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}
