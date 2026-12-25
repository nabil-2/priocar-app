import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'route.dart' show RoutePreferences;

class RoutesFailure implements Exception {
  const RoutesFailure(this.code);
  final String code;
}

/// Supported pass types from RouteModifiers.TollPass. No account numbers.
const googleTollPasses = <String, String>{
  'AR_TELEPASE': 'Argentinien · TelePASE',
  'AU_ETOLL_TAG': 'Australien · E-Toll',
  'AU_EWAY_TAG': 'Australien · E-way',
  'AU_LINKT': 'Australien · Linkt',
  'BR_CONECTCAR': 'Brasilien · ConectCar',
  'BR_SEM_PARAR': 'Brasilien · Sem Parar',
  'BR_VELOE': 'Brasilien · Veloe',
  'IN_FASTAG': 'Indien · FASTag',
  'ID_E_TOLL': 'Indonesien · E-Toll',
  'JP_ETC': 'Japan · ETC',
  'JP_ETC2': 'Japan · ETC 2.0',
  'CA_US_NEXUS_CARD': 'Kanada / USA · NEXUS',
  'MX_IAVE': 'Mexiko · IAVE',
  'MX_PASE': 'Mexiko · PASE',
  'MX_TELEVIA': 'Mexiko · Televía',
  'US_CA_FASTRAK': 'USA · FasTrak (Kalifornien)',
  'US_FL_SUNPASS': 'USA · SunPass (Florida)',
  'US_FL_SUNPASS_PRO': 'USA · SunPass PRO (Florida)',
  'US_IL_IPASS': 'USA · I-PASS (Illinois)',
  'US_NJ_EZPASSNJ': 'USA · E-ZPass (New Jersey)',
  'US_NY_EZPASSNY': 'USA · E-ZPass (New York)',
  'US_TX_TXTAG': 'USA · TxTag (Texas)',
  'US_WA_GOOD_TO_GO': 'USA · Good To Go! (Washington)',
};

/// Vertex indices in [GoogleTrip.points]. Adjacent sections share a vertex.
/// Traffic levels are 0 (normal), 1 (slow) and 2 (jam).
class GoogleSpan {
  const GoogleSpan(this.start, this.end, this.level);
  final int start, end, level;
}

class GoogleTrip {
  const GoogleTrip({
    required this.points,
    required this.seconds,
    required this.meters,
    this.referenceSeconds,
    this.legSeconds = const [],
    this.order = const [],
    this.traffic = const [],
    this.tunnels = const [],
    this.eco = false,
    this.fuelLitres,
    this.toll,
    this.warnings = const [],
  });

  final List<LatLng> points;
  final double seconds, meters;
  final double? referenceSeconds;
  final List<double> legSeconds;

  /// Permutation of intermediate points only, in travel order.
  final List<int> order;
  final List<GoogleSpan> traffic, tunnels;
  final bool eco;

  /// Fuel equivalent in litres, including for electric and hybrid vehicles.
  final double? fuelLitres;
  final String? toll;
  final List<String> warnings;
}

const _channel = MethodChannel('priocar/routes');
const _invalid = RoutesFailure('invalid');
const _unavailable = RoutesFailure('unavailable');

/// The Android side owns the credential, endpoint, field masks and deadlines.
/// One request per invocation. Never retry a paid call after a partial reply.
class RoutesApi {
  const RoutesApi();

  Future<bool> saved() async =>
      await _invoke('saved', const {'automatic': true}) == true;

  Future<bool> legacy() async =>
      await _invoke('saved', const {'legacy': true}) == true;

  Future<String> setup() async => switch (await _invoke('setup')) {
    'saved' => 'saved',
    'cancelled' => 'cancelled',
    'busy' => 'busy',
    _ => 'unavailable',
  };

  Future<bool> delete() async =>
      await _invoke('delete', const {'automatic': true}) == 'deleted';

  Future<void> cancel() async {
    await _invoke('cancel', const {'automatic': true});
  }

  Future<List<GoogleTrip>> compute(
    List<LatLng> points, {
    RoutePreferences preferences = const RoutePreferences(),
    bool alternatives = false,
    bool details = false,
    bool optimize = false,
    bool via = false,
    bool eco = false,
    bool tolls = false,
    List<String> tollPasses = const [],
    bool avoidTunnels = false,
    double? heading,
    bool sideOfRoad = false,
    bool pickup = false,
    String engine = 'GASOLINE',
    DateTime? departure,
    String? trafficModel,
  }) async {
    final stops = points.length - 2;
    if (stops < 0 ||
        stops > 25 ||
        (optimize &&
            (stops < 1 || via || avoidTunnels || trafficModel != null)) ||
        (heading != null && !(heading >= 0 && heading <= 360)) ||
        (trafficModel != null &&
            !const {
              'BEST_GUESS',
              'OPTIMISTIC',
              'PESSIMISTIC',
            }.contains(trafficModel)) ||
        (departure != null && !departure.isAfter(DateTime.now()))) {
      throw _invalid;
    }
    // Both fuel estimation and the eco reference route require a direct trip.
    final fuel = eco && stops == 0;
    if (fuel &&
        !const {'GASOLINE', 'DIESEL', 'HYBRID', 'ELECTRIC'}.contains(engine)) {
      throw _invalid;
    }
    final modifiers = _modifiers(preferences);
    if (avoidTunnels) modifiers['avoidTunnels'] = true;
    if (fuel) modifiers['vehicleInfo'] = {'emissionType': engine};
    if (tolls && tollPasses.isNotEmpty) {
      if (!tollPasses.every(googleTollPasses.containsKey)) throw _invalid;
      modifiers['tollPasses'] = tollPasses.toSet().toList();
    }
    final references = [
      if (fuel) 'FUEL_EFFICIENT',
      if (preferences.shortest && !optimize && !via) 'SHORTER_DISTANCE',
    ];
    final extras = [
      if (details) 'TRAFFIC_ON_POLYLINE',
      if (details) 'TUNNEL_INFO_ON_POLYLINE',
      if (fuel) 'FUEL_CONSUMPTION',
      if (tolls) 'TOLLS',
    ];
    final raw = await _request('computeRoutes', {
      'origin': _waypoint(points.first, heading: heading?.round()),
      'destination': {
        ..._waypoint(points.last),
        if (sideOfRoad) 'sideOfRoad': true,
        if (pickup) 'vehicleStopover': true,
      },
      if (stops > 0)
        'intermediates': [
          for (var i = 1; i <= stops; i++)
            {..._waypoint(points[i]), if (via) 'via': true},
        ],
      'travelMode': 'DRIVE',
      'languageCode': 'de',
      // OPTIMAL is incompatible with waypoint optimization.
      'routingPreference': optimize ? 'TRAFFIC_AWARE' : 'TRAFFIC_AWARE_OPTIMAL',
      'polylineQuality': 'HIGH_QUALITY',
      if (departure != null)
        'departureTime': departure.toUtc().toIso8601String(),
      'trafficModel': ?trafficModel,
      if (alternatives && stops == 0) 'computeAlternativeRoutes': true,
      if (optimize) 'optimizeWaypointOrder': true,
      if (modifiers.isNotEmpty) 'routeModifiers': modifiers,
      if (references.isNotEmpty) 'requestedReferenceRoutes': references,
      if (extras.isNotEmpty) 'extraComputations': extras,
    });
    final visits = via ? 0 : stops;
    final trips = raw.length < 65536
        ? _trips(raw, visits, optimize)
        : await Isolate.run(() => _trips(raw, visits, optimize));
    if (preferences.shortest) {
      trips.sort((a, b) => a.meters.compareTo(b.meters));
    }
    return trips;
  }

  /// Matrix elements are separately billable. One origin and a bounded list
  /// of known candidates only. An unreachable element remains null in place.
  Future<List<double?>> matrix(
    LatLng from,
    List<LatLng> targets, {
    RoutePreferences preferences = const RoutePreferences(),
  }) async {
    final count = targets.length;
    if (count == 0) return const [];
    if (count > 25) throw _invalid;
    final modifiers = _modifiers(preferences);
    final raw = await _request('computeRouteMatrix', {
      'origins': [
        {
          'waypoint': _waypoint(from),
          if (modifiers.isNotEmpty) 'routeModifiers': modifiers,
        },
      ],
      'destinations': [
        for (final p in targets) {'waypoint': _waypoint(p)},
      ],
      'travelMode': 'DRIVE',
      'routingPreference': 'TRAFFIC_AWARE',
    });
    final rows = _json(raw);
    if (rows is! List || rows.length > count) throw _unavailable;
    final result = List<double?>.filled(count, null);
    final seen = <int>{};
    for (final row in rows) {
      if (row is! Map || (row['originIndex'] ?? 0) != 0) throw _unavailable;
      // Proto3 can omit a zero index. Elements can arrive out of order.
      final i = row['destinationIndex'] ?? 0;
      if (i is! int || i < 0 || i >= count || !seen.add(i)) throw _unavailable;
      final status = row['status'];
      if (status is Map &&
          (status['code'] ?? 0) == 0 &&
          row['condition'] == 'ROUTE_EXISTS' &&
          _trafficAware(row)) {
        result[i] = _seconds(row['duration'], allowZero: true);
      }
    }
    return result;
  }
}

Future<Object?> _invoke(String method, [Map<String, Object>? data]) async {
  try {
    return await _channel.invokeMethod<Object>(method, data);
  } on Exception {
    // Includes unsupported platforms. Never propagate native diagnostics.
    return 'unavailable';
  }
}

Future<String> _request(String method, Map<String, Object> body) async {
  final response = await _invoke(method, body);
  if (response case {'json': String json}) return json;
  throw RoutesFailure(switch (response) {
    'quota' => 'limit',
    'offline' ||
    'denied' ||
    'cancelled' ||
    'missing' ||
    'busy' ||
    'invalid' => response as String,
    _ => 'unavailable',
  });
}

Map<String, Object> _modifiers(RoutePreferences p) => {
  if (p.avoidHighways) 'avoidHighways': true,
  if (p.avoidFerries) 'avoidFerries': true,
  if (p.avoidTolls) 'avoidTolls': true,
};

Map<String, Object> _waypoint(LatLng p, {int? heading}) {
  if (!_valid(p)) throw _invalid;
  return {
    'location': {
      'latLng': {'latitude': p.latitude, 'longitude': p.longitude},
      'heading': ?heading,
    },
  };
}

bool _valid(LatLng p) => p.latitude.abs() <= 90 && p.longitude.abs() <= 180;

Object? _json(String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException {
    throw _unavailable;
  }
}

bool _trafficAware(Map row) {
  final fallback = row['fallbackInfo'];
  return fallback == null ||
      (fallback is Map && fallback['routingMode'] == 'FALLBACK_TRAFFIC_AWARE');
}

final _duration = RegExp(r'^\d{1,7}(?:\.\d{1,9})?s$');

double? _seconds(Object? raw, {bool allowZero = false}) {
  if (raw is! String || !_duration.hasMatch(raw)) return null;
  final n = double.parse(raw.substring(0, raw.length - 1));
  return n > 0 || allowZero ? n : null;
}

List<GoogleTrip> _trips(String raw, int stops, bool optimize) {
  final json = _json(raw);
  if (json is! Map || !_trafficAware(json)) throw _unavailable;
  final rows = json['routes'];
  if (rows == null || (rows is List && rows.isEmpty)) return [];
  // Primary, two alternatives, and up to two reference routes.
  if (rows is! List || rows.length > 5) throw _unavailable;
  return [for (final row in rows) _trip(row, stops, optimize)];
}

GoogleTrip _trip(Object? row, int stops, bool optimize) {
  if (row is! Map) throw _unavailable;
  final meters = row['distanceMeters'];
  final seconds = _seconds(row['duration']);
  final line = row['polyline'];
  if (meters is! int ||
      meters <= 0 ||
      meters > 50000000 ||
      seconds == null ||
      line is! Map) {
    throw _unavailable;
  }
  final points = _decode(line['encodedPolyline']);
  final order = <int>[];
  if (optimize) {
    final indices = row['optimizedIntermediateWaypointIndex'];
    if (indices is! List || indices.length != stops) throw _unavailable;
    for (final i in indices) {
      if (i is! int || i < 0 || i >= stops || order.contains(i)) {
        throw _unavailable;
      }
      order.add(i);
    }
  }
  final legs = row['legs'];
  final legSeconds = <double>[];
  if (legs != null || stops > 0) {
    if (legs is! List || legs.length != stops + 1) throw _unavailable;
    for (final leg in legs) {
      if (leg is! Map) throw _unavailable;
      legSeconds.add(
        _seconds(leg['duration'], allowZero: true) ?? (throw _unavailable),
      );
    }
  }
  final warnings = row['warnings'] ?? const [];
  if (warnings is! List ||
      warnings.length > 32 ||
      warnings.any((s) => s is! String || s.length > 2048)) {
    throw _unavailable;
  }
  final advice = row['travelAdvisory'];
  final advisory = advice is Map ? advice : const {};
  final labels = row['routeLabels'];
  final details = row['polylineDetails'];
  final fuel = _integer(advisory['fuelConsumptionMicroliters']);
  return GoogleTrip(
    points: points,
    seconds: seconds,
    meters: meters.toDouble(),
    referenceSeconds: _seconds(row['staticDuration']),
    legSeconds: legSeconds,
    order: order,
    traffic: _traffic(advisory['speedReadingIntervals'], points.length),
    tunnels: _tunnels(
      details is Map ? details['tunnelInfo'] : null,
      points.length,
    ),
    eco: labels is List && labels.contains('FUEL_EFFICIENT'),
    fuelLitres: fuel == null ? null : fuel / 1e6,
    toll: _toll(advisory['tollInfo']),
    warnings: List<String>.of(warnings.cast<String>()),
  );
}

// Preserve duplicate vertices. Traffic and tunnel indices refer to the
// original encoded polyline, even when consecutive coordinates coincide.
List<LatLng> _decode(Object? encoded) {
  if (encoded is! String) throw _unavailable;
  var i = 0, lat = 0, lng = 0;
  int delta() {
    var value = 0;
    for (var shift = 0; shift <= 25 && i < encoded.length; shift += 5) {
      final n = encoded.codeUnitAt(i++) - 63;
      if (n < 0 || n > 63) throw _unavailable;
      value |= (n & 31) << shift;
      if (n < 32) return value.isOdd ? ~(value >> 1) : value >> 1;
    }
    throw _unavailable;
  }

  final result = <LatLng>[];
  while (i < encoded.length) {
    lat += delta();
    lng += delta();
    final p = LatLng(lat / 1e5, lng / 1e5);
    if (!_valid(p) || result.length >= 200000) throw _unavailable;
    result.add(p);
  }
  if (result.length < 2) throw _unavailable;
  return result;
}

List<GoogleSpan> _traffic(Object? rows, int vertices) {
  if (rows is! List || rows.length >= vertices) return const [];
  final result = <GoogleSpan>[];
  var next = 0;
  for (final row in rows) {
    if (row is! Map) return const [];
    final start = row['startPolylinePointIndex'] ?? 0;
    final end = row['endPolylinePointIndex'];
    final level = switch (row['speed']) {
      'NORMAL' => 0,
      'SLOW' => 1,
      'TRAFFIC_JAM' => 2,
      _ => null,
    };
    if (level == null ||
        start != next ||
        end is! int ||
        end <= next ||
        end >= vertices) {
      return const [];
    }
    result.add(GoogleSpan(next, end, level));
    next = end;
  }
  return next == vertices - 1 ? result : const [];
}

List<GoogleSpan> _tunnels(Object? rows, int vertices) {
  if (rows is! List || rows.length > vertices) return const [];
  final result = <GoogleSpan>[];
  for (final row in rows) {
    if (row is! Map || row['tunnelPresence'] != 'EXISTS') continue;
    final range = row['polylinePointIndex'];
    if (range is! Map) continue;
    final start = range['startIndex'] ?? 0;
    final end = range['endIndex'];
    if (start is int &&
        end is int &&
        start >= 0 &&
        start <= end &&
        end < vertices) {
      result.add(GoogleSpan(start, end, 1));
    }
  }
  return result;
}

int? _integer(Object? value) =>
    value is String && RegExp(r'^\d{1,15}$').hasMatch(value)
    ? int.tryParse(value)
    : null;

String? _toll(Object? info) {
  if (info is! Map) return null;
  const unknown = 'Preis unbekannt';
  final prices = info['estimatedPrice'];
  if (prices is! List || prices.isEmpty || prices.length > 16) return unknown;
  final amounts = <String>[];
  for (final price in prices) {
    if (price is! Map) return unknown;
    final currency = price['currencyCode'];
    final units = _integer(price['units'] ?? '0');
    final nanos = price['nanos'] ?? 0;
    if (currency is! String ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
        units == null ||
        nanos is! int ||
        nanos < 0 ||
        nanos >= 1000000000) {
      return unknown;
    }
    final amount = (units + nanos / 1e9)
        .toStringAsFixed(2)
        .replaceFirst('.', ',');
    amounts.add('$amount $currency');
  }
  return amounts.join(' + ');
}
