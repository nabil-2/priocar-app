part of 'route.dart';

/// One snapshot for routing, detours and navigation. The persisted value is
/// independent of the routing provider or UI language.
class RoutePreferences {
  const RoutePreferences({
    this.shortest = false,
    this.avoidTolls = false,
    this.avoidHighways = false,
    this.avoidFerries = false,
  });
  final bool shortest, avoidTolls, avoidHighways, avoidFerries;
  int get bits =>
      (shortest ? 1 : 0) |
      (avoidTolls ? 2 : 0) |
      (avoidHighways ? 4 : 0) |
      (avoidFerries ? 8 : 0);
  factory RoutePreferences.restore(Object? value) {
    final bits = value is int && value >= 0 && value <= 15 ? value : 0;
    return RoutePreferences(
      shortest: bits.isOdd,
      avoidTolls: bits & 2 != 0,
      avoidHighways: bits & 4 != 0,
      avoidFerries: bits & 8 != 0,
    );
  }

  List<String> get avoid => [
    if (avoidTolls) 'tolls',
    if (avoidHighways) 'highways',
    if (avoidFerries) 'ferries',
  ];
  String get router => bits == 0 ? 'OSRM' : 'Valhalla';
  String get label => shortest ? 'Kürzeste Strecke' : 'Schnellste Route';
  String get summary => [
    label,
    if (avoidTolls) 'Maut meiden',
    if (avoidHighways) 'Autobahnen meiden',
    if (avoidFerries) 'Fähren meiden',
  ].join(' · ');
  Map<String, Object> get payload => {
    'routeMode': shortest ? 'shortest' : 'fastest',
    'avoidTolls': avoidTolls,
    'avoidHighways': avoidHighways,
    'avoidFerries': avoidFerries,
  };

  /// Valhalla's "shortest" disables every penalty. With any avoidance
  /// enabled we must first request alternatives with the preferences intact
  /// and only then rank those by length. The public server disables hard bans.
  Uri directions(List<LatLng> points, bool alternatives, {bool widen = false}) {
    double round(double n) => double.parse(n.toStringAsFixed(6));
    return Uri.https('valhalla1.openstreetmap.de', '/route', {
      'json': jsonEncode({
        'locations': [
          for (final (i, p) in points.indexed)
            {
              'lat': round(p.latitude),
              'lon': round(p.longitude),
              if (widen && (i == 0 || i == points.length - 1)) 'radius': 200,
            },
        ],
        'format': 'osrm',
        'shape_format': 'geojson',
        'costing': 'auto',
        'directions_type': 'maneuvers',
        'language': 'de-DE',
        if (points.length == 2 && (alternatives || shortest)) 'alternates': 2,
        'costing_options': {
          'auto': {
            if (shortest && avoid.isEmpty) 'shortest': true,
            if (avoidHighways) 'use_highways': 0.0,
            if (avoidFerries) 'use_ferry': 0.0,
            if (avoidTolls) 'use_tolls': 0.0,
          },
        },
      }),
    });
  }
}

/// Allow legacy stores to keep serving standard routes. A configured request
/// must never fall back to a local profile that cannot honor its preferences.
abstract interface class ConfigurableDirections implements LocalDirections {
  Future<Map<String, dynamic>> configured(
    LatLng here,
    LatLng goal,
    RoutePreferences preferences,
  );
}
