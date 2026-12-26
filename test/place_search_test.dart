import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

const _office = Place('Bürogebäude, Elbchaussee 7', LatLng(53.5, 9.91));
const _flat = Place('Am See 7', LatLng(53.6, 9.95));
const _park = Place('Stadtpark', LatLng(53.55, 9.97));
const _mall = Place('Einkaufszentrum', LatLng(53.59, 9.92));

class _Search extends RouteService {
  final requests = <String>[];
  final suggestions = <String>[];
  @override
  Future<List<Place>> suggest(
    String query,
    LatLng? near, {
    required bool Function() isCurrent,
  }) async {
    suggestions.add(query);
    return query == 'Büro' ? [_office] : [];
  }

  @override
  Future<List<Place>> search(String query, LatLng? near) async {
    requests.add(query);
    return [_office];
  }
}

class _Drive extends Drive {
  _Drive(_Search search, PlaceLibrary places)
    : super(services: search, places: places);
  @override
  bool get located => here != null;
}

void main() {
  late _Drive drive;
  late PlaceLibrary library;
  late _Search service;
  Place? selected;

  void initialize([PlaceLibrary? supplied]) {
    service = _Search();
    library = supplied ?? PlaceLibrary.memory();
    drive = _Drive(service, library);
    selected = null;
    addTearDown(drive.dispose);
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        darkTheme: driveTheme(Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Open'),
              onPressed: () async {
                selected = await Navigator.push<Place>(
                  context,
                  MaterialPageRoute(builder: (_) => SearchPage(drive)),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Open'));
  }

  testWidgets(
    'search opens the keyboard immediately and keeps help behind the info button',
    (tester) async {
      initialize();
      await open(tester);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(find.text('Aus Google Maps übernehmen'), findsNothing);
      expect(find.textContaining('an Photon'), findsNothing);
      expect(find.text(credits), findsNothing);
      expect(
        tester.getSize(find.widgetWithText(ListTile, 'Verlauf')).width,
        tester.getSize(find.byType(TextField)).width,
      );
      await tap(tester, find.byTooltip('Suche & Datenschutz'));
      expect(find.textContaining('an Photon'), findsOneWidget);
      expect(find.textContaining('Ab 2 Zeichen'), findsOneWidget);
      expect(
        find.textContaining('erst mit „Suchen“ an Google'),
        findsOneWidget,
      );
      await tap(tester, find.text('Schließen'));
      expect(service.requests, isEmpty);
      await tester.enterText(find.byType(TextField), 'Büro');
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(find.text('Suchergebnisse'), findsOneWidget);
      expect(find.textContaining('an Photon'), findsNothing);
      expect(find.text(credits), findsOneWidget);
      expect(service.suggestions, ['Büro']);
      expect(service.requests, isEmpty);
    },
  );

  testWidgets(
    'map action, three saved places by relevance and three other recent places',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(380, 1250));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      initialize();
      for (final p in [_mall, _park, _office, _flat]) {
        await library.save(p);
      }
      await library.record(_park);
      for (var n = 0; n < 4; n++) {
        await library.record(_mall);
        await library.record(
          Place('Besuch $n', LatLng(53.5 + n * .001, 10.02)),
        );
      }
      await library.record(_flat);
      final highlights = library.searchHighlights;
      expect(highlights.saved.map((e) => e.original.point), [
        _mall.point,
        _flat.point,
        _park.point,
      ]);
      expect(highlights.recent.map((e) => e.place.name), [
        'Besuch 3',
        'Besuch 2',
        'Besuch 1',
      ]);
      await open(tester);
      final labels = [
        'Ort auf der Karte auswählen',
        'Gespeicherte Orte',
        'Verlauf',
        _mall.name,
        _flat.name,
        _park.name,
        'Besuch 3',
        'Besuch 2',
        'Besuch 1',
      ];
      var y = -1.0;
      for (final name in labels) {
        final item = find.text(name);
        expect(item, findsOneWidget);
        final next = tester.getCenter(item).dy;
        expect(next, greaterThan(y), reason: name);
        y = next;
      }
      expect(find.text('Besuch 0'), findsNothing);
      expect(find.text(_office.name), findsNothing);
      await tap(tester, find.text('Gespeicherte Orte'));
      expect(find.text(_office.name), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Verlauf'));
      expect(find.text('Besuch 0'), findsOneWidget);
      expect(service.requests, isEmpty);
    },
  );

  testWidgets(
    'shortcuts, frequent, saved and recent stay unique and filter immediately',
    (tester) async {
      initialize();
      await library.save(_flat, tag: PlaceTag.home);
      await library.save(_office, tag: PlaceTag.work);
      await library.save(_park, label: 'Schöner Park');
      await library.record(_park);
      await library.record(_park);
      await library.record(_flat);
      await library.record(_flat);
      await library.record(_mall);
      await library.save(const Place('Schule', LatLng(53.5, 9.89)));
      await open(tester);
      for (final item in [
        'Zuhause',
        'Arbeit',
        _flat.name,
        _office.name,
        'Schöner Park',
        _mall.name,
        'Schule',
      ]) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(find.byType(TextField), 'schoe');
      await tester.pump();
      expect(find.text('Schöner Park'), findsOneWidget);
      expect(find.text('Schule'), findsNothing);
      expect(service.requests, isEmpty);
      expect(service.suggestions, isEmpty);
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(service.suggestions, ['schoe']);
      expect(find.textContaining('Keine Treffer'), findsNothing);
      await tap(tester, find.byTooltip('Eingabe löschen'));
      await tap(tester, find.text('Zuhause'));
      expect(selected?.point, _flat.point);
      expect(drive.destination, isNull);
    },
  );

  testWidgets(
    'a frequent saved place stays near the top and the editor follows the system theme',
    (tester) async {
      initialize();
      await library.save(_office, label: 'Kontor');
      for (var n = 0; n < 4; n++) {
        await library.record(_office);
      }
      for (var n = 0; n < 7; n++) {
        await library.record(Place('Park $n', LatLng(53.5 + n / 1000, 9.95)));
      }
      await open(tester);
      final frequent = find.text('Kontor');
      expect(frequent, findsOneWidget);
      expect(
        tester.getTopLeft(frequent).dy,
        lessThan(tester.getTopLeft(find.text('Park 6')).dy),
      );
      expect(find.textContaining('× als Ziel'), findsNothing);
      await tap(tester, find.byTooltip('Gespeicherten Ort bearbeiten'));
      final field = find.byType(TextField).last;
      final light = tester.widget<TextField>(field).decoration!.fillColor;
      expect(light, driveTheme().colorScheme.surface);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field).decoration!.fillColor,
        driveTheme(Brightness.dark).colorScheme.surface,
      );
      await tester.enterText(field, 'Büro');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(library.saved.single.label, 'Büro');
      expect(library.saved.single.visits, 4);
      expect(service.requests, isEmpty);
    },
  );

  testWidgets('replacing home explains what is removed before saving', (
    tester,
  ) async {
    initialize();
    const entrance = (point: LatLng(53.6005, 9.95), preferred: true);
    await library.save(_flat, tag: PlaceTag.home, entrance: entrance);
    await library.configureCommute(library.saved.single, CommuteMode.maps);
    await library.record(_office);
    await open(tester);
    final warning = find.textContaining(
      'Die bisherige Einfahrt wird gelöscht.',
    );
    Future<void> replaceHome() async {
      await tap(tester, find.byTooltip('Ort speichern'));
      expect(warning, findsNothing);
      await tap(tester, find.widgetWithText(ChoiceChip, 'Zuhause'));
      expect(warning, findsOneWidget);
      expect(find.textContaining('„Nach Hause“'), findsOneWidget);
    }

    await replaceHome();
    await tap(tester, find.byTooltip('Abbrechen'));
    expect(library.tagged(PlaceTag.home)?.entrance, entrance);
    expect(library.tagged(PlaceTag.home)?.commute, CommuteMode.maps);
    await replaceHome();
    await tap(tester, find.text('Speichern'));
    expect(library.tagged(PlaceTag.home)?.original.point, _office.point);
    final old = library.find(_flat)!;
    expect(old.saved, isTrue);
    expect(old.entrance, isNull);
    expect(old.commute, isNull);
  });

  testWidgets(
    'save a result, rename it and set work without routing or searching twice',
    (tester) async {
      initialize();
      await open(tester);
      await tester.enterText(find.byType(TextField), 'Büro');
      await tester.pump(const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(service.requests, isEmpty);
      await tap(tester, find.byTooltip('Ort speichern'));
      await tester.enterText(find.byType(TextField).last, 'Kontor');
      await tap(tester, find.text('Arbeit'));
      await tap(tester, find.text('Speichern'));
      expect(library.tagged(PlaceTag.work)?.label, 'Kontor');
      expect(find.text(_office.name), findsOneWidget);
      await tap(tester, find.byTooltip('Gespeicherten Ort bearbeiten'));
      await tester.enterText(find.byType(TextField).last, 'Agentur');
      await tap(tester, find.text('Speichern'));
      expect(library.tagged(PlaceTag.work)?.label, 'Agentur');
      expect(library.saved.single.original.name, _office.name);
      expect(library.recent, isEmpty);
      expect(drive.destination, isNull);
      expect(service.requests, isEmpty);
      expect(service.suggestions, ['Büro']);
      await tap(tester, find.byTooltip('Eingabe löschen'));
      expect(find.text('Agentur'), findsOneWidget);
      await tap(tester, find.text('Arbeit'));
      expect(selected?.name, 'Agentur');
    },
  );

  testWidgets(
    'empty shortcut accepts coordinates without geocoding or selecting a route',
    (tester) async {
      initialize();
      await open(tester);
      await tap(tester, find.text('Zuhause'));
      expect(find.text('Zuhause festlegen'), findsOneWidget);
      expect(find.text('Aus Google Maps übernehmen'), findsNothing);
      expect(find.textContaining('Koordinaten oder Maps-Link'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '53.6, 9.95');
      await tester.pumpAndSettle();
      expect(find.textContaining('an Photon'), findsNothing);
      expect(find.text(credits), findsOneWidget);
      await tap(tester, find.byTooltip('Suchen'));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tap(tester, find.text('Speichern'));
      expect(service.requests, isEmpty);
      expect(library.tagged(PlaceTag.home)?.place.point, _flat.point);
      expect(selected, isNull);
      expect(find.text('Ziel wählen'), findsOneWidget);
    },
  );

  testWidgets(
    'save from history, pause, show frequent, remove one, clear, then unsave separately',
    (tester) async {
      initialize();
      await library.record(_park);
      await library.record(_office);
      await library.record(_office);
      await open(tester);
      await tap(tester, find.text('Verlauf'));
      expect(find.text('Zielverlauf').hitTestable(), findsOneWidget);
      await tap(tester, find.text('Zielverlauf'));
      expect(library.historyEnabled, isFalse);
      await tap(tester, find.text('Häufig'));
      expect(find.text(_park.name), findsNothing);
      expect(find.text(_office.name), findsOneWidget);
      expect(find.text('2× als Ziel'), findsOneWidget);
      await tap(tester, find.byTooltip('Ort speichern'));
      await tap(tester, find.text('Speichern'));
      expect(library.saved.single.place.name, _office.name);
      await tap(tester, find.byTooltip('Aus Verlauf löschen'));
      await tap(tester, find.text('Löschen'));
      expect(library.recent.single.place.name, _park.name);
      await tap(tester, find.text('Verlauf löschen'));
      await tap(tester, find.text('Löschen'));
      expect(library.recent, isEmpty);
      expect(library.saved.single.place.name, _office.name);
      await tap(tester, find.text('Gespeichert'));
      await tap(tester, find.byTooltip('Gespeicherten Ort bearbeiten'));
      await tap(tester, find.text('Entfernen'));
      await tap(tester, find.widgetWithText(TextButton, 'Entfernen').last);
      expect(library.saved, isEmpty);
      expect(selected, isNull);
      expect(service.requests, isEmpty);
    },
  );

  testWidgets(
    'all saved places stay reachable and choosing one returns to preview',
    (tester) async {
      initialize();
      await library.save(_flat, label: 'Am Wasser');
      for (var n = 0; n < 6; n++) {
        await library.save(Place('Park $n', LatLng(53.5 + n / 1000, 9.95)));
      }
      await open(tester);
      expect(find.text('Am Wasser'), findsNothing);
      await tap(tester, find.text('Gespeicherte Orte'));
      await tap(tester, find.text('Am Wasser'));
      expect(selected?.name, 'Am Wasser');
      expect(selected?.originalName, _flat.name);
      expect(drive.destination, isNull);
      expect(library.recent, isEmpty);
    },
  );

  testWidgets('failed save leaves the editor open for correction or retry', (
    tester,
  ) async {
    var writable = false;
    initialize(
      PlaceLibrary(read: () async => null, write: (_) async => writable),
    );
    drive.here = _park.point;
    await open(tester);
    await tap(tester, find.text('Standort speichern'));
    await tester.enterText(find.byType(TextField).last, 'Festwiese');
    await tap(tester, find.text('Speichern'));
    expect(library.saved, isEmpty);
    expect(find.text('Festwiese'), findsOneWidget);
    expect(
      find.textContaining('nicht auf dem Gerät gespeichert'),
      findsWidgets,
    );
    writable = true;
    await tap(tester, find.text('Speichern'));
    expect(library.saved.single.label, 'Festwiese');
    expect(selected, isNull);
  });

  testWidgets(
    'current position requires a live fix and the editor scrolls above the keyboard',
    (tester) async {
      initialize();
      await tester.binding.setSurfaceSize(const Size(318, 550));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(() {
        tester.view.resetViewInsets();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        return tester.binding.setSurfaceSize(null);
      });
      drive.here = _flat.point;
      drive.demo = true;
      await open(tester);
      final current = find.text('Standort speichern');
      expect(current, findsNothing);
      drive.demo = false;
      drive.notifyListeners();
      await tester.pumpAndSettle();
      await tap(tester, current);
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.enterText(
        find.byType(TextField).last,
        'An einem ausgesprochen langen Straßennamen in Hamburg',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Speichern'));
      expect(library.saved.single.place.point, _flat.point);
      expect(tester.takeException(), isNull);
      expect(service.requests, isEmpty);
    },
  );

  testWidgets('history can clear parking and unfinished stops without visits', (
    tester,
  ) async {
    initialize();
    await library.save(_flat);
    await library.parkAt(_park.point);
    await library.unfinished(_office, via: [_park]);
    await open(tester);
    await tap(tester, find.text('Verlauf'));
    await tap(tester, find.text('Verlauf löschen'));
    await tap(tester, find.text('Abbrechen'));
    expect(library.unfinishedVia.single.name, _park.name);
    await tap(tester, find.text('Verlauf löschen'));
    await tap(tester, find.text('Löschen'));
    expect(library.lastParking, isNull);
    expect(library.unfinishedDestination, isNull);
    expect(library.saved.single.original.point, _flat.point);
    expect(find.text('Verlauf löschen'), findsNothing);
  });

  testWidgets('a pause cannot silently discard a retained journey', (
    tester,
  ) async {
    initialize();
    await library.record(_flat);
    await library.parkAt(_park.point);
    await library.unfinished(_office);
    await open(tester);
    await tap(tester, find.text('Verlauf'));
    await tap(tester, find.text('Zielverlauf'));
    await tap(tester, find.text('Abbrechen'));
    expect(library.historyEnabled, isTrue);
    expect(library.lastParking?.point, _park.point);
    expect(library.unfinishedDestination?.point, _office.point);
    await tap(tester, find.text('Zielverlauf'));
    await tap(tester, find.text('Löschen und pausieren'));
    expect(library.historyEnabled, isFalse);
    expect(library.lastParking, isNull);
    expect(library.unfinishedDestination, isNull);
    expect(library.recent.single.original.point, _flat.point);
  });

  testWidgets('empty places and paused history are distinct', (tester) async {
    initialize();
    await open(tester);
    await tap(tester, find.text('Gespeicherte Orte'));
    expect(find.text('Noch keine gespeicherten Orte'), findsOneWidget);
    await tap(tester, find.text('Verlauf'));
    expect(find.text('Noch keine Ziele im Verlauf.'), findsOneWidget);
    await tap(tester, find.text('Zielverlauf'));
    expect(find.textContaining('Aktiviere den Verlauf'), findsOneWidget);
    expect(find.text('Verlauf löschen'), findsNothing);
    expect(service.requests, isEmpty);
  });

  testWidgets(
    'long histories build visible rows and scroll to the oldest visit',
    (tester) async {
      initialize();
      for (var i = 0; i < 120; i++) {
        await library.record(Place('Besuch $i', LatLng(53.5 + i / 1000, 9.91)));
      }
      await open(tester);
      await tap(tester, find.text('Verlauf'));
      expect(find.text('Besuch 119'), findsOneWidget);
      expect(find.text('Besuch 0'), findsNothing);
      expect(
        find.byTooltip('Aus Verlauf löschen').evaluate().length,
        lessThan(20),
      );
      await tester.scrollUntilVisible(
        find.text('Besuch 0'),
        450,
        scrollable: find.descendant(
          of: find.byKey(const PageStorageKey('history')),
          matching: find.byType(Scrollable),
        ),
      );
      await tap(tester, find.text('Besuch 0'));
      expect(selected?.name, 'Besuch 0');
      expect(service.requests, isEmpty);
    },
  );

  testWidgets('large print keeps history actions distinct and reachable', (
    tester,
  ) async {
    initialize();
    await tester.binding.setSurfaceSize(const Size(318, 550));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      return tester.binding.setSurfaceSize(null);
    });
    await library.record(_office);
    await open(tester);
    expect(
      tester.getTopLeft(find.text('Arbeit')).dy,
      greaterThan(tester.getBottomLeft(find.text('Zuhause')).dy),
    );
    await tap(tester, find.text('Verlauf'));
    await tester.scrollUntilVisible(
      find.byTooltip('Ort speichern'),
      180,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('history')),
        matching: find.byType(Scrollable),
      ),
    );
    await tap(tester, find.byTooltip('Ort speichern'));
    await tap(tester, find.text('Speichern'));
    expect(library.saved.single.original.point, _office.point);
    await tap(tester, find.byTooltip('Aus Verlauf löschen'));
    await tap(tester, find.text('Abbrechen'));
    expect(library.recent.single.original.point, _office.point);
    expect(tester.takeException(), isNull);
    expect(service.requests, isEmpty);
  });

  testWidgets('local nickname can be chosen before the first lookup', (
    tester,
  ) async {
    initialize();
    await library.save(_office, label: 'Mein Kontor', tag: PlaceTag.work);
    await open(tester);
    await tester.enterText(find.byType(TextField), 'kontor');
    await tester.pump();
    expect(find.textContaining('an Photon'), findsNothing);
    expect(find.text('Auf diesem Gerät'), findsOneWidget);
    await tester.tap(find.text('Mein Kontor'));
    await tester.pumpAndSettle();
    expect(selected?.point, _office.point);
    expect(selected?.name, 'Mein Kontor');
    expect(service.requests, isEmpty);
    expect(service.suggestions, isEmpty);
  });
}
