import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/charge_ports.dart';

void main() {
  test(
    'scope, connector identities, rejected duplicates and stale status',
    () async {
      final now = DateTime.utc(2026, 12, 25);
      Map row(int id, int age, String status, {double lon = 10}) => {
        '@iot.id': id,
        'name': 'Ladepunkt DE*ABC*E$id',
        'properties': {
          'serviceName': 'HH_STA_E-Ladestationen',
          'layerName': 'Status_E-Ladepunkt',
          'connectorType': 'C_CCS_2',
        },
        'Thing': {
          'Locations': [
            {
              'description': 'Synthetischer Ort',
              'location': {
                'type': 'Feature',
                'geometry': {
                  'type': 'Point',
                  'coordinates': [lon, 53.55],
                },
              },
            },
          ],
        },
        'Observations': [
          {
            'phenomenonTime': now
                .subtract(Duration(minutes: age))
                .toIso8601String(),
            'result': status,
          },
        ],
      };
      final ports = await chargePorts(
        const LatLng(53.5500123, 10),
        receivedAt: now,
        current: () => true,
        client: MockClient((request) async {
          expect(request.url.host, 'iot.hamburg.de');
          expect(request.url.toString(), isNot(contains('53.5500123')));
          expect(
            request.url.queryParameters[r'$filter'],
            contains('st_within'),
          );
          return http.Response(
            jsonEncode({
              'value': [
                row(1, 2, 'AVAILABLE'),
                row(1, 2, 'AVAILABLE'),
                row(2, 1, 'CHARGING'),
                row(3, 6, 'AVAILABLE'),
                row(4, -1, 'AVAILABLE'),
                row(5, 1, 'AVAILABLE', lon: 11),
                row(6, 1, 'AVAILABLE'),
                row(6, 1, 'CHARGING'),
                row(6, 2, 'AVAILABLE'),
              ],
            }),
            200,
          );
        }),
      );
      expect(ports, hasLength(4));
      expect(ports.where((p) => p.id == 6), isEmpty);
      expect(
        ports
            .singleWhere((p) => p.id == 4)
            .free(now.add(const Duration(minutes: 2))),
        isFalse,
      );
      expect(
        ports.singleWhere((p) => p.id == 1).streamName,
        'Ladepunkt DE*ABC*E1',
      );
      expect(ports.where((p) => p.free(now)).single.id, 1);
      final busy = ports.where((p) => p.blocked).single;
      expect(busy.id, 2);
      expect(busy.occupied(now), isTrue);
      final expired = now.add(const Duration(minutes: 5));
      expect(busy.occupied(expired), isFalse);
      expect(busy.free(expired), isFalse);
      expect(
        ports.any((p) => p.free(now.add(const Duration(minutes: 10)))),
        isFalse,
      );
    },
  );
}
