import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/hamburg_crossings.dart';
import 'package:priobike/drive/road_crossings.dart';
import 'package:priobike/drive/route.dart';

List<LatLng> _way(int id) => [
  for (final (lat, lon) in hamburgCrossings.singleWhere((w) => w.$1 == id).$5)
    LatLng(lat / 1e6, lon / 1e6),
];

List<double> _xy(LatLng p) => [p.longitude, p.latitude];

Map<String, dynamic> _response(
  List<LatLng> line, {
  double? meters,
  List<LatLng>? step,
  Map<LatLng, List<String>> classes = const {},
}) => {
  'code': 'Ok',
  'routes': [
    {
      'distance': ?meters,
      'geometry': {'coordinates': line.map(_xy).toList()},
      'legs': [
        {
          'steps': [
            {
              'name': 'Fernstraße',
              'maneuver': {'type': 'depart', 'location': _xy(line.first)},
              'geometry': {'coordinates': (step ?? line).map(_xy).toList()},
              'intersections': [
                for (final row in classes.entries)
                  {'location': _xy(row.key), 'classes': row.value},
              ],
            },
            {
              'maneuver': {'type': 'arrive', 'location': _xy(line.last)},
            },
          ],
        },
      ],
    },
  ],
};

class _Local implements LocalDirections {
  @override
  Future<LocalPolicy> policy() async => LocalPolicy.local;

  @override
  Future<List<Place>> search(String query, LatLng? near) =>
      throw UnimplementedError();

  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async =>
      _response(
        [here, destination],
        meters: here.longitude == 11 ? 70 : 85,
        classes: {
          here: [if (here.longitude > 11) 'toll'],
        },
      );
}

void main() {
  test('Elbtunnel edges and duplicate provider tags form one crossing', () {
    final points = _way(3127133);
    final route = DriveRoute.fromOsrm(
      _response(
        points,
        classes: {
          points.first: ['motorway', 'tunnel'],
        },
      ),
    );
    final hit = roadCrossings(route).single;
    expect(hit.kind, 'tunnel');
    expect(hit.name, 'Elbtunnel');
    expect(hit.start, closeTo(0, .01));
    expect(hit.end, closeTo(route.totalMeters, .01));
  });

  test('both portals can lie inside one long, rescaled route segment', () {
    final points = _way(4309076);
    final a = points.first, b = points.last;
    LatLng extend(LatLng a, LatLng b) =>
        LatLng(2 * a.latitude - b.latitude, 2 * a.longitude - b.longitude);
    final route = DriveRoute.fromOsrm(
      _response([extend(a, b), extend(b, a)], meters: 1200),
    );
    final hit = roadCrossings(route).single;
    expect(hit.name, 'Krohnstiegtunnel');
    expect(hit.start, closeTo(400, .01));
    expect(hit.end, closeTo(800, .01));
    expect(route.positionAt(hit.start).latitude, closeTo(a.latitude, 1e-7));
    expect(route.positionAt(hit.end).longitude, closeTo(b.longitude, 1e-7));
  });

  test('rejects reverse traffic, nearby parallel roads and overpasses', () {
    final points = _way(10624016);
    final a = points.first, b = points.last;
    final lon = (a.longitude + b.longitude) / 2;
    for (final line in [
      [b, a],
      [for (final p in points) LatLng(p.latitude + .0007, p.longitude)],
      [LatLng(a.latitude, lon), LatLng(b.latitude, lon)],
    ]) {
      expect(roadCrossings(DriveRoute.fromOsrm(_response(line))), isEmpty);
    }
  });

  test('a two-way Elbe bridge is matched on both visits', () {
    final points = _way(4315322);
    final a = points.first, b = points.last;
    final route = DriveRoute.fromOsrm(
      _response([a, b, LatLng(b.latitude + .001, b.longitude), b, a]),
    );
    final hits = roadCrossings(route);
    expect(hits.map((h) => h.kind), ['bridge', 'bridge']);
    expect(hits.map((h) => h.name), ['Kattwykbrücke', 'Kattwykbrücke']);
    expect(hits.first.end, closeTo(route.offsetAtVertex(1), .01));
    expect(hits.last.start, closeTo(route.offsetAtVertex(3), .01));
  });

  const a = LatLng(48, 11), b = LatLng(48, 11.001);
  const c = LatLng(48, 11.002), d = LatLng(48, 11.003);
  test('OSRM classes are bounded by consecutive verified intersections', () {
    final route = DriveRoute.fromOsrm(
      _response(
        [a, b, c, d],
        classes: {
          a: ['motorway'],
          b: ['toll', 'tunnel'],
          c: ['toll'],
        },
      ),
    );
    final hits = roadCrossings(route);
    expect(hits, hasLength(2));
    final toll = hits.singleWhere((h) => h.kind == 'toll');
    expect(toll.name, 'Fernstraße');
    expect(toll.start, route.offsetAtVertex(1));
    expect(toll.end, route.totalMeters);
    expect(
      hits.singleWhere((h) => h.kind == 'tunnel').end,
      route.offsetAtVertex(2),
    );
  });

  test('bad step geometry or a missing boundary discards provider tags', () {
    for (final line in [
      _response(
        [a, b, c],
        step: [a, c],
        classes: {
          a: ['toll'],
        },
      ),
      _response(
        [a, b, c],
        classes: {
          a: ['toll'],
          d: [],
        },
      ),
    ]) {
      expect(roadCrossings(DriveRoute.fromOsrm(line)), isEmpty);
    }
  });

  test(
    'joining legs shifts provider classes by actual earlier lengths',
    () async {
      final service = RouteService(offline: _Local());
      addTearDown(service.dispose);
      final trip = await service.itinerary(a, const [
        Place('Stopp', b),
        Place('Ziel', c),
      ]);
      final hit = roadCrossings(trip.route).single;
      expect(hit.kind, 'toll');
      expect(hit.start, trip.arrivals.first);
      expect(hit.start, closeTo(70, .01));
      expect(hit.end, closeTo(155, .01));
    },
  );
}
