import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/federal_air.dart';
import 'package:priobike/drive/route.dart';

void main() {
  final now = DateTime.utc(2026, 7, 5, 11, 45);
  const walk = StreetPath(
    [LatLng(52.52, 13.4), LatLng(52.52, 13.41)],
    800,
    600,
    0,
    0,
  );
  const stations = {
    'indices': [
      'station name',
      'station longitude',
      'station latitude',
      'station type name',
      'station setting name',
    ],
    'data': {
      '1': ['Nähe', '13.405', '52.52', 'Straße', 'Stadt'],
      '2': ['Rand', '13.41', '52.53', '', ''],
      '3': ['Fern', '13.4', '52.7', '', ''],
    },
  };
  const reports = {
    'data': {
      '1': {
        'a': ['2026-07-05 11:00:00', 3, 0],
        'b': ['2026-07-05 12:00:00', 0, 1],
        'c': ['2026-07-05 13:00:00', 4, 0],
      },
    },
  };
  test(
    'summer JSON is fixed CET, not Berlin wall time. Partial index and missing value remain explicit',
    () {
      final result = federalMonitors(walk, stations, reports, now);
      expect(result, hasLength(2));
      expect(result.first.meters, closeTo(0, .1));
      expect(result.first.measured, DateTime.utc(2026, 7, 5, 11));
      expect(result.first.label(now), contains('13:00'));
      expect(result.first.label(now), contains('sehr gut'));
      expect(result.first.label(now), contains('unvollständig'));
      expect(
        result.first.label(now.add(const Duration(hours: 2))),
        contains('veraltet'),
      );
      expect(result.last.label(now), contains('Keine aktuelle Messung'));
    },
  );
  test(
    'no point or place is transmitted to UBA. Day boundary, cancellation and redirects',
    () async {
      final requests = <Uri>[];
      final client = MockClient((request) async {
        final url = request.url;
        requests.add(url);
        expect(request.followRedirects, isFalse);
        expect(url.host, 'luftdaten.umweltbundesamt.de');
        expect(url.toString(), isNot(contains('13.4')));
        return http.Response.bytes(
          utf8.encode(
            jsonEncode(url.path.contains('stations') ? stations : reports),
          ),
          200,
        );
      });
      await federalAir(
        walk,
        current: () => true,
        client: client,
        at: DateTime.utc(2026, 7, 5, 23, 20),
      );
      expect(requests, hasLength(2));
      expect(requests.last.queryParameters['date_to'], '2026-07-05');
      expect(requests.last.queryParameters['time_to'], '24');
      await expectLater(
        federalAir(walk, current: () => requests.length == 2, client: client),
        throwsA(isA<RouteException>()),
      );
      expect(requests, hasLength(3));
    },
  );
}
