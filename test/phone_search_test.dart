import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

class _Suggestion {
  _Suggestion(this.query, this.near, this.isCurrent);
  final String query;
  final LatLng? near;
  final bool Function() isCurrent;
  final result = Completer<List<Place>>();
}

class _Search extends RouteService {
  final requests = <String, Completer<List<Place>>>{};
  final suggestions = <_Suggestion>[];
  final submissions = <String>[];

  @override
  Future<List<Place>> suggest(
    String query,
    LatLng? near, {
    required bool Function() isCurrent,
  }) {
    final request = _Suggestion(query, near, isCurrent);
    suggestions.add(request);
    return request.result.future;
  }

  @override
  Future<List<Place>> search(String query, LatLng? near) {
    submissions.add(query);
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
  Future<void> open(WidgetTester tester, {bool offline = false}) async {
    selected = null;
    service = _Search();
    drive = Drive(services: service, places: PlaceLibrary.memory());
    addTearDown(drive.dispose);
    if (offline) {
      drive.offlineMode = true;
      drive.demo = true;
      drive.here = centre;
    }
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

  Future<void> type(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pump();
  }

  Future<void> submit(WidgetTester tester, String query) async {
    await type(tester, query);
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pump();
  }

  const pause = Duration(milliseconds: 280);
  testWidgets('locals stay tappable while fresh suggestions join below them', (
    tester,
  ) async {
    await open(tester);
    await drive.places.save(
      const Place('Rathausmarkt 1', centre),
      label: 'Mein Rathaus',
    );
    await drive.places.record(
      const Place('Rathaus Altona', LatLng(53.55, 9.94)),
    );
    await type(tester, 'R');
    await tester.pump(pause);
    await type(tester, 'Ra');
    await tester.pump(const Duration(milliseconds: 279));
    await type(tester, 'Rath');
    final saved = find.text('Mein Rathaus');
    expect(saved, findsOneWidget);
    expect(find.text('Rathaus Altona'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 279));
    final position = tester.getTopLeft(saved);
    expect(service.suggestions, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    final current = service.suggestions.single;
    expect(current.query, 'Rath');
    expect(current.near, isNull);
    expect(current.isCurrent(), isTrue);
    expect(tester.getTopLeft(saved), position);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    current.result.complete(const [
      Place('Duplicate pin', centre),
      Place('Rathaus Harburg', LatLng(53.46, 9.98)),
    ]);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(saved), position);
    expect(find.text('Duplicate pin'), findsNothing);
    expect(find.text('Rathaus Harburg'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Rathaus Harburg')).dy,
      greaterThan(position.dy),
    );
    expect(tester.testTextInput.isVisible, isTrue);
    expect(service.submissions, isEmpty);
    await tester.tap(find.text('Rathaus Harburg'));
    await tester.pumpAndSettle();
    expect(selected?.name, 'Rathaus Harburg');
    expect(current.isCurrent(), isFalse);
  });

  testWidgets('a repeated query ignores both stale suggestions and errors', (
    tester,
  ) async {
    await open(tester);
    for (final query in ['Bahnhof', 'Bahnhof A', 'Bahnhof']) {
      await type(tester, query);
      await tester.pump(pause);
    }
    final calls = service.suggestions;
    expect(calls.map((call) => call.isCurrent()), [false, false, true]);
    calls.last.result.complete(const [Place('Aktueller Treffer', centre)]);
    await tester.pumpAndSettle();
    calls.first.result.complete(const [Place('Veralteter Treffer', centre)]);
    calls[1].result.completeError(const RouteException('Offline'));
    await tester.pumpAndSettle();
    expect(find.text('Aktueller Treffer'), findsOneWidget);
    expect(find.text('Veralteter Treffer'), findsNothing);
    expect(find.text('Offline'), findsNothing);
    await type(tester, 'Kiel');
    expect(find.text('Aktueller Treffer'), findsNothing);
    await tester.pump(pause);
    await tester.tap(find.byTooltip('Eingabe löschen'));
    await tester.pumpAndSettle();
    expect(calls.last.isCurrent(), isFalse);
    calls.last.result.complete(const [Place('Schon gelöscht', centre)]);
    await tester.pumpAndSettle();
    expect(find.text('Schon gelöscht'), findsNothing);
    expect(tester.testTextInput.isVisible, isTrue);
  });

  testWidgets(
    'submit runs immediately and reuses pending or complete results',
    (tester) async {
      await open(tester);
      await type(tester, 'Büro');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(service.submissions, ['Büro']);
      await tester.pump(pause);
      expect(service.suggestions, isEmpty);
      service.requests['Büro']!.complete(const [Place('Kontor', centre)]);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tap(find.byTooltip('Eingabe löschen'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await type(tester, 'Kiel');
      await tester.pump(pause);
      await tester.tap(find.byTooltip('Suchen'));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      final live = service.suggestions.single;
      expect(live.isCurrent(), isTrue);
      live.result.complete(const [Place('Kiel Hbf', centre)]);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Suchen'));
      await tester.pump(pause);
      expect(find.text('Kiel Hbf'), findsOneWidget);
      expect(service.submissions, ['Büro']);
      expect(service.suggestions, hasLength(1));
    },
  );

  testWidgets('a failed suggestion still allows an immediate manual retry', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'Berlin');
    await tester.pump(pause);
    service.suggestions.single.result.completeError(
      const RouteException('Verbindung fehlgeschlagen'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Verbindung fehlgeschlagen'), findsOneWidget);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byTooltip('Suchen'));
    await tester.pump();
    expect(service.submissions, ['Berlin']);
    expect(find.text('Verbindung fehlgeschlagen'), findsNothing);
    service.requests['Berlin']!.complete(const [
      Place('Berlin Hbf', LatLng(52.525, 13.369)),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Berlin Hbf'), findsOneWidget);
    expect(service.suggestions, hasLength(1));
  });

  testWidgets(
    'offline suggestions use the current fix and keep a local label',
    (tester) async {
      await open(tester, offline: true);
      await type(tester, 'Elbe');
      await tester.pump(pause);
      final request = service.suggestions.single;
      expect(request.near, centre);
      request.result.complete(const [
        Place('Elbchaussee', centre, offline: true),
      ]);
      await tester.pumpAndSettle();
      expect(find.textContaining('Offline · Ort oder Straße'), findsOneWidget);
      expect(find.textContaining('Offline-Vorschläge'), findsNothing);
      expect(find.textContaining('an Photon'), findsNothing);
      expect(find.text('Elbchaussee'), findsOneWidget);
      expect(find.byIcon(Icons.offline_pin_outlined), findsOneWidget);
      expect(service.submissions, isEmpty);
    },
  );

  testWidgets('choosing a local match cancels a live lookup immediately', (
    tester,
  ) async {
    await open(tester);
    await drive.places.save(const Place('Stadtpark', centre));
    await type(tester, 'Stadt');
    await tester.pump(pause);
    final current = service.suggestions.single;
    await tester.tap(find.text('Stadtpark'));
    expect(current.isCurrent(), isFalse);
    current.result.completeError(const RouteException('Offline'));
    await tester.pumpAndSettle();
    expect(selected?.point, centre);
    expect(tester.takeException(), isNull);
  });

  testWidgets('partial coordinates and Maps links never start a lookup', (
    tester,
  ) async {
    await open(tester);
    for (final query in [
      '53',
      '53.55',
      '53.55,',
      '53.55, 9.',
      'geo:0,0?q=',
      'google.navigation:q=',
      'https://maps.app.goo.gl/example',
      'maps.app.goo.gl/example',
    ]) {
      await type(tester, query);
      await tester.pump(pause);
      expect(service.suggestions, isEmpty, reason: query);
      expect(service.submissions, isEmpty);
      expect(selected, isNull);
    }
  });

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
      await type(tester, query);
      await tester.pump(pause);
      expect(service.suggestions, isEmpty);
      expect(selected, isNull);
      await tester.tap(find.byTooltip('Suchen'));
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
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(service.suggestions, isEmpty);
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
