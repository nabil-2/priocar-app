import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _a = Place('Müllerstraße 37, 20357 Hamburg', LatLng(53.55841, 9.96431));
const _b = Place('Hamburg Hbf', LatLng(53.5526, 10.0067));
const _c = Place('Museum', LatLng(53.5491, 10.0038));

class _Routes extends RouteService {
  Completer<void>? wait;
  bool fail = false;

  @override
  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    if (wait != null) await wait!.future;
    if (fail) throw const RouteException('Offline');
    return DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [here.longitude, here.latitude],
              [destination.longitude, destination.latitude],
            ],
          },
        },
      ],
    });
  }
}

class _Drive extends Drive {
  _Drive(_Routes routes)
    : super(services: routes, places: PlaceLibrary.memory()) {
    here = const LatLng(53.55, 9.99);
    live = false;
  }

  @override
  bool get located => here != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saved place, nickname, tag and history survive a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final first = PlaceLibrary();
    // Edits during cold start must wait for the initial read.
    expect(
      await first.save(_a, label: '  Café   an der Ecke  ', tag: PlaceTag.home),
      isTrue,
    );
    expect(await first.record(first.saved.single.place), isTrue);
    expect(await first.record(_a), isTrue);
    expect(await first.setHistoryEnabled(false), isTrue);
    first.dispose();

    final second = PlaceLibrary();
    await second.ready;
    final entry = second.tagged(PlaceTag.home)!;
    expect(entry.place.name, 'Café an der Ecke');
    expect(entry.original.name, _a.name);
    expect(entry.original.point, _a.point);
    expect(entry.visits, 2);
    expect(second.historyEnabled, isFalse);
    await second.record(_b);
    expect(second.recent, [entry]);
    expect(second.frequent, [entry]);
    await second.clearHistory();
    second.dispose();

    final last = PlaceLibrary();
    await last.ready;
    expect(last.recent, isEmpty);
    expect(last.saved.single.original.point, _a.point);
    expect(last.saved.single.lastUsed, isNull);
    expect(last.historyEnabled, isFalse);
    last.dispose();
  });

  test(
    'Home and Work are unique and reassignment does not drop the old pin',
    () async {
      final library = PlaceLibrary.memory();
      await library.save(_a, tag: PlaceTag.home);
      expect(library.saved.single.place.name, 'Zuhause');
      await library.record(_a);
      await library.save(_b, label: 'Office', tag: PlaceTag.work);
      await library.save(_c, tag: PlaceTag.home);
      expect(library.tagged(PlaceTag.home)?.original, isNotNull);
      expect(library.tagged(PlaceTag.home)?.original.point, _c.point);
      expect(library.tagged(PlaceTag.work)?.place.name, 'Office');
      expect(library.find(_a)?.tag, PlaceTag.normal);
      expect(library.find(_a)?.saved, isTrue);
      expect(library.find(_a)?.visits, 1);
      expect(library.saved.length, 3);
      await library.save(_c, tag: PlaceTag.work);
      expect(library.tagged(PlaceTag.home), isNull);
      expect(library.find(_b)?.place.name, 'Office');
      expect(library.tagged(PlaceTag.work)?.place.name, 'Arbeit');
    },
  );

  test('rename and delete keep history independent, and vice versa', () async {
    final library = PlaceLibrary.memory();
    await library.record(_a);
    await library.save(_a, label: 'Treffpunkt');
    await library.save(library.saved.single.place, label: 'Training');
    expect(library.saved.single.place.name, 'Training');
    expect(library.saved.single.original.name, _a.name);
    await library.unsave(library.saved.single.place);
    expect(library.saved, isEmpty);
    expect(library.recent.single.place.name, _a.name);
    expect(library.recent.single.visits, 1);
    await library.forget(_a);
    expect(library.suggestions(''), isEmpty);
    await library.save(_b);
    await library.record(_b);
    await library.forget(_b);
    expect(library.saved.single.lastUsed, isNull);
    expect(library.recent, isEmpty);
    await library.unsave(_b);
    expect(library.suggestions(''), isEmpty);
  });

  test(
    'ranking adapts to a changed commute without keeping individual trip times',
    () async {
      var now = DateTime.utc(2026, 1);
      final library = PlaceLibrary.memory(clock: () => now);
      for (var i = 0; i < 5; i++) {
        await library.record(_a);
      }
      await library.record(_b);
      expect(library.frequent.single.original.point, _a.point);
      await library.record(_b);
      expect(library.frequent.first.original.point, _a.point);
      now = now.add(const Duration(days: 100));
      await library.record(_b);
      await library.record(_c);
      expect(library.frequent.first.original.point, _b.point);
      expect(library.recent.map((e) => e.original.point), [
        _c.point,
        _b.point,
        _a.point,
      ]);
      expect(library.find(_a)?.visits, 5);
    },
  );

  test(
    'local search ranks aliases, tags, address words, spelling variants and coordinates',
    () async {
      final library = PlaceLibrary.memory();
      await library.save(_a, label: 'Café Nord', tag: PlaceTag.work);
      await library.record(_b);
      await library.save(_c, label: 'Museum Hamburg');
      for (final query in [
        'Cafe',
        'nord Café',
        'Muellerstrasse',
        'MULLER',
        '20357 37',
        'Arbeit',
        'buero',
        '53.55841, 9.96431',
      ]) {
        expect(
          library.suggestions(query).single.original.point,
          _a.point,
          reason: query,
        );
      }
      expect(library.suggestions('Hamburg').first.original.point, _b.point);
      expect(library.suggestions('Bahnhof München'), isEmpty);
      expect(library.suggestions('   ').first.tag, PlaceTag.work);
    },
  );

  test(
    'five car rows cover shortcuts, frequent places, latest and saved, without duplicate pins',
    () async {
      final library = PlaceLibrary.memory();
      await library.save(_a, tag: PlaceTag.home);
      await library.save(_b, tag: PlaceTag.work);
      await library.record(_c);
      await library.record(_c);
      const latest = Place('Weg', LatLng(52, 11));
      const saved = Place('Park', LatLng(53, 12));
      await library.record(latest);
      await library.save(saved);
      expect(library.suggestions('').map((e) => e.original.point), [
        _a.point,
        _b.point,
        _c.point,
        latest.point,
        saved.point,
      ]);
      await library.record(_a);
      await library.record(_a);
      expect(library.suggestions(''), hasLength(5));
    },
  );

  test(
    'coordinate jitter resolves to one place without mixing locations with the same name',
    () async {
      final library = PlaceLibrary.memory();
      const nearby = Place('Pin', LatLng(53.55844, 9.96432));
      const other = Place('Pin', LatLng(53.55859, 9.96431));
      await library.save(_a, label: 'Tor');
      await library.record(nearby);
      await library.record(other);
      expect(library.find(nearby)?.place.name, 'Tor');
      expect(library.find(nearby)?.place.point, _a.point);
      expect(library.recent, hasLength(2));
      expect(library.find(other)?.saved, isFalse);
      expect(
        PlaceLibrary.same(
          const Place('A', LatLng(0, 0)),
          const Place('B', LatLng(0, 180)),
        ),
        isFalse,
      );
      expect(await library.save(const Place('', LatLng(0, 0))), isFalse);
      expect(
        await library.record(const Place('Invalid', LatLng(99, 0))),
        isFalse,
      );
    },
  );

  test(
    'history retains more than 100 unique destinations until cleared',
    () async {
      final library = PlaceLibrary.memory();
      await library.save(_a);
      await library.record(_a);
      for (var i = 0; i < 101; i++) {
        final next = Place('Stelle $i', LatLng(52 + i / 1000, 9));
        await library.record(next);
        await library.save(next);
      }
      expect(library.recent, hasLength(102));
      expect(library.recent.last.original.name, _a.name);
      expect(library.find(_a)?.lastUsed, isNotNull);
      expect(library.saved, hasLength(102));
      await library.clearHistory();
      expect(library.recent, isEmpty);
      expect(library.saved, hasLength(102));
    },
  );

  test(
    'cold read, concurrent actions, opt-out and clear are applied in order',
    () async {
      final gate = Completer<String?>();
      final firstWrite = Completer<bool>();
      final writes = <String>[];
      final library = PlaceLibrary(
        read: () => gate.future,
        write: (json) async {
          writes.add(json);
          return writes.length == 1 ? firstWrite.future : true;
        },
      );
      final actions = [
        library.record(_a),
        library.save(_b, tag: PlaceTag.work),
        library.clearHistory(),
        library.setHistoryEnabled(false),
        library.record(_c),
      ];
      expect(writes, isEmpty);
      gate.complete(null);
      await Future<void>.delayed(Duration.zero);
      expect(writes, hasLength(1));
      expect(library.recent, isEmpty);
      firstWrite.complete(true);
      expect(await Future.wait(actions), everyElement(isTrue));
      expect(writes, hasLength(4));
      expect(library.historyEnabled, isFalse);
      expect(library.recent, isEmpty);
      expect(library.saved.single.original.point, _b.point);
      expect(writes.last, isNot(contains(_a.name)));
      expect(writes.last, isNot(contains(_c.name)));
      await library.setHistoryEnabled(true);
      await library.record(_c);
      expect(library.recent.single.original.point, _c.point);
    },
  );

  test(
    'recover valid entries, reject malformed or unreadable libraries without overwriting',
    () async {
      var writes = 0;
      final library = PlaceLibrary(
        read: () async => jsonEncode({
          'enabled': false,
          'items': [
            null,
            {'name': 'Bad', 'lat': 91, 'lon': 10, 'saved': true},
            {
              'name': 'Punkt',
              'lat': 0,
              'lon': 0,
              'saved': true,
              'time': -1,
              'count': 4,
            },
            {'name': 'Duplicate', 'lat': 0, 'lon': 0, 'saved': true},
          ],
        }),
        write: (_) async => true,
      );
      await library.ready;
      expect(library.saved.single.original.name, 'Punkt');
      expect(library.recent, isEmpty);
      expect(library.historyEnabled, isFalse);
      final broken = PlaceLibrary(
        read: () async => '{bad',
        write: (_) async {
          writes++;
          return true;
        },
      );
      expect(await broken.save(_a), isFalse);
      expect(broken.failed, isTrue);
      expect(writes, 0);
    },
  );

  test(
    'a failed write does not hide a bookmark or prevent a later retry',
    () async {
      var writes = 0;
      final library = PlaceLibrary(
        read: () async => null,
        write: (_) async => ++writes != 2,
      );
      await library.save(_a);
      expect(await library.unsave(_a), isFalse);
      expect(library.saved.single.original.point, _a.point);
      expect(library.failed, isTrue);
      expect(await library.unsave(_a), isTrue);
      expect(library.failed, isFalse);
      expect(library.saved, isEmpty);
    },
  );

  test(
    'count only committed journeys, exclude re-routes, fallback, cancellation, failures and demo',
    () async {
      final routes = _Routes();
      final drive = _Drive(routes);
      addTearDown(drive.dispose);
      final library = drive.places;
      drive.demo = true;
      await drive.navigate(_a);
      drive.stopRoute();
      drive.demo = false;
      routes.fail = true;
      expect(await drive.navigate(_b), 'Offline');
      routes.fail = false;
      routes.wait = Completer<void>();
      final delayed = drive.navigate(_b);
      drive.cancelPhoneRequest();
      routes.wait!.complete();
      await delayed;
      routes.wait = null;
      await Future<void>.delayed(Duration.zero);
      expect(library.recent, isEmpty);
      await drive.navigate(_c);
      await drive.navigate(_c);
      await drive.continueRoute(_c);
      await Future<void>.delayed(Duration.zero);
      expect(library.recent.single.visits, 1);
      drive.stopRoute();
      await drive.navigate(_c);
      await Future<void>.delayed(Duration.zero);
      expect(library.frequent.single.visits, 2);
    },
  );
}
