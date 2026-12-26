import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/passage_preview.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/rail_source.dart';
import 'package:priobike/drive/regional_trains.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'passage_test.dart' show schedule, realtime;
import 'roadwork_fixture.dart';

class _Local implements RailStore {
  _Local(this.bytes, this.at);
  final Uint8List? bytes;
  DateTime? at;
  int reads = 0;
  @override
  Future<DateTime?> checked() async => at;
  @override
  Future<Uint8List?> read() async {
    reads++;
    return bytes;
  }
}

Uint8List issue({String? exceptions}) {
  final archive = ZipDecoder().decodeBytes(schedule());
  void add(String file, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile('$file.txt', bytes.length, bytes));
  }

  add('feed_info', 'feed_version\nlatest-free-20261226');
  if (exceptions != null) {
    add('calendar_dates', 'service_id,date,exception_type\n$exceptions');
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

void main() {
  test(
    'offline suppresses even a fresh cancellation and marks missing evidence',
    () async {
      final trains = await RegionalSchedule(issue()).corridor(workNow);
      final rt = TrainRealtime.decode(realtime(status: 3), trains, workNow);
      final message = railSummary(
        (trains: trains, realtime: rt, received: workNow),
        workNow,
        workNow.add(const Duration(seconds: 247)),
        offline: true,
      );
      expect(message, contains('Ausfälle und Verspätungen unbekannt'));
      expect(message, contains('Schrankenstellung unbekannt'));
      expect(message, contains('90. Perzentil'));
      expect(message, isNot(contains('ausgefallen')));
      expect(message, isNot(contains('Echtzeitstand')));
    },
  );

  test('stale but applicable package survives failed refresh', () async {
    final old = workNow.subtract(const Duration(hours: 25));
    var requests = 0;
    final result = await loadRailPlan<int>(
      now: workNow,
      online: () => true,
      store: _Local(issue(), old),
      download: () async {
        requests++;
        throw http.ClientException('timeout');
      },
      decode: (bytes, at) async {
        final data = RegionalSchedule(bytes);
        return ((await data.corridor(at)).length, await data.edition());
      },
    );
    expect(requests, 1);
    expect(result.stale(workNow), isTrue);
    expect(result.checked, old);
    expect(result.local, isTrue);
    expect(result.data, 2);
  });

  test(
    'offline passage has no transport, even after an online match',
    () async {
      final urls = <Uri>[];
      final client = MockClient((r) async {
        urls.add(r.url);
        return http.Response.bytes(realtime(), 200);
      });
      final local = _Local(issue(), workNow);
      final online = await regionalPassage(
        client,
        workNow,
        workNow,
        online: () => true,
        store: local,
        clock: () => workNow,
      );
      expect(online.failure, isNull);
      expect(online.realtime!.updates, isNotEmpty);
      expect(
        urls.single.toString(),
        'https://realtime.gtfs.de/realtime-free.pb',
      );
      final offline = await regionalPassage(
        client,
        workNow,
        workNow,
        online: () => false,
        store: local,
      );
      expect(offline.realtime, isNull);
      expect(offline.plan!.local, isTrue);
      expect(offline.plan!.data, hasLength(2));
      expect(offline.plan!.label(workNow), contains('Ausgabe 26.12.2026'));
      expect(offline.plan!.stale(workNow), isFalse);
      expect(urls, hasLength(1));
    },
  );

  test(
    'old check, lost check, missing file, corrupt file and missing day differ',
    () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('', 500);
      });
      Future<RailPassage> read(_Local store, [DateTime? at]) => regionalPassage(
        client,
        workNow,
        at ?? workNow,
        online: () => false,
        store: store,
      );
      final old = _Local(issue(), workNow.subtract(const Duration(hours: 24)));
      expect((await read(old)).plan!.label(workNow), contains('veraltet'));
      old.at = null;
      expect(
        (await read(old)).plan!.label(workNow),
        contains('Prüfzeit unbekannt'),
      );
      expect((await read(_Local(null, null))).failure, contains('gespeichert'));
      expect(
        (await read(_Local(Uint8List(20), workNow))).failure,
        contains('nicht lesbar'),
      );
      // Sunday has no active service although Saturday's schedule is present.
      expect(
        (await read(old, DateTime.utc(2026, 12, 27, 10))).failure,
        contains('diesen Tag'),
      );
      expect(calls, 0);
    },
  );

  test(
    'calendar additions, removal, invalid or contradictory exceptions',
    () async {
      for (final exceptions in ['a,20261226,1\na,20261226,2', 'a,20261226,3']) {
        await expectLater(
          RegionalSchedule(issue(exceptions: exceptions)).activeDays(workNow),
          throwsFormatException,
        );
      }
      final (_, active) = await RegionalSchedule(
        issue(),
      ).activeDays(workNow, longVisit: true);
      expect(active['20261226'], {'b'});
      expect(active['20261225'], {'a'});
      expect(active['20261227'], isEmpty);
      expect(active, hasLength(4));
      expect(railDay(DateTime.utc(2026, 12, 25, 23)), '20261226');
    },
  );

  test(
    'no package needed online, revocation prevents subsequent RT or reuse offline',
    () async {
      var online = true;
      final urls = <Uri>[];
      final client = MockClient((r) async {
        urls.add(r.url);
        return http.Response.bytes(
          r.url.host == 'download.gtfs.de' ? issue() : realtime(),
          200,
        );
      });
      final empty = _Local(null, null);
      final result = await regionalPassage(
        client,
        workNow,
        workNow,
        online: () => online,
        store: empty,
        clock: () => workNow,
      );
      expect(result.plan!.local, isFalse);
      expect(urls.map((u) => u.toString()), [
        'https://download.gtfs.de/germany/rv_free/latest.zip',
        'https://realtime.gtfs.de/realtime-free.pb',
      ]);
      online = false;
      final offline = await regionalPassage(
        client,
        workNow,
        workNow,
        online: () => online,
        store: empty,
      );
      expect(offline.plan, isNull);
      expect(offline.realtime, isNull);
      expect(urls, hasLength(2));
      online = true;
      final stopped = await regionalPassage(
        MockClient((_) async {
          online = false;
          return http.Response.bytes(realtime(), 200);
        }),
        workNow,
        workNow,
        store: _Local(issue(), workNow),
        online: () => online,
      );
      expect(stopped.plan!.local, isTrue);
      expect(stopped.realtime, isNull);
    },
  );

  testWidgets('Koppeldamm on an offline route remains available while parked', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final drive = Drive(places: PlaceLibrary.memory());
    addTearDown(drive.dispose);
    await tester.runAsync(() async {
      await drive.routing.restore(await SharedPreferences.getInstance());
    });
    drive.offlineMode = true;
    drive.routing.setMunicipal(false);
    final store = _Local(null, null);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PassagePreview(
              drive,
              workRoute(
                offline: true,
                street: 'Koppeldamm',
                lon: 9.705615,
                lat: [53.703, 53.707],
              ),
              store: store,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('Bahnübergang Koppeldamm'));
    await tester.pumpAndSettle();
    expect(store.reads, 0);
    expect(find.text('Jetzt abrufen'), findsNothing);
    await tester.tap(find.text('Jetzt prüfen'));
    await tester.pumpAndSettle();
    expect(store.reads, 1);
    expect(
      find.textContaining('Kein Offline-Fahrplan gespeichert.'),
      findsOneWidget,
    );
    expect(find.textContaining('Schrankenstellung unbekannt.'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });
}
