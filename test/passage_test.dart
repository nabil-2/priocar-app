import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/passage_delay.dart';
import 'package:priobike/drive/passage_preview.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/regional_trains.dart';
import 'package:priobike/drive/route_check.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'roadwork_fixture.dart';

Uint8List schedule({bool frequency = false}) {
  final archive = Archive();
  void add(String file, String text) {
    final bytes = utf8.encode(text);
    archive.addFile(ArchiveFile('$file.txt', bytes.length, bytes));
  }

  add('agency', 'agency_timezone\nEurope/Berlin');
  add(
    'calendar',
    'service_id,start_date,end_date,friday,saturday,sunday\na,20261225,20261227,1,1,0',
  );
  add(
    'calendar_dates',
    'service_id,date,exception_type\na,20261226,2\nb,20261226,1',
  );
  add('stops', 'stop_id,stop_name\nx,"Tornesch, Test"\ny,Elmshorn');
  add(
    'stop_times',
    'trip_id,stop_id,stop_sequence,departure_time,arrival_time\n'
        'north,x,4,24:01:00,24:00:00\nnorth,y,5,24:08:00,24:06:00\n'
        'south,y,2,11:00:00,10:58:00\nsouth,x,3,11:06:00,11:05:00\n'
        'gap,x,1,11:00:00,10:58:00\ngap,y,3,11:06:00,11:05:00',
  );
  add('trips', 'trip_id,service_id\nnorth,a\nsouth,b\ngap,b');
  if (frequency) add('frequencies', 'trip_id\nnorth');
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}

List<int> n(int x) => x < 128 ? [x] : [128 | (x & 127), ...n(x >> 7)];
List<int> v(int k, int x) => [k << 3, ...n(x)];
List<int> b(int k, List<int> bytes) => [
  (k << 3) | 2,
  ...n(bytes.length),
  ...bytes,
];
Uint8List realtime({
  int status = 0,
  bool skip = false,
  String day = '20261226',
  bool duplicate = false,
}) {
  final update = b(
    2,
    b(3, [
      ...b(1, [
        ...b(1, utf8.encode('south')),
        ...b(3, utf8.encode(day)),
        ...v(4, status),
      ]),
      ...b(2, [...v(1, 2), ...b(3, v(1, 120)), if (skip) ...v(5, 1)]),
      ...b(2, [...v(1, 3), ...b(2, v(1, 120))]),
    ]),
  );
  return Uint8List.fromList([
    ...b(1, v(3, workNow.millisecondsSinceEpoch ~/ 1000)),
    ...update,
    if (duplicate) ...update,
  ]);
}

void main() {
  DateTime t(int s) => workNow.add(Duration(seconds: s));
  Closure w(int a, int b) => (start: t(a), end: t(b));
  test('merge overlapping trains once, half-open end, preserve real gaps', () {
    final windows = [w(55, 125), w(20, 80)];
    expect(mergeClosures(windows), [w(20, 125)]);
    expect(passageWait(windows, t(40), inflow: 0, discharge: .5), 85);
    expect(passageWait(windows, t(125), inflow: 0, discharge: .5), 0);
    expect(passageWait(windows, t(19), inflow: 0, discharge: .5), 0);
    expect(mergeClosures([w(10, 20), w(21, 30)]), hasLength(2));
  });
  test(
    'serve existing queue across a second closure, condition on observed wait',
    () {
      expect(
        passageWait([w(0, 20), w(25, 35)], t(20), inflow: .25, discharge: .5),
        20,
      );
      expect(passageWait([w(0, 20)], t(24), inflow: .25, discharge: .5), 8);
      expect(passageWait([w(0, 20)], t(50), inflow: .25, discharge: .5), 0);
      expect(passageWait([], t(0), inflow: 0, discharge: 0), isNull);
      final estimate = scenarioDelay([t(0), t(30)], t(0))!;
      expect(estimate.p90, greaterThan(estimate.mean));
      expect(
        scenarioDelay([t(0), t(30)], t(0), queued: true)!.mean,
        greaterThan(estimate.mean),
      );
      expect(
        scenarioDelay(
          [t(0)],
          t(0),
          alreadyStopped: const Duration(minutes: 10),
        ),
        isNull,
      );
    },
  );
  test(
    'service date, exception, adjacent stops, after midnight, DST',
    () async {
      final trains = await RegionalSchedule(schedule()).corridor(workNow);
      expect(trains, hasLength(2));
      expect(trains.first.from.at, DateTime.utc(2026, 12, 25, 23, 1));
      expect(trains.last.passage(), t(247));
      expect(trains.last.passage(TrainUpdate(departure: t(600))), t(847));
      expect(
        serviceTime(DateTime.utc(2026, 3, 29), '03:00:00'),
        DateTime.utc(2026, 3, 29, 1),
      );
      expect(
        serviceTime(DateTime.utc(2026, 10, 25), '02:00:00'),
        DateTime.utc(2026, 10, 25, 1),
      );
      expect(serviceTime(workNow, '25:80:00'), isNull);
      await expectLater(
        RegionalSchedule(schedule(frequency: true)).corridor(workNow),
        throwsFormatException,
      );
    },
  );
  test(
    'day-specific delays, skipped stops, cancellation, stale and conflicting updates',
    () async {
      final trains = await RegionalSchedule(schedule()).corridor(workNow);
      final train = trains.last;
      TrainUpdate? decode(Uint8List bytes) =>
          TrainRealtime.decode(bytes, trains, workNow).updates[train.key];
      expect(train.passage(decode(realtime())), t(367));
      expect(decode(realtime(day: '20261225')), isNull);
      expect(decode(realtime(duplicate: true)), isNull);
      expect(decode(realtime(skip: true))!.skipped, isTrue);
      expect(decode(realtime(skip: true))!.departure, isNull);
      expect(train.passage(decode(realtime(status: 3))), isNull);
      expect(
        () => TrainRealtime.decode(realtime(), trains, t(120)),
        throwsFormatException,
      );
      expect(() => decode(Uint8List.fromList([10, 42])), throwsFormatException);
      final board = (
        trains: trains,
        realtime: TrainRealtime.decode(realtime(status: 3), trains, workNow),
        received: workNow,
      );
      expect(railSummary(board, workNow, t(254)), contains('1 ausgefallen'));
      final stale = railSummary(board, t(121), t(254));
      expect(stale, contains('0 ausgefallen'));
      expect(stale, contains('90. Perzentil'));
      expect(stale, isNot(contains('Schranke offen')));
    },
  );
  test('public downloads enforce HTTPS, response limit and status', () async {
    final client = MockClient(
      (r) async => http.Response('xx', r.url.path == '/bad' ? 302 : 200),
    );
    for (final url in [
      'http://example.org',
      'https://example.org/bad',
      'https://example.org',
    ]) {
      await expectLater(
        publicBytes(client, Uri.parse(url), limit: 1),
        throwsFormatException,
      );
    }
    client.close();
  });
  testWidgets(
    'route match in both directions, no parallel street or automatic fetch',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final drive = Drive(places: PlaceLibrary.memory());
      addTearDown(drive.dispose);
      await tester.runAsync(() async {
        await drive.routing.restore(await SharedPreferences.getInstance());
      });
      Future<void> mount(Widget child) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );
      for (final direction in [-1, 1]) {
        await mount(
          PassagePreview(
            drive,
            workRoute(
              street: 'Koppeldamm',
              lon: 9.705615,
              lat: [53.705117 - direction * .002, 53.705117 + direction * .002],
            ),
          ),
        );
        expect(find.textContaining('Bahnübergang'), findsOneWidget);
      }
      await mount(
        PassagePreview(
          drive,
          workRoute(street: 'Koppeldamm', lon: 9.706615, lat: [53.703, 53.707]),
        ),
      );
      expect(find.textContaining('Bahnübergang'), findsNothing);
      final pending = Completer<String>();
      var calls = 0;
      await mount(
        RouteCheck<String>(
          drive: drive,
          route: workRoute(),
          title: 'Prüfen',
          disclosure: 'Quelle',
          query: (_) {
            calls++;
            return pending.future;
          },
          describe: (s, _) => Text(s),
        ),
      );
      await tester.tap(find.text('Prüfen'));
      await tester.pumpAndSettle();
      expect(calls, 0);
      await tester.tap(find.text('Jetzt abrufen'));
      await tester.pump();
      expect(calls, 1);
      drive.routing.setMunicipal(false);
      pending.complete('Verspätet');
      await tester.pumpAndSettle();
      expect(find.text('Verspätet'), findsNothing);
      expect(find.text('Jetzt abrufen'), findsNothing);
    },
  );
}
