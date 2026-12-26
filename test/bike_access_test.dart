import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/bike_access.dart';
import 'package:priobike/drive/hamburg_wfs.dart';
import 'package:priobike/drive/route.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1);
  CityFeature site(double lat) =>
      CityFeature('$lat', {'name': 'Tor'}, {'geom': LatLng(lat, 10)});
  Map row(String layer, int bikes) => {
    'properties': {'serviceName': 'HH_STA_StadtRad', 'layerName': layer},
    'Thing': {
      'Locations': [
        {
          'location': {
            'type': 'Point',
            'coordinates': [10, 53.55],
          },
        },
      ],
    },
    'Observations': [
      {'result': bikes, 'phenomenonTime': now.toIso8601String()},
    ],
  };
  test(
    'no names, duplicate streams, ambiguity or cargo in regular availability',
    () {
      final data = [row('Fahrraeder', 1), row('E-Lastenraeder', 2)];
      final first = site(53.55);
      final hubs = bikeHubs([first, site(53.551)], data);
      expect(hubs.first.free(now), 1);
      expect(hubs.first.cargoFree(now), 2);
      expect(hubs.last.free(now), isNull);
      expect(hubs.first.free(now.add(const Duration(minutes: 6))), isNull);
      expect(bikeHubs([first, site(53.55005)], data).first.free(now), isNull);
      expect(
        bikeHubs([first], [...data, row('Fahrraeder', 0)]).first.free(now),
        isNull,
      );
      expect(bikeHubs([first], [row('Fahrraeder', 0)]).first.free(now), 0);
      expect(bikeHubs([first], []).first.free(now), isNull);
    },
  );
  test('last bike gone, waiting and already walked detour included', () {
    StreetPath path(int n) => StreetPath([], 100, n * 60.0, 0, 0);
    final chain = BikeChain(path(3), path(6), path(2), path(17));
    expect(chain.expected(0, 5), 25);
    expect(chain.expected(.5, 5), 18);
    expect(chain.expected(1, 5), 11);
  });
  test('sensor outage keeps the catalog without false availability', () async {
    var count = 0;
    final client = MockClient((request) async {
      count++;
      if (request.url.host == 'geodienste.hamburg.de') {
        return http.Response(
          '<FeatureCollection><member><stadtrad_stationen id="xy"><name>Tor</name><geom><Point><pos>53.55 10</pos></Point></geom></stadtrad_stationen></member></FeatureCollection>',
          200,
        );
      }
      expect(request.url.host, 'iot.hamburg.de');
      return http.Response('', 503);
    });
    final hubs = await bikeStations(
      const LatLng(53.55, 10),
      current: () => true,
      client: client,
    );
    expect(count, 2);
    expect(hubs.single.free(now), isNull);
    client.close();
  });
}
