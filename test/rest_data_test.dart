import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/rest_data.dart';
import 'package:priobike/drive/route.dart';

const parking = 'parking_lorry';
const charging = 'electric_charging_station';
const area = <String, Object>{
  'title': 'A7 | Fernziel',
  'subtitle': 'Testwald Ost',
  'isBlocked': 'false',
  'future': false,
  'coordinate': {'lat': 53.0, 'long': 10.0},
  'description': ['LKW Stellplätze: 60', 'PKW Stellplätze: 12'],
  'lorryParkingFeatureIcons': [
    {'description': 'Toilette vorhanden', 'style': ''},
    {'description': 'Toilette vorhanden'},
    {'description': 'Kein Restaurant'},
    {'description': 'Tankstelle', 'style': 'disabled'},
  ],
};
final charger = {
  ...area,
  'title': 'A7 | Nahziel | Raststätte Testwald (Ost)',
  'subtitle': 'Ladeeinrichtung',
  'coordinate': {'lat': '53.0022', 'long': '10'},
};

http.StreamedResponse reply(String service, List<Object?> rows) =>
    http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({service: rows}))),
      200,
    );

Future<RestData> search(List<Object?> areas, List<Object?> stations) =>
    loadRestAreas(
      'A7',
      current: () => true,
      client: MockClient.streaming((request, _) async {
        final service = request.url.pathSegments.last;
        return reply(service, service == parking ? areas : stations);
      }),
    );

void main() {
  test(
    'only requested motorway services, no redirects or coordinates in URLs',
    () async {
      final calls = <String>[];
      final client = MockClient.streaming((request, _) async {
        expect(request.method, 'GET');
        expect(request.followRedirects, isFalse);
        calls.add(request.url.toString());
        return reply(request.url.pathSegments.last, []);
      });
      for (final road in [
        'A0',
        'A01',
        'A1000',
        'A7?x=1',
        'A7/..',
        'a7',
        ' A7',
      ]) {
        await expectLater(
          loadRestAreas(road, current: () => true, client: client),
          throwsA(isA<RouteException>()),
        );
      }
      await expectLater(
        loadRestAreas('A7', current: () => false, client: client),
        throwsA(isA<RouteException>()),
      );
      expect(calls, isEmpty);
      for (final road in ['A1', 'A7', 'A999']) {
        final result = await loadRestAreas(
          road,
          current: () => true,
          client: client,
        );
        expect(result.areas, isEmpty);
        expect(result.chargingAvailable, isTrue);
        expect(calls, [
          for (final service in [parking, charging])
            'https://verkehr.autobahn.de/o/autobahn/$road/services/$service',
        ]);
        calls.clear();
      }
    },
  );

  test(
    'positive car capacity and explicit amenities only, no blocked or future sites',
    () async {
      final result = await search(
        [
          area,
          null,
          {'title': 1},
          for (final blocked in ['true', true, null, 0])
            {...area, 'isBlocked': blocked},
          for (final value in [true, null, 'unknown'])
            {...area, 'future': value},
          for (final title in ['A1 | Nahziel', 'A7', 'A7 | '])
            {...area, 'title': title},
          for (final value in [null, 'NaN', 91, 10])
            {
              ...area,
              'coordinate': {'lat': value, 'long': 10},
            },
          for (final value in [
            'PKW Stellplätze: 0',
            'LKW Stellplätze: 20',
            'PKW Stellplätze: -1',
          ])
            {
              ...area,
              'description': [value],
            },
        ],
        [charger],
      );
      final hit = result.areas.single;
      expect(hit.place.name, 'Testwald Ost');
      expect(hit.place.restStop, isTrue);
      expect(hit.direction, 'Fernziel');
      expect(hit.carSpaces, 12);
      expect(hit.amenities, {'Toilette vorhanden'});
      expect(hit.chargers, isNotEmpty);
      expect(result.chargingAvailable, isTrue);
    },
  );

  test(
    'charging requires the correct motorway, exact name, explicit side and 250 m',
    () async {
      final result = await search(
        [
          area,
          area,
          {
            ...area,
            'subtitle': 'Testwald',
            'coordinate': {'lat': 52.9999, 'long': 10.0},
          },
        ],
        [
          {...charger, 'title': 'A7 | Fernziel | Testwald West'},
          {...charger, 'title': 'A7 | Fernziel | Testwald'},
          {...charger, 'title': 'A7 | Fernziel | Testwaldsee Ost'},
          {...charger, 'title': 'A1 | Fernziel | Testwald Ost'},
          {
            ...charger,
            'coordinate': {'lat': '53.0023', 'long': '10'},
          },
          {...charger, 'future': true},
          {...charger, 'isBlocked': true},
        ],
      );
      expect(result.areas, hasLength(2));
      expect(result.areas.every((area) => area.chargers.isEmpty), isTrue);
      expect(result.chargingAvailable, isTrue);
    },
  );

  test(
    'failed secondary service preserves parking, invalid main replies stop the search',
    () async {
      for (final failure in [
        () => http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': 'https://example.invalid/'},
        ),
        () => http.StreamedResponse(Stream.value([255]), 200),
        () => http.StreamedResponse(
          Stream.value(List.filled(512 * 1024 + 1, 0)),
          200,
        ),
        () => reply('unexpected', []),
        () => throw http.ClientException('internal detail'),
      ]) {
        for (final first in [true, false]) {
          final client = MockClient.streaming((request, _) async {
            if (!first && request.url.pathSegments.last == parking) {
              return reply(parking, [area]);
            }
            return failure();
          });
          final run = loadRestAreas('A7', current: () => true, client: client);
          if (first) {
            await expectLater(run, throwsA(isA<RouteException>()));
          } else {
            final result = await run;
            expect(result.areas.single.chargers, isEmpty);
            expect(result.chargingAvailable, isFalse);
          }
        }
      }
    },
  );

  test(
    'obsolete replies cannot start a second request or publish a stale list',
    () async {
      for (final staleAt in [parking, charging]) {
        var active = true;
        final client = MockClient.streaming((request, _) async {
          expect(active, isTrue);
          final service = request.url.pathSegments.last;
          if (service == staleAt) active = false;
          return reply(service, [area]);
        });
        await expectLater(
          loadRestAreas('A7', current: () => active, client: client),
          throwsA(isA<RouteException>()),
        );
      }
    },
  );
}
