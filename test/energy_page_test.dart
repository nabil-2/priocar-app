import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/design.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/energy_page.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/visit_weather.dart';

const start = LatLng(53, 10);
const stops = [
  Place('Museum', LatLng(53.005, 10)),
  Place('Ziel', LatLng(53.01, 10)),
];

DriveRoute _route(List<LatLng> points) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'routes': [
    {
      'duration': 200,
      'geometry': {
        'coordinates': [
          for (final p in points) [p.longitude, p.latitude],
        ],
      },
    },
  ],
});

class _Local implements LocalDirections {
  int reads = 0;
  @override
  Future<LocalPolicy> policy() async {
    reads++;
    return LocalPolicy.local;
  }

  @override
  Future<List<Place>> search(String query, LatLng? near) async =>
      throw StateError('unexpected');
  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) async =>
      throw StateError('unexpected');
}

class _Roads extends RouteService {
  _Roads({super.offline});
  var calls = 0;
  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    calls++;
    expect(active!(), isTrue);
    expect(here, const LatLng(53.01, 10));
    expect(stops.single.point, start);
    final route = _route([here, const LatLng(53.005, 10.01), start]);
    return (route: route, arrivals: [route.totalMeters]);
  }
}

void main() {
  testWidgets('a route and estimates are separate, explicit and editable', (
    tester,
  ) async {
    var consent = true;
    final local = _Local();
    final roads = _Roads(offline: local);
    final d = Drive(services: roads, places: PlaceLibrary.memory());
    addTearDown(d.dispose);
    final route = _route([start, for (final p in stops) p.point]);
    final plan = PlannedTrip(
      route: route,
      origin: start,
      customOrigin: true,
      arrivals: [route.offsetAtVertex(1), route.totalMeters],
      stops: stops,
      preferences: d.routePreferences,
    );
    final draft = JourneyDraft([
      JourneyVisit(stops.first, minutes: 5),
      JourneyVisit(stops.last),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: EnergyPage(
          d,
          plan,
          draft,
          revision: d.routing.revision,
          weather: VisitWeather(
            observed: DateTime.now(),
            allowed: () => consent,
            windSpeedMps: 5,
            windFromDeg: 25,
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    Future<void> field(int index, String value) async {
      final item = find.byType(TextFormField).at(index);
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.enterText(item, value);
      await tester.pumpAndSettle();
    }

    expect(roads.calls, 0);
    await field(0, '2,5');
    await field(1, '1');
    await tap('Tour prüfen');
    expect(roads.calls, 1);
    expect(
      find.textContaining('Zur gewünschten Reserve fehlen'),
      findsOneWidget,
    );
    expect(find.textContaining('gesamt 2,9 km'), findsOneWidget);
    await field(0, '10');
    expect(find.textContaining('Zur gewünschten Reserve fehlen'), findsNothing);
    await tap('Tour prüfen');
    expect(find.textContaining('Über der gewünschten Reserve'), findsOneWidget);
    await tap('Elektro');
    expect(find.textContaining('Über der gewünschten Reserve'), findsNothing);
    for (final (i, v) in ['36', '5', '25', '1700', '0,9'].indexed) {
      await field(i, v);
    }
    await tap('Tour prüfen');
    expect(find.textContaining('Vorrat ist größer'), findsOneWidget);
    await field(2, '60');
    await tap('Tour prüfen');
    expect(find.textContaining('Niedrigster Vorrat der Tour'), findsOneWidget);
    expect(find.textContaining('Akkutemperatur fehlt'), findsOneWidget);
    expect(find.textContaining('Höhen fehlen'), findsOneWidget);
    expect(find.textContaining('Wind unbekannt'), findsOneWidget);
    expect(roads.calls, 1);
    expect(d.route, isNull);
    expect(d.offlineMode, isFalse);
    final before = local.reads;
    await tap('Geländehöhen abrufen');
    await tap('Tour prüfen');
    expect(roads.calls, 1);
    expect(local.reads, greaterThan(before));
    expect(find.textContaining('Höhen fehlen'), findsOneWidget);
    await tap('Aktuellen Wind verwenden (max. 15 Min.)');
    await tap('Tour prüfen');
    expect(find.textContaining('Wind unbekannt'), findsNothing);
    expect(find.textContaining('Niedrigster Vorrat der Tour'), findsOneWidget);
    consent = false;
    d.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.textContaining('Windmessung abgelaufen'), findsOneWidget);
    expect(find.textContaining('Niedrigster Vorrat der Tour'), findsNothing);
    d.setRoutePreferences(RoutePreferences.restore(4));
    await tester.pumpAndSettle();
    expect(find.textContaining('Fahrt geändert'), findsOneWidget);
    expect(find.text('Tour prüfen'), findsNothing);
  });
}
