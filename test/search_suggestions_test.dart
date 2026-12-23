import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route.dart';

const first = LatLng(53.531, 10.01);
const second = LatLng(53.541, 10.02);

class _Store implements LocalDirections {
  LocalPolicy mode = LocalPolicy.local;
  final queries = <String>[];
  @override
  Future<LocalPolicy> policy() async => mode;
  @override
  Future<List<Place>> search(String query, LatLng? near) async {
    queries.add(query);
    return const [Place('Café, Nord', first), Place('Café, Süd', second)];
  }

  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) =>
      throw UnimplementedError();
}

http.Response _hits() => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'features': [
        for (final (index, point) in [first, second].indexed)
          {
            'geometry': {
              'coordinates': [point.longitude, point.latitude],
            },
            'properties': {
              'name': 'Café',
              'street': index == 0 ? 'Nord' : 'Süd',
            },
          },
      ],
    }),
  ),
  200,
);

void main() {
  test(
    'autocomplete is for text and postal codes, never Maps shares or coordinate fragments',
    () async {
      for (final q in [
        'A',
        ' ',
        '53',
        '9.99',
        '53.58,',
        '53.58,10.05',
        '-23.55, -46.6',
        'geo:1,2',
        'loc:12,32',
        'https://maps.app.goo.gl/AaAa',
        'www.google.com/maps/x',
        'maps.google.de',
        'Test https%3A%2F%2Fmaps.app.goo.gl%2Fabcd',
        'a@example.com',
      ]) {
        expect(canSuggestPlace(q), isFalse, reason: q);
      }
      for (final q in [
        'Rö',
        '東京',
        '20095',
        'Café',
        'Heußweg 13',
        '34 Main St',
      ]) {
        expect(canSuggestPlace(q), isTrue, reason: q);
      }
      var calls = 0;
      final service = RouteService(
        client: MockClient((_) async {
          calls++;
          return _hits();
        }),
      );
      addTearDown(service.dispose);
      expect(
        await service.suggest('geo:53.58,10.05', first, isCurrent: () => true),
        isEmpty,
      );
      expect(
        await service.suggest('Hamburg', first, isCurrent: () => false),
        isEmpty,
      );
      expect(calls, 0);
    },
  );

  test(
    'suggestions respect local-only and rerank at the current position',
    () async {
      final store = _Store();
      final service = RouteService(
        offline: store,
        client: MockClient((_) async => fail('online in local mode')),
      );
      addTearDown(service.dispose);
      final hits = await service.suggest('Café', second, isCurrent: () => true);
      expect(store.queries, ['Café']);
      expect(hits.first.point, second);
      expect(hits.every((place) => place.offline), isTrue);
    },
  );

  test(
    'rapid edits cancel queued prefixes without losing the latest request or precise local ranking',
    () async {
      final sent = <String>[];
      final service = RouteService(
        client: MockClient((req) async {
          sent.add(req.url.queryParameters['q']!);
          expect(req.url.queryParameters['lat'], '53.5');
          expect(req.url.queryParameters['lon'], '10.0');
          return _hits();
        }),
      );
      addTearDown(service.dispose);
      await service.search('Ca', first);
      var active = true;
      final old = service.suggest('Caf', first, isCurrent: () => active);
      await Future<void>.delayed(Duration.zero);
      active = false;
      final fresh = service.suggest('Café', first, isCurrent: () => true);
      expect(await old, isEmpty);
      expect((await fresh).first.point, first);
      expect((await service.search('Café', second)).first.point, second);
      expect(sent, ['Ca', 'Café']);
    },
  );

  test('already-sent stale responses cannot overwrite a later edit', () async {
    final sent = Completer<void>();
    final response = Completer<http.Response>();
    final service = RouteService(
      client: MockClient((_) async {
        sent.complete();
        return response.future;
      }),
    );
    addTearDown(service.dispose);
    var active = true;
    final lookup = service.suggest('Café', first, isCurrent: () => active);
    await sent.future;
    active = false;
    response.complete(_hits());
    expect(await lookup, isEmpty);
  });
}
