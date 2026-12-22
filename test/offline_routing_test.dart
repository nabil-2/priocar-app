import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route.dart';

const _here = LatLng(53.50356, 10.001);
const _goal = LatLng(53.506, 10.003);
const _road = {
  'duration': 75,
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      [10.001, 53.50356],
      [10.002, 53.505],
      [10.003, 53.506],
    ],
  },
};
const _broken = {
  'geometry': {
    'coordinates': [
      [10.001, 53.50356],
      [181, 53.506],
    ],
  },
};

Map<String, dynamic> _routes([List<Object?> rows = const [_road]]) => {
  'code': 'Ok',
  'routes': rows,
};

const _photon = {
  'features': [
    {
      'properties': {'name': 'Marktplatz'},
      'geometry': {
        'coordinates': [10.003, 53.506],
      },
    },
  ],
};

http.Response _json(Object data) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200);

class _Local implements LocalDirections {
  LocalPolicy mode = LocalPolicy.local;
  Future<LocalPolicy> Function()? read;
  List<Place> hits = const [Place('Markt', _goal)];
  Map<String, dynamic> data = _routes();
  final searches = <(String, LatLng?)>[];
  final trips = <(LatLng, LatLng)>[];

  @override
  Future<LocalPolicy> policy() => read?.call() ?? Future.value(mode);

  @override
  Future<List<Place>> search(String query, LatLng? near) async {
    searches.add((query, near));
    return hits;
  }

  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async {
    trips.add((here, destination));
    return data;
  }
}

void main() {
  late _Local local;
  late RouteService service;
  final sent = <Uri>[];
  late FutureOr<http.Response> Function(Uri) respond;

  setUp(() {
    local = _Local();
    sent.clear();
    respond = (_) => fail('Unexpected HTTP request');
    service = RouteService(
      offline: local,
      client: MockClient((req) async {
        sent.add(req.url);
        return respond(req.url);
      }),
    );
  });

  tearDown(() => service.dispose());

  test('offline labels distinguish places without changing the saved name', () {
    const place = Place('Bahnhof', LatLng(53.55, 10), offline: true);
    expect(place.offlineDetail(null), '53.55000, 10.00000');
    expect(place.offlineDetail(const LatLng(53.54, 10)), '1,1 km Luftlinie');
    expect(place.offlineDetail(const LatLng(53.549, 10)), '111 m Luftlinie');
    expect(place.name, 'Bahnhof');
  });

  test(
    'local search normalizes input, preserves valid proximity and rejects damaged hits',
    () async {
      local.hits = const [
        Place(' ', _here),
        Place('Ungültig', LatLng(double.nan, 10)),
        Place('  Markt  ', _goal),
        Place('Doppelter Eintrag', _goal),
      ];
      expect(await service.search(' ', _here), isEmpty);
      final hit = (await service.search('  Alter   Markt ', _here)).single;
      expect(local.searches.single, ('Alter Markt', _here));
      expect(hit.name, 'Markt');
      expect(hit.offline, isTrue);
      expect(hit.point, _goal);
      local.hits = const [Place('Fehler', LatLng(181, 0))];
      await expectLater(
        service.search('Markt', const LatLng(0, 181)),
        throwsA(
          isA<RouteException>().having(
            (e) => e.message,
            'message',
            contains('Offlinekarten'),
          ),
        ),
      );
      expect(local.searches.last, ('Markt', null));
      expect(sent, isEmpty);
    },
  );

  test(
    'local navigation and alternatives use only genuine saved geometry',
    () async {
      final result = await service.directions(_here, _goal);
      expect(result.offline, isTrue);
      expect(result.points.first, _here);
      expect(result.points.last, _goal);
      expect(result.seconds, 75);
      local.data = _routes([_broken, _road, _road]);
      final choices = await service.alternatives(_here, _goal);
      expect(choices.single.offline, isTrue);
      expect(choices.single.samePath(result), isTrue);
      expect(local.trips, [(_here, _goal), (_here, _goal)]);
      expect(sent, isEmpty);
    },
  );

  test(
    'malformed local responses and missing map coverage never send coordinates',
    () async {
      for (final invalid in [
        <String, dynamic>{'code': 'NoRoute'},
        _routes([]),
        _routes([_broken]),
        _routes([null]),
      ]) {
        local.data = invalid;
        await expectLater(
          service.directions(_here, _goal),
          throwsA(isA<RouteException>()),
        );
        await expectLater(
          service.alternatives(_here, _goal),
          throwsA(isA<RouteException>()),
        );
      }
      expect(sent, isEmpty);
    },
  );

  test(
    'invalid start or goal rejected before calling either provider',
    () async {
      local.mode = LocalPolicy.fallback;
      await expectLater(
        service.directions(const LatLng(91, 0), _goal),
        throwsA(isA<RouteException>()),
      );
      await expectLater(
        service.alternatives(_here, const LatLng(0, double.infinity)),
        throwsA(isA<RouteException>()),
      );
      expect(local.trips, isEmpty);
      expect(sent, isEmpty);
    },
  );

  test(
    'none preserves Photon and OSRM errors without querying unavailable local data',
    () async {
      local.mode = LocalPolicy.none;
      respond = (url) => url.host == 'photon.komoot.io'
          ? _json({'features': []})
          : http.Response('', 429);
      expect(await service.search('Markt', _here), isEmpty);
      await expectLater(
        service.directions(_here, _goal),
        throwsA(
          isA<RouteException>().having(
            (e) => e.message,
            'message',
            contains('später'),
          ),
        ),
      );
      expect(sent.map((u) => u.host), [
        'photon.komoot.io',
        'routing.openstreetmap.de',
      ]);
      expect(local.hits, isNotEmpty);
      expect(local.searches, isEmpty);
      expect(local.trips, isEmpty);
    },
  );

  test(
    'fallback uses valid online results first and local mode bypasses the online cache',
    () async {
      local.mode = LocalPolicy.fallback;
      respond = (url) => url.host == 'photon.komoot.io'
          ? _json(_photon)
          : _json({
              ..._routes([_broken, _road]),
              'offline': true,
            });
      final hit = (await service.search('Markt', _here)).single;
      expect(hit.offline, isFalse);
      expect(hit.name, 'Marktplatz');
      expect(sent.single.queryParameters['lat'], '53.5');
      final route = (await service.alternatives(_here, _goal)).single;
      expect(sent.last.queryParameters['alternatives'], 'true');
      expect(route.offline, isFalse);
      expect(local.searches, isEmpty);
      expect(local.trips, isEmpty);
      local.mode = LocalPolicy.local;
      final cached = (await service.search('Markt', _here)).single;
      expect(cached.name, 'Markt');
      expect(cached.offline, isTrue);
      expect(sent, hasLength(2));
    },
  );

  test(
    'empty Photon results, malformed data and provider errors use local search',
    () async {
      local.mode = LocalPolicy.fallback;
      final answers = [
        _json({'features': []}),
        _json({'features': false}),
        http.Response('error', 503),
      ];
      for (final (i, answer) in answers.indexed) {
        respond = (_) => answer;
        final place = (await service.search('Markt $i', null)).single;
        expect(place.offline, isTrue);
        expect(place.name, 'Markt');
      }
      expect(local.searches, hasLength(3));
      expect(sent, hasLength(3));
    },
  );

  test(
    'unusable OSRM success responses and network errors fall back before navigation',
    () async {
      local.mode = LocalPolicy.fallback;
      for (final body in [
        {'code': 'NoRoute'},
        _routes([_broken]),
      ]) {
        respond = (_) => _json(body);
        expect((await service.directions(_here, _goal)).offline, isTrue);
      }
      respond = (_) => _json(_routes([_broken, null]));
      expect((await service.alternatives(_here, _goal)).single.offline, isTrue);
      respond = (uri) => throw http.ClientException('Network error', uri);
      expect((await service.directions(_here, _goal)).offline, isTrue);
      expect(local.trips, hasLength(4));
      expect(sent, hasLength(4));
    },
  );

  test(
    'switching to local while waiting for the rate limit prevents later HTTP dispatch',
    () async {
      local.mode = LocalPolicy.fallback;
      respond = (_) {
        local.mode = LocalPolicy.local;
        return _json(_photon);
      };
      final responses = await Future.wait([
        service.search('Markt', _here),
        service.search('Hafen', _here),
      ]);
      expect(responses.first.single.offline, isFalse);
      expect(responses.last.single.offline, isTrue);
      expect(local.searches.single, ('Hafen', _here));
      expect(sent, hasLength(1));
    },
  );

  test(
    'failed policy lookup and disposing during mode change do not leak requests',
    () async {
      local.read = () async =>
          throw const RouteException('Offline-Einstellungen nicht verfügbar.');
      await expectLater(
        service.search('Markt', _here),
        throwsA(isA<RouteException>()),
      );
      final gate = Completer<LocalPolicy>();
      local.read = () => gate.future;
      final request = service.directions(_here, _goal);
      service.dispose();
      gate.complete(LocalPolicy.none);
      await expectLater(request, throwsStateError);
      expect(sent, isEmpty);
      expect(local.trips, isEmpty);
      expect(local.searches, isEmpty);
    },
  );
}
