import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/city_visit.dart';
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/facility_browser.dart';
import 'package:priobike/drive/facility_catalog.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/meter_page.dart';
import 'package:priobike/drive/parking_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

class _Drive extends Drive {
  _Drive() : super(services: RouteService(), places: PlaceLibrary.memory());

  void move(double speed) {
    kmh = speed;
    notifyListeners();
  }
}

const center = LatLng(53.55, 10);
const east = LatLng(53.55, 10.1);
const home = Place('Museum', east, addressPoint: center);
const office = Place('Büro', east);

CityVisit _session(Drive d, {bool offline = true}) {
  d.offlineMode = offline;
  final route = DriveRoute.fromOsrm({
    'code': 'Ok',
    'offline': offline,
    'routes': [
      {
        'duration': 90,
        'geometry': {
          'coordinates': [
            [10, 53.54],
            [10.1, 53.55],
          ],
        },
      },
    ],
  });
  final plan = PlannedTrip(
    route: route,
    arrivals: [route.totalMeters, route.totalMeters],
    stops: const [office, home],
    origin: route.points.first,
    customOrigin: true,
    preferences: d.routePreferences,
  );
  return CityVisit(
    d,
    plan,
    JourneyDraft([JourneyVisit(office), JourneyVisit(home)]),
    d.routing.revision,
  );
}

FacilityCatalog _sample() => FacilityCatalog(
  DateTime.now().toUtc().subtract(const Duration(days: 3)),
  const [
    FacilityEntry(FacilityKind.bike, east, 'Uni', '', '', ''),
    FacilityEntry(
      FacilityKind.parkRide,
      LatLng(53.56, 10),
      'Bahn',
      'Oststraße 9',
      '',
      '',
    ),
    FacilityEntry(
      FacilityKind.garage,
      center,
      'Tiefgarage',
      'Marktstraße 4',
      'Zufahrt West',
      '2 € je Stunde',
    ),
    FacilityEntry(
      FacilityKind.meter,
      LatLng(53.551, 10),
      'Marktstraße · Nr. 1',
      'Viertel',
      'Höchstdauer 1 Std.',
      'Zone 3',
    ),
  ],
  bundled: true,
);

Future<Uint8List> _bytes() async {
  final b = await rootBundle.load('assets/drive/facilities.pcf');
  return b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final later = DateTime.utc(2090);

  test(
    'real bundled PCF1 covers every kind, bike records have no availability',
    () async {
      final catalog = await FacilityCatalog.load(
        read: () async => null,
        now: later,
      );
      expect(catalog.bundled, isTrue);
      final hits = catalog.nearby(center, radius: 35000);
      for (final k in FacilityKind.values) {
        expect(
          hits.where((h) => h.site.kind == k).length,
          greaterThanOrEqualTo(k.min),
        );
      }
      expect(
        catalog.entries
            .where((p) => p.kind == FacilityKind.bike)
            .every((p) => p.notes.isEmpty && p.tariff.isEmpty),
        isTrue,
      );
      expect(
        catalog.entries.any((p) => p.notes.contains('Einfahrtshöhe')),
        isTrue,
      );
      expect(catalog.entries.any((p) => p.tariff.contains('€/Std.')), isTrue);
    },
  );

  test(
    'reads every time and falls back on decode and channel failures',
    () async {
      final bytes = await _bytes();
      var reads = 0;
      Future<Uint8List?> read() async => switch (++reads) {
        1 => throw PlatformException(code: 'offline'),
        2 => Uint8List(20),
        _ => bytes,
      };
      for (final expected in [true, true, false]) {
        final result = await FacilityCatalog.load(read: read, now: later);
        expect(result.bundled, expected);
      }
      expect(reads, 3);
    },
  );

  test(
    'length, CRC, format, counts, coordinates, UTF-8, future and trailing bytes are checked',
    () async {
      final bytes = await _bytes();
      void reject(Uint8List data, {bool seal = true}) {
        if (seal) {
          final end = data.length - 4;
          ByteData.sublistView(
            data,
          ).setUint32(end, getCrc32(Uint8List.sublistView(data, 0, end)));
        }
        expect(() => FacilityCatalog.parse(data, later), throwsFormatException);
      }

      reject(Uint8List.fromList(bytes)..[120] ^= 1, seal: false);
      reject(Uint8List.fromList(bytes)..[0] = 0);
      reject(Uint8List.fromList(bytes)..[12] = 255);
      reject(Uint8List.fromList(bytes)..[16] = 255);
      reject(Uint8List.fromList(bytes)..[26] = 255);
      reject(Uint8List.fromList(bytes.sublist(0, bytes.length - 1)));
      reject(Uint8List(bytes.length + 1)..setAll(0, bytes));
      expect(
        () => FacilityCatalog.parse(bytes, DateTime.utc(2025)),
        throwsFormatException,
      );
    },
  );

  test(
    'nearby, words, kind and address point are independent of online results',
    () {
      final c = _sample();
      expect(c.nearby(center, radius: 2000).map((h) => h.site.name), [
        'Tiefgarage',
        'Marktstraße · Nr. 1',
        'Bahn',
      ]);
      expect(
        c
            .nearby(center, radius: 2000, query: '  WEST marktstrasse ')
            .single
            .meters,
        0,
      );
      expect(c.nearby(center, radius: 2000, kind: FacilityKind.bike), isEmpty);
      expect(
        c
            .nearby(center, radius: 35000, kind: FacilityKind.bike)
            .single
            .site
            .name,
        'Uni',
      );
    },
  );

  _Drive setup(WidgetTester t) {
    t.view.physicalSize = const Size(370, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final d = _Drive();
    addTearDown(d.dispose);
    return d;
  }

  testWidgets(
    'offline visits and details stay read-only and lock immediately on motion',
    (t) async {
      final d = setup(t);
      final s = _session(d);
      expect(s.available, isFalse);
      expect(s.plan.route.offline, isTrue);
      var loads = 0;
      d.move(20);
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: FacilityBrowser(
            s,
            load: () async {
              loads++;
              return _sample();
            },
          ),
        ),
      );
      expect(loads, 0);
      expect(find.textContaining('Nur im Stand'), findsOneWidget);
      d.move(0);
      await t.pumpAndSettle();
      expect(loads, 1);
      expect(find.text('Tiefgarage'), findsOneWidget);
      expect(find.text('Uni'), findsNothing);
      await t.tap(find.text('StadtRAD'));
      await t.pumpAndSettle();
      expect(find.textContaining('Kein Treffer'), findsOneWidget);
      await t.tap(find.text('Auf 35 km erweitern'));
      await t.pumpAndSettle();
      expect(find.text('Uni'), findsOneWidget);
      await t.tap(find.text('Auf 2 km begrenzen'));
      await t.tap(find.text('1 · Büro'));
      await t.pumpAndSettle();
      expect(find.text('Uni'), findsOneWidget);
      await t.tap(find.text('2 · Museum'));
      await t.tap(find.text('Alle'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'marktstrasse 4');
      await t.pumpAndSettle();
      expect(find.text('Marktstraße · Nr. 1'), findsNothing);
      await t.tap(find.text('Tiefgarage'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Tarifhinweis · Abruf 3 Tg. alt'),
        findsOneWidget,
      );
      expect(find.textContaining('Kein bestätigter Preis'), findsOneWidget);
      expect(find.text('Zufahrt West'), findsOneWidget);
      expect(find.byType(FilledButton), findsNothing);
      expect(loads, 1);
      d.move(1);
      await t.pumpAndSettle();
      expect(find.textContaining('Nur im Stand'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Tiefgarage'), findsNothing);
      expect(s.plan.stops, [office, home]);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a failed live query exposes a separate local option and no offer',
    (t) async {
      final d = setup(t);
      final s = _session(d, offline: false);
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: ParkingPage(
            s,
            load: (point, {required current, parkRide = false}) async =>
                throw StateError('offline'),
          ),
        ),
      );
      await t.enterText(find.byType(TextField).first, '60');
      await t.tap(find.text('P+R suchen'));
      await t.pumpAndSettle();
      expect(find.text('Parkdaten derzeit nicht verfügbar.'), findsOneWidget);
      expect(find.text('P+R offline ansehen'), findsOneWidget);
      expect(find.text('Zugänge und Kosten prüfen'), findsNothing);
      await t.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: MeterPage(
            s,
            60,
            load: (point, {required current}) async =>
                throw StateError('offline'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Automaten suchen'));
      await t.pumpAndSettle();
      expect(
        find.text('Automatendaten derzeit nicht verfügbar.'),
        findsOneWidget,
      );
      expect(find.text('Parkscheinautomaten offline ansehen'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
}
