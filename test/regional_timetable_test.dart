import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/municipal_data.dart';
import 'package:priobike/drive/regional_timetable.dart';
import 'package:priobike/drive/rail_connection.dart' show RailResponse;
import 'package:priobike/drive/regional_trains.dart';
import 'package:priobike/drive/route.dart';

Uint8List sample({bool restricted = false, bool rules = false}) {
  final a = Archive();
  void table(String name, String text) {
    final data = utf8.encode(text);
    a.addFile(ArchiveFile('$name.txt', data.length, data));
  }

  table('agency', 'agency_timezone\nEurope/Berlin');
  table(
    'stops',
    '''stop_id,stop_name,stop_lat,stop_lon,parent_station,location_type
a,Park,53.5,10,,1
p,Gleis,53.5,10,a,0
b,Mitte,53.55,10,,0
c,Park,53.58,10,,0''',
  );
  table('routes', 'route_id,route_type,route_short_name\nr,2,R');
  table(
    'calendar',
    'service_id,start_date,end_date,monday,tuesday,wednesday,thursday,friday,saturday,sunday\nold,20260101,20261231,1,1,1,1,1,1,1',
  );
  table(
    'calendar_dates',
    'service_id,date,exception_type\nold,20260101,2\ns,20260101,1',
  );
  table('trips', 'trip_id,route_id,service_id\n1,r,s\n2,r,s\n3,r,old\n4,r,s');
  table(
    'stop_times',
    '''trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type,drop_off_type
1,p,1,23:30:00,23:30:00,${restricted ? '1' : '0'},0
1,b,8,23:50:00,23:50:00,0,0
2,b,1,24:30:00,24:30:00,0,0
2,p,8,24:50:00,24:50:00,0,0
3,p,1,23:32:00,23:32:00,0,0
3,b,8,23:38:00,23:38:00,0,0
4,c,1,23:30:00,23:30:00,0,0
4,b,3,23:50:00,23:50:00,0,0''',
  );
  if (rules) table('transfers', 'from_stop_id,to_stop_id,transfer_type\np,b,3');
  return Uint8List.fromList(ZipEncoder().encode(a)!);
}

List<int> integer(int n) => [
  if (n > 127) ...[(n & 127) | 128, ...integer(n >> 7)] else n,
];
List<int> field(int key, List<int> b) => [
  8 * key + 2,
  ...integer(b.length),
  ...b,
];
Uint8List rt(
  DateTime time, {
  String day = '20260101',
  String? clock,
  bool skipped = false,
  bool cancel = false,
}) {
  final trip = [
    ...field(1, utf8.encode('1')),
    if (clock != null) ...field(2, utf8.encode(clock)),
    ...field(3, utf8.encode(day)),
    if (cancel) ...[32, 3],
  ];
  final stop = [
    8,
    1,
    if (skipped) ...[40, 1] else ...field(3, [8, 120]),
  ];
  final update = [...field(1, trip), ...field(2, stop)];
  return Uint8List.fromList([
    ...field(1, [24, ...integer(time.millisecondsSinceEpoch ~/ 1000)]),
    ...field(2, field(3, update)),
  ]);
}

void main() {
  final now = DateTime.utc(2026, 1, 1, 22);
  Future<RailResponse> read({
    bool restricted = false,
    Uint8List? bytes,
    bool stairs = false,
  }) async {
    final b = await RegionalTimetable.read(sample(restricted: restricted), now);
    return b.connections(
      (
        from: b.stops.firstWhere((s) => s.id == 'a'),
        to: b.stops.firstWhere((s) => s.id == 'b'),
        via: null,
        changeMinutes: 0,
        start: now,
        until: now.add(const Duration(hours: 2)),
        stepFree: stairs,
      ),
      () => true,
      clock: () => now,
      updates: () async => bytes ?? (throw Exception()),
    );
  }

  test(
    'day exception, stop parents, missed data, overnight return and boarding ban',
    () async {
      final result = await read();
      expect(result.outbound.single.depart, DateTime.utc(2026, 1, 1, 22, 30));
      expect(result.inbound.single.arrive, DateTime.utc(2026, 1, 1, 23, 50));
      expect(result.reported, isNull);
      expect((await read(restricted: true)).outbound, isEmpty);
      await expectLater(read(stairs: true), throwsFormatException);
      await expectLater(
        RegionalTimetable.read(sample(rules: true), now),
        throwsFormatException,
      );
    },
  );
  test('exact date, clock, skip and cancellation are independent', () async {
    for (final bytes in [
      rt(now, clock: '22:30:00', cancel: true),
      rt(now, day: '20260102', cancel: true),
      rt(now.subtract(const Duration(minutes: 3)), cancel: true),
    ]) {
      final r = await read(bytes: bytes);
      expect(r.reported, isNull);
      expect(r.outbound, hasLength(1));
    }
    final cancelled = await read(
      bytes: rt(now, clock: '23:30:00', cancel: true),
    );
    expect(cancelled.outbound, isEmpty);
    expect(cancelled.source, contains('1 Ausfälle'));
    final skipped = await read(bytes: rt(now, skipped: true));
    expect(skipped.outbound, isEmpty);
    expect(skipped.source, contains('1 ausgelassene'));
    final late = await read(bytes: rt(now));
    expect(late.outbound.single.arrive, DateTime.utc(2026, 1, 1, 22, 52));
    expect(late.reported, now);
  });
  test('ambiguous start is not a match', () {
    final trains = [
      for (final clock in ['23:30:00', '23:31:00'])
        RegionalTrain(
          (id: '1', day: '20260101', startTime: clock),
          (id: 'p', sequence: 1, at: now),
          (id: 'b', sequence: 8, at: now),
          false,
        ),
    ];
    expect(
      TrainRealtime.decode(rt(now, cancel: true), trains, now).updates,
      isEmpty,
    );
  });
  test('fixed source, no redirects and no request after leaving', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      expect(request.url.host, 'download.gtfs.de');
      expect(request.url.query, isEmpty);
      expect(request.followRedirects, isFalse);
      return http.Response(
        '',
        302,
        headers: {'location': 'https://example.org/'},
      );
    });
    await expectLater(
      regionalBytes(realtime: false, current: () => true, client: client),
      throwsA(isA<RouteException>()),
    );
    await expectLater(
      regionalBytes(realtime: true, current: () => false, client: client),
      throwsA(isA<RouteException>()),
    );
    expect(calls, 1);
  });
}
