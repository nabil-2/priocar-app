import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

class _Search extends RouteService {
  final requests = <String, Completer<List<Place>>>{};
  @override
  Future<List<Place>> search(String query, LatLng? near) {
    final request = Completer<List<Place>>();
    requests[query] = request;
    return request.future;
  }
}

void main() {
  const centre = LatLng(53.55, 9.99);
  late Drive drive;
  late _Search service;
  Place? selected;
  setUp(() {
    selected = null;
    service = _Search();
    drive = Drive(services: service);
  });
  tearDown(() => drive.dispose());

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await Navigator.push<Place>(
                  context,
                  MaterialPageRoute(builder: (_) => SearchPage(drive)),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pump();
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pump();
  }

  for (final (label, query) in [
    ('plain coordinates', '53.55, 9.99'),
    ('navigation URI', 'google.navigation:q=53.55,9.99'),
    ('labelled pin', 'geo:0,0?q=53.55,9.99(Rathaus)'),
    (
      'encoded link',
      Uri.encodeComponent('https://maps.google.com/?q=53.55%2C9.99'),
    ),
  ]) {
    testWidgets('pasted $label stays local and previews the selected point', (
      tester,
    ) async {
      await open(tester);
      await submit(tester, query);
      await tester.pumpAndSettle();
      expect(service.requests, isEmpty);
      expect(selected?.point, centre);
      if (query.startsWith('geo:')) expect(selected?.name, 'Rathaus');
      expect(drive.destination, isNull);
    });
  }

  testWidgets('invalid coordinates stay in the search screen', (tester) async {
    await open(tester);
    await submit(tester, '95.4,10.3');
    await tester.pumpAndSettle();
    expect(service.requests, isEmpty);
    expect(find.textContaining('Kein eindeutiges Ziel'), findsOneWidget);
    expect(selected, isNull);
  });

  for (final lateError in [false, true]) {
    testWidgets(
      'editing invalidates the first request including late errors ($lateError)',
      (tester) async {
        await open(tester);
        await submit(tester, 'Rathaus');
        expect(find.byType(LinearProgressIndicator), findsOneWidget);
        await submit(tester, 'Hauptbahnhof');
        expect(service.requests.keys, ['Rathaus', 'Hauptbahnhof']);
        service.requests['Hauptbahnhof']!.complete([
          const Place('Hamburg Hbf', centre),
        ]);
        await tester.pumpAndSettle();
        final old = service.requests['Rathaus']!;
        if (lateError) {
          old.completeError(const RouteException('Offline'));
        } else {
          old.complete([const Place('Altes Rathaus', centre)]);
        }
        await tester.pumpAndSettle();
        expect(find.text('Hamburg Hbf'), findsOneWidget);
        expect(find.text('Altes Rathaus'), findsNothing);
        expect(find.text('Offline'), findsNothing);
        await tester.enterText(find.byType(TextField), 'Altona');
        await tester.pump();
        expect(find.text('Hamburg Hbf'), findsNothing);
      },
    );
  }

  testWidgets('closing the page discards a late geocoder response', (
    tester,
  ) async {
    await open(tester);
    await submit(tester, 'Rathaus');
    await tester.pageBack();
    await tester.pumpAndSettle();
    service.requests['Rathaus']!.complete([const Place('Rathaus', centre)]);
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(selected, isNull);
    expect(tester.takeException(), isNull);
  });
}
