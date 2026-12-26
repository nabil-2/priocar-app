import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/municipal_data.dart';

void main() {
  const a = LatLng(53.55, 9.99), b = LatLng(53.56, 9.99);
  test(
    'walk and bike use distinct real profiles and reject an inaccessible end',
    () async {
      var count = 0;
      final service = RouteService(
        client: MockClient((request) async {
          expect(request.url.host, 'routing.openstreetmap.de');
          expect(
            request.url.path,
            startsWith(count == 1 ? '/routed-bike/' : '/routed-foot/'),
          );
          return http.Response(
            jsonEncode({
              'code': 'Ok',
              'routes': [
                {
                  'distance': 1300,
                  'duration': 840,
                  'geometry': {
                    'coordinates': [
                      [9.99, 53.55],
                      [9.99, ++count == 3 ? 53.565 : 53.56],
                    ],
                  },
                },
              ],
            }),
            200,
          );
        }),
      );
      addTearDown(service.dispose);
      expect((await service.streetPath(a, b, current: () => true)).minutes, 14);
      expect(
        (await service.streetPath(
          a,
          b,
          current: () => true,
          bicycle: true,
        )).points.last,
        b,
      );
      await expectLater(
        service.streetPath(a, b, current: () => true),
        throwsA(isA<RouteException>()),
      );
      await expectLater(
        service.streetPath(a, b, current: () => false),
        throwsA(isA<RouteException>()),
      );
      expect(count, 3);
    },
  );
  test(
    'city service rejects untrusted, oversized, stale and redirected responses',
    () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        expect(req.followRedirects, isFalse);
        return http.Response('{"value":[{}]}', calls == 1 ? 302 : 200);
      });
      final url = Uri.https('iot.hamburg.de', 'v1.1/Datastreams');
      for (final result in [
        cityRows(
          Uri.https('example.org', '/'),
          current: () => true,
          client: client,
        ),
        cityRows(url, current: () => false, client: client),
        cityRows(url, current: () => true, client: client),
        cityRows(url, current: () => true, client: client, limit: 2),
      ]) {
        await expectLater(result, throwsA(isA<RouteException>()));
      }
      expect(calls, 2);
      expect(
        await cityRows(url, current: () => true, client: client),
        hasLength(1),
      );
    },
  );
}
