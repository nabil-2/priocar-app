import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/road_catalog.dart';
import 'package:priobike/drive/roadwork_match.dart';
import 'package:priobike/drive/roadwork_preview.dart';
import 'package:priobike/drive/route_signs.dart';
import 'package:priobike/drive/street_data.dart';
import 'package:priobike/drive/street_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'roadwork_fixture.dart';
import 'route_signs_test.dart' show row;

Uint8List _encode(Object value) => utf8.encode(jsonEncode(value));

Map<String, dynamic> _catalog() {
  final stamp = workNow.subtract(const Duration(days: 2)).toIso8601String();
  const services = {
    'busfahrstreifen': 'wfs_hh_busfahrstreifen',
    'verkehrskameras': 'wfs_verkehrskameras',
    'verkehr_kameras_internet': 'wfs_verkehrskameras',
    'baustelle': 'hh_wfs_baustellen',
  };
  return {
    'version': 1,
    'asOf': stamp,
    'sources': {
      for (final e in services.entries)
        e.key:
            'https://geodienste.hamburg.de/${e.value}?service=WFS&version=2.0.0&request=GetFeature&typeNames=de.hh.up:${e.key}&srsName=EPSG:4326',
    },
    'layers': {
      'busfahrstreifen': [
        stamp,
        [
          for (var i = 0; i < 350; i++)
            [
              i == 0 ? 'Musterstraße' : 'Querweg $i',
              true,
              false,
              false,
              [10, 53.548, 10, 53.551],
            ],
        ],
      ],
      for (final layer in ['verkehrskameras', 'verkehr_kameras_internet'])
        layer: [
          stamp,
          [
            for (var i = 0; i < 12; i++)
              ['Kamera $i', i == 0 ? 10 : 10.01, 53.55],
          ],
        ],
      'baustelle': [
        stamp,
        [
          for (var i = 0; i < 35; i++)
            [
              i == 0 ? 'Musterstraße / Testort' : 'Querweg $i',
              'täglich 10 bis 13 Uhr',
              'Bauamt',
              '25.12.2026',
              '27.12.2026',
              '2026-12-23T09:00:00',
              10,
              53.55,
            ],
        ],
      ],
    },
  };
}

class _Store extends RoadStore {
  _Store(this.content);
  final Uint8List? content;
  int reads = 0;
  bool changing = false;
  int checks = 0;

  @override
  Future<Uint8List?> read() async {
    reads++;
    return content;
  }

  @override
  Future<DateTime?> checked() async =>
      changing ? workNow.subtract(Duration(minutes: checks++)) : workNow;

  @override
  Future<Uint8List> initial() async {
    final data = _catalog()..['initial'] = true;
    data['layers'].remove('baustelle');
    data['sources'].remove('baustelle');
    return _encode(data);
  }
}

class _Drive extends Drive {
  _Drive({super.roadworkLoader}) : super(places: PlaceLibrary.memory());
  @override
  DateTime now = workNow;
}

Future<void> _open(
  WidgetTester t,
  Widget page,
  String title, {
  http.Client? online,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: page)),
    ),
  );
  await t.pumpAndSettle();
  await t.ensureVisible(find.text(title));
  await t.pumpAndSettle();
  await t.tap(find.text(title));
  await t.pumpAndSettle();
  final button = t.widget<TextButton>(
    find.ancestor(
      of: find.text(online == null ? 'Jetzt prüfen' : 'Jetzt abrufen'),
      matching: find.byWidgetPredicate((w) => w is TextButton),
    ),
  );
  final action = button.onPressed! as Future<void> Function();
  await t.runAsync(
    () => online == null ? action() : http.runWithClient(action, () => online),
  );
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('shipped bus and camera inventory has no temporary or image fields', () {
    final bytes = File('assets/drive/roads.json').readAsBytesSync();
    final raw = utf8.decode(bytes);
    final data = jsonDecode(raw) as Map;
    expect(raw, isNot(contains('baustelle')));
    expect(raw, isNot(contains('anbieter_url')));
    expect(data['licenseUrl'], 'https://www.govdata.de/dl-de/by-2-0');
    expect(data['attribution'], contains('Hamburg'));
    final catalog = RoadCatalog.parse(
      bytes,
      DateTime.parse(data['asOf']),
      initial: true,
    );
    expect(catalog.buses.length, greaterThanOrEqualTo(350));
    expect(catalog.cameras.length, greaterThanOrEqualTo(22));
    expect(catalog.works, isEmpty);
    expect(bytes.length, lessThan(2 * 1024 * 1024));
  });

  test(
    'a stale planning record uses Hamburg windows and no live traffic',
    () async {
      final store = _Store(_encode(_catalog()))..changing = true;
      final catalog = (await RoadCatalog.load(workNow, store: store))!;
      expect(catalog.initial, isFalse);
      expect(catalog.checked, isNull);
      expect(
        catalog.label(catalog.cameraStamp, workNow),
        contains('Prüfzeit unbekannt'),
      );
      expect(catalog.label(catalog.cameraStamp, workNow), contains('veraltet'));
      final path = workRoute(offline: true);
      final matches = matchRoadworks(path, catalog.works, []);
      final notices = roadworkNotices(path, matches, now: workNow, along: 0);
      expect(notices.single.flow, isNull);
      expect(notices.single.match.work.updated, DateTime.utc(2026, 12, 23, 8));
      for (final now in [
        workNow.add(const Duration(hours: 4)),
        workNow.add(const Duration(days: 2)),
      ]) {
        expect(roadworkNotices(path, matches, now: now, along: 0), isEmpty);
      }
    },
  );

  test(
    'a damaged download falls back only to the initial inventories',
    () async {
      for (final change in <void Function(Map)>[
        (m) => m['version'] = 9,
        (m) => m['layers']['baustelle'][1].removeLast(),
        (m) => m['layers']['busfahrstreifen'][1][0][4] = [53.55, 10, 53.56, 10],
        (m) => m['layers']['baustelle'][1][0][4] = '31.11.2026',
        (m) => m['layers']['verkehrskameras'][0] = '2030-01-01T10:00:00Z',
        (m) => m['sources']['baustelle'] = 'https://example.invalid',
        (m) => m['asOf'] = '2030-01-01T00:00:00Z',
      ]) {
        final data = _catalog();
        change(data);
        final result = (await RoadCatalog.load(
          workNow,
          store: _Store(_encode(data)),
        ))!;
        expect(result.initial, isTrue);
        expect(result.works, isEmpty);
      }
    },
  );

  test(
    'signs need explicit save, only the approved box survives a failed lookup',
    () async {
      const point = LatLng(53.55, 10);
      final calls = <Uri>[];
      final client = MockClient((request) async {
        calls.add(request.url);
        if (calls.length > 1) return http.Response('', 503);
        return http.Response.bytes(
          utf8.encode(collection(row(1) + row(2))),
          200,
        );
      });
      addTearDown(client.close);
      final live = await lookupSigns(
        client,
        point,
        workRoute(),
        [],
        workNow,
        online: true,
      );
      expect(live.stored, isFalse);
      expect(await SavedSigns.exists(), isFalse);
      expect(await SavedSigns.save(point, live.data!), isTrue);
      final later = workNow.add(const Duration(days: 4));
      for (final online in [false, true]) {
        final saved = await lookupSigns(
          client,
          point,
          workRoute(offline: true),
          [],
          later,
          online: online,
        );
        expect(saved.stored, isTrue);
        expect(saved.data!.stamp, workNow);
        expect(saved.groups.single.signs.last.text, '22–6 h');
      }
      expect(calls, [signUrl(point)]);
      expect(await SavedSigns.read(const LatLng(53.56, 10), later), isNull);
      expect(
        await SavedSigns.read(
          point,
          workNow.subtract(const Duration(seconds: 1)),
        ),
        isNull,
      );
      final fail = await lookupSigns(
        client,
        point,
        workRoute(),
        [],
        later,
        online: true,
      );
      expect(fail.stored, isTrue);
      expect(fail.data!.rows, hasLength(2));
      expect(calls, hasLength(2));
      expect(
        await SavedSigns.save(const LatLng(53.56, 10), live.data!),
        isFalse,
      );
      expect(await SavedSigns.remove(), isTrue);
      expect(await SavedSigns.read(point, later), isNull);
    },
  );

  testWidgets(
    'a saved sign section discloses age and gaps and can be deleted offline',
    (t) async {
      final path = workRoute(offline: true, lat: [53.549, 53.551]);
      final drive = _Drive()..now = workNow.add(const Duration(days: 5));
      addTearDown(drive.dispose);
      final signs = readSigns(utf8.encode(collection(row(1))), workNow);
      expect(
        await SavedSigns.save(
          const LatLng(53.55, 10),
          StreetData(signs.rows, signs.stamp, true),
        ),
        isTrue,
      );
      await _open(t, SignPreview(drive, path), 'Verkehrszeichen in Hamburg');
      expect(find.textContaining('Stand veraltet'), findsOneWidget);
      expect(find.textContaining('unvollständig'), findsOneWidget);
      expect(find.textContaining('274-30'), findsOneWidget);
      expect(find.text('Jetzt abrufen'), findsNothing);
      final delete = find.text('Gespeicherten Ausschnitt löschen');
      await t.ensureVisible(delete);
      await t.pumpAndSettle();
      await t.tap(delete);
      await t.pumpAndSettle();
      expect(find.textContaining('274-30'), findsNothing);
      expect(await SavedSigns.exists(), isFalse);
    },
  );

  testWidgets('a successful manual query only persists after the save button', (
    t,
  ) async {
    final drive = _Drive();
    addTearDown(drive.dispose);
    await t.runAsync(() async {
      await drive.routing.restore(await SharedPreferences.getInstance());
    });
    final calls = <Uri>[];
    final client = MockClient((request) async {
      calls.add(request.url);
      return http.Response.bytes(utf8.encode(collection(row(1))), 200);
    });
    final path = workRoute(lat: [53.549, 53.551]);
    await _open(
      t,
      StreetPreview(drive, path),
      'Verkehrszeichen in Hamburg',
      online: client,
    );
    expect(await SavedSigns.exists(), isFalse);
    expect(calls, [signUrl(const LatLng(53.55, 10))]);
    final save = find.text('Diesen Ausschnitt offline speichern');
    await t.ensureVisible(save);
    await t.pumpAndSettle();
    await t.tap(save);
    await t.pumpAndSettle();
    expect(find.text('Ausschnitt gespeichert.'), findsOneWidget);
    expect(await SavedSigns.exists(), isTrue);
    drive.routing.setMunicipal(false);
    await t.pumpAndSettle();
    expect(find.textContaining('274-30'), findsNothing);
    expect(find.text('Jetzt prüfen'), findsOneWidget);
    expect(calls, hasLength(1));
  });

  testWidgets(
    'failed camera requests use local inventory without links or traffic',
    (t) async {
      final drive = _Drive();
      addTearDown(drive.dispose);
      await t.runAsync(() async {
        await drive.routing.restore(await SharedPreferences.getInstance());
      });
      final calls = <Uri>[];
      final client = MockClient((request) async {
        calls.add(request.url);
        return http.Response('', 503);
      });
      final store = _Store(_encode(_catalog()));
      await _open(
        t,
        StreetPreview(drive, workRoute(), store: store),
        'Verkehrskameras in Hamburg',
        online: client,
      );
      expect(calls, hasLength(2));
      expect(
        calls.any((uri) => uri.queryParameters.containsKey('bbox')),
        isFalse,
      );
      expect(find.text('Kamera 0'), findsOneWidget);
      expect(find.textContaining('Offline-Bestand'), findsOneWidget);
      expect(find.textContaining('Quelle der Verkehrskameras'), findsNothing);
      expect(find.textContaining('Verkehrslage meldet'), findsNothing);
      expect(store.reads, 1);
    },
  );

  for (final title in [
    'Busspuren in Hamburg',
    'Verkehrskameras in Hamburg',
    'Baustellen in Hamburg',
  ]) {
    testWidgets('offline routing only reads local data for $title', (t) async {
      var calls = 0;
      final drive = _Drive(
        roadworkLoader: (_, _) async {
          calls++;
          throw StateError('unexpected network');
        },
      );
      addTearDown(drive.dispose);
      await t.runAsync(() async {
        await drive.routing.restore(await SharedPreferences.getInstance());
      });
      final path = workRoute(offline: true),
          store = _Store(_encode(_catalog()));
      final page = title.startsWith('Baustellen')
          ? RoadworkPreview(drive, [path], 0, store: store)
          : StreetPreview(drive, path, store: store);
      await _open(t, page, title);
      expect(find.textContaining('Stand veraltet'), findsOneWidget);
      expect(
        find.textContaining(
          title.startsWith('Bus')
              ? 'Busspur möglich'
              : title.startsWith('Verkehr')
              ? 'Kamera 0'
              : 'Geschätzte Durchfahrt',
        ),
        findsOneWidget,
      );
      expect(find.text('Jetzt abrufen'), findsNothing);
      expect(store.reads, 1);
      expect(calls, 0);
      expect(drive.routing.roadworks.snapshot, isNull);
      expect(drive.routing.roadworkAhead, isNull);
      expect(drive.routing.busLanes.snapshot, isNull);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('failed fresh request allows the dated planning lookup only', (
    t,
  ) async {
    var calls = 0;
    final drive = _Drive(
      roadworkLoader: (_, _) async {
        calls++;
        throw const FormatException('failed');
      },
    );
    addTearDown(drive.dispose);
    await t.runAsync(() async {
      await drive.routing.restore(await SharedPreferences.getInstance());
    });
    final page = RoadworkPreview(
      drive,
      [workRoute()],
      0,
      store: _Store(_encode(_catalog())),
    );
    await _open(t, page, 'Baustellen in Hamburg');
    expect(calls, 1);
    expect(find.textContaining('Kein aktueller Datenstand'), findsOneWidget);
    expect(find.textContaining('Geschätzte Durchfahrt'), findsOneWidget);
    expect(drive.routing.roadworks.snapshot, isNull);
  });
}
