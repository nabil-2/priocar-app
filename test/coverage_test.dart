import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/coverage.dart';
import 'package:priobike/drive/lanes.dart';
import 'package:priobike/drive/signals.dart';

void main() {
  final catalog = LaneCatalog.fromJson(
    jsonDecode(File('assets/drive/hamburg.json').readAsStringSync()),
  );
  test(
    'border junctions are searchable, live-compatible vehicle approaches',
    () {
      for (final (point, heading, region, id, stream) in [
        (
          const LatLng(53.6521501, 9.986399),
          165.41,
          'Norderstedt',
          '2256',
          71451,
        ),
        (
          const LatLng(53.6494033, 9.9904738),
          276.98,
          'Norderstedt',
          '1738',
          71677,
        ),
        (
          const LatLng(53.5992402, 9.8543962),
          189.19,
          'Schenefeld',
          '783',
          20969,
        ),
      ]) {
        final match = catalog.match(point, heading)!;
        expect(match.lane.junction, id);
        expect(match.lane.stream, stream);
        expect(catalog.areaOf(match.lane), region);
        expect(match.meters, closeTo(90, 1));
        expect(catalog.hasLocalSignal(point), isTrue);
      }
      expect(catalog.hasLocalSignal(const LatLng(53.70, 10.02)), isFalse);
      expect(catalog.hasLocalSignal(const LatLng(52.52, 13.4)), isFalse);
    },
  );

  testWidgets(
    'lookup reads one signal only after an explicit request and discards stale results',
    (tester) async {
      final requests = <int>[];
      final now = DateTime.utc(2026, 12, 21, 10);
      await tester.pumpWidget(
        MaterialApp(
          home: CoveragePage(
            catalog,
            sample: (_, id) async {
              requests.add(id);
              if (requests.length > 2) throw const FormatException();
              return History([
                SignalEvent(
                  now.subtract(
                    Duration(seconds: requests.length == 1 ? 1 : 120),
                  ),
                  Phase.red,
                ),
              ], now);
            },
          ),
        ),
      );
      expect(find.text('Norderstedt · 2'), findsOneWidget);
      await tester.tap(find.text('Schenefeld · 1'));
      await tester.pumpAndSettle();
      expect(find.text('Schenefeld · Nr. 783'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Luruper Hauptstrasse');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Schenefeld · Nr. 783'));
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      for (final message in [
        'Rot um',
        'Letzte Meldung zu alt',
        'Abruf fehlgeschlagen',
      ]) {
        final button = find.text('Abrufen').first;
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.textContaining(message), findsOneWidget);
      }
      expect(requests, [20906, 20906, 20906]);
      expect(find.textContaining('Rot um'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Berlin');
      await tester.pumpAndSettle();
      expect(find.text('Keine Kreuzung im Katalog gefunden.'), findsOneWidget);
    },
  );
}
