import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../maps_share/resolve.dart' show isMapInput;
import 'place_rank.dart';

part 'turn_lanes.dart';
part 'route_preferences.dart';
part 'route_itinerary.dart';
part 'road_access.dart';
part 'local_access.dart';
part 'route_choices.dart';
part 'road_limits.dart';

class Place {
  const Place(
    this.name,
    this.point, {
    this.originalName,
    this.addressPoint,
    this.offline = false,
    this.fuelStop = false,
    this.restStop = false,
    this.chargingStop = false,
    this.parkingStop = false,
  });
  final bool offline;

  /// A deliberate fuelling visit, scoped to this trip and its recalculations.
  final bool fuelStop;

  /// Requires the original verified access path, even after an app restart.
  final bool restStop;

  /// A checked charging entrance must stay within reach after a reroute.
  final bool chargingStop;

  /// A verified walking route starts at this particular car park or meter.
  /// Ordinary destinations and manually entered access estimates stay flexible.
  final bool parkingStop;
  bool get checkedEntrance => chargingStop || parkingStop;
  Place asFuelStop() => fuelStop
      ? this
      : Place(
          name,
          point,
          originalName: originalName,
          addressPoint: addressPoint,
          offline: offline,
          fuelStop: true,
          restStop: restStop,
          chargingStop: chargingStop,
          parkingStop: parkingStop,
        );
  final String name;
  final LatLng point;

  /// Only for offline result rows. Keep this out of saved names and routing.
  String offlineDetail(LatLng? origin) {
    if (origin == null || !_valid(origin)) {
      return '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
    }
    const distance = DistanceHaversine(roundResult: false);
    final m = distance(origin, point);
    final value = m < 1000
        ? '${m.round()} m'
        : '${(m / 1000).toStringAsFixed(1).replaceFirst('.', ',')} km';
    return '$value Luftlinie';
  }

  /// An optional local nickname is for display. Pass the original title to
  /// navigation providers, even if the bookmark is deleted during preview.
  final String? originalName;

  /// Only set for a selected entrance. The router always uses [point].
  /// The local library groups both arrival points under the address.
  final LatLng? addressPoint;
}

class RouteException implements Exception {
  const RouteException(this.message);
  final String message;

  @override
  String toString() => message;
}

bool _valid(LatLng p) => p.latitude.abs() <= 90 && p.longitude.abs() <= 180;

LatLng? _point(Object? coords) {
  if (coords case [num lon, num lat, ...]) {
    final p = LatLng(lat.toDouble(), lon.toDouble());
    if (_valid(p)) return p;
  }
  return null;
}

String _text(Object? value) => value is String ? value.trim() : '';

/// Plain text only. Never resolve a pasted pin, share link or coordinates as
/// a side effect of editing a destination, including partial coordinates.
bool canSuggestPlace(String query) {
  final q = query.trim();
  if (q.runes.length < 2 || q.length > 200 || isMapInput(q)) return false;
  if (RegExp(
    r'(?:https?(?:[:/]|$)|www\.|://|@\S+|(?:^|\s)(?:geo:|loc:|maps\.|google\.|[a-z][\w+.-]*:)|\S+\.[a-z]{2,}/)',
    caseSensitive: false,
  ).hasMatch(q)) {
    return false;
  }
  if (RegExp(r'^[+-]?\d{1,3}\s*[.,°]').hasMatch(q)) return false;
  if (RegExp(r'^[\d\s.,+\-°]+$').hasMatch(q)) {
    // Let complete postal codes through, never a partial latitude.
    return RegExp(r'^\d{4,6}$').hasMatch(q);
  }
  return RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(q);
}

class _Superseded implements Exception {
  const _Superseded();
}

/// Keep requests to each public server at least one second apart, even when
/// two actions are submitted before the first one completes.
class _Pacer {
  final _clock = Stopwatch();
  Future<void> _tail = Future.value();

  Future<void> wait([bool Function()? active]) {
    final request = _tail.then((_) async {
      if (active?.call() == false) return;
      if (_clock.isRunning) {
        final ms = 1050 - _clock.elapsedMilliseconds;
        if (ms > 0) await Future<void>.delayed(Duration(milliseconds: ms));
      }
      // An abandoned prefix must not consume the next slot.
      if (active?.call() == false) return;
      _clock
        ..reset()
        ..start();
    });
    // Fail the individual caller if its lifecycle predicate throws. A later
    // request must still be able to acquire the next slot.
    _tail = request.catchError((Object _) {});
    return request;
  }
}

enum LocalPolicy { none, fallback, local }

class _UseLocal implements Exception {
  const _UseLocal();
}

abstract interface class LocalDirections {
  Future<LocalPolicy> policy();
  Future<List<Place>> search(String query, LatLng? near);
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination);
}

class RouteService {
  final LocalDirections? offline;
  RoutePreferences preferences = const RoutePreferences();
  RouteService({http.Client? client, this.offline})
    : _client = client ?? http.Client();

  final http.Client _client;
  static final _geocoding = _Pacer();
  static final _routing = _Pacer();
  final _searches = <Uri, Future<List<Place>>>{};
  bool _closed = false;

  static const _headers = {
    'User-Agent':
        'de.nabil.priocar/2.0 (https://github.com/nabil-2/priocar-app)',
    'Accept': 'application/json',
    'Accept-Language': 'de',
  };

  static const _fallbackDelay = Duration(seconds: 6);

  void _checkOpen() {
    if (_closed) throw StateError('RouteService disposed');
  }

  /// Resolve policy before consulting the online cache. Decode the remote
  /// result here too, so unusable geometry also triggers an offline attempt.
  Future<T> _resolve<T>(
    Future<T> Function(Stopwatch? budget) online,
    Future<T> Function(LocalDirections store) local, {
    bool Function(T)? usable,
  }) async {
    final store = offline;
    if (store == null) return online(null);
    final policy = await store.policy();
    _checkOpen();
    if (policy != LocalPolicy.local) {
      final fallback = policy == LocalPolicy.fallback;
      try {
        if (!fallback) return await online(null);
        final data = await online(Stopwatch()..start()).timeout(_fallbackDelay);
        if (usable == null || usable(data)) return data;
      } on _UseLocal {
        // The user switched to local mode while waiting for the rate limit.
      } on _RoutingChanged {
        rethrow;
      } on RouteException {
        if (!fallback) rethrow;
      } on TimeoutException {
        if (!fallback) rethrow;
      }
    }
    _checkOpen();
    final data = await local(store);
    _checkOpen();
    return data;
  }

  Future<Map<String, dynamic>> _get(
    Uri uri,
    _Pacer pacer,
    Stopwatch? budget, {
    bool Function()? active,
  }) async {
    await pacer.wait(active);
    if (active?.call() == false) throw const _Superseded();
    _checkOpen();
    // Several explicit requests can be queued. Changing to local mode, or
    // already falling back after a timeout, must prevent a late HTTP request.
    if (offline case final store?) {
      final current = await store.policy();
      _checkOpen();
      if (current == LocalPolicy.local ||
          (budget != null && budget.elapsed >= _fallbackDelay)) {
        throw const _UseLocal();
      }
    }
    if (active?.call() == false) throw const _Superseded();
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: uri.host == 'valhalla1.openstreetmap.de'
                ? {..._headers, 'X-Client-Id': 'de.nabil.priocar'}
                : _headers,
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const RouteException('Zeitüberschreitung. Bitte erneut versuchen.');
    } on http.ClientException {
      // ClientException may contain the query or coordinates. Keep it private.
      throw const RouteException(
        'Verbindung fehlgeschlagen. Bitte erneut versuchen.',
      );
    }
    if (response.statusCode == 429) {
      throw const RouteException(
        'Zu viele Anfragen. Bitte später erneut versuchen.',
      );
    }
    if (response.statusCode == 400 && pacer == _routing) {
      try {
        final error = jsonDecode(utf8.decode(response.bodyBytes));
        if (error is Map<String, dynamic> &&
            (const {'NoRoute', 'NoSegment'}.contains(error['code']) ||
                const {170, 171, 442}.contains(error['error_code']))) {
          return {...error, 'rejected': true};
        }
      } on FormatException {
        // Keep server diagnostics and any embedded coordinates private.
      }
      throw const RouteException('Keine Autoroute gefunden.');
    }
    if (response.statusCode != 200) {
      throw const RouteException('Dienst momentan nicht verfügbar.');
    }
    try {
      final result = jsonDecode(utf8.decode(response.bodyBytes));
      if (result is Map<String, dynamic>) return result;
    } on FormatException {
      throw const RouteException('Ungültige Antwort vom Server.');
    }
    throw const RouteException('Ungültige Antwort vom Server.');
  }

  Future<List<Place>> search(String query, LatLng? near) =>
      _lookup(query, near, null);

  Future<List<Place>> suggest(
    String query,
    LatLng? near, {
    required bool Function() isCurrent,
  }) async {
    if (!canSuggestPlace(query) || !isCurrent()) return const [];
    try {
      return await _lookup(query, near, isCurrent);
    } on _Superseded {
      return const [];
    }
  }

  Future<List<Place>> _lookup(
    String query,
    LatLng? near,
    bool Function()? active,
  ) async {
    if (_closed) throw StateError('RouteService disposed');
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return const [];
    final origin = near != null && _valid(near) ? near : null;
    final found = await _resolve<List<Place>>(
      (budget) => _onlineSearch(q, origin, budget, active),
      (store) async {
        if (active?.call() == false) throw const _Superseded();
        final hits = await store.search(q, origin);
        final results = <LatLng, Place>{};
        for (final hit in hits) {
          final name = hit.name.trim();
          if (name.isEmpty || !_valid(hit.point)) continue;
          results.putIfAbsent(
            hit.point,
            () => Place(name, hit.point, offline: true),
          );
        }
        if (results.isEmpty) {
          throw const RouteException(
            'Kein Treffer in den Offlinekarten. Straße ohne Hausnummer suchen oder Kartenpunkt wählen.',
          );
        }
        return List.unmodifiable(results.values);
      },
      usable: (places) => places.isNotEmpty,
    );
    if (active?.call() == false) return const [];
    // Raw matches share a coarse search area. Use precise distance only
    // on this device, with the current origin even when reusing the cache.
    final ranked = rankPlaces(q, origin, found);
    return ranked.length <= 10 ? ranked : List.unmodifiable(ranked.take(10));
  }

  Future<List<Place>> _onlineSearch(
    String q,
    LatLng? near,
    Stopwatch? budget,
    bool Function()? active,
  ) async {
    final uri = Uri.https('photon.komoot.io', '/api/', {
      'q': q,
      'lang': 'de',
      'limit': '24',
      if (near != null) ...{
        'lat': near.latitude.toStringAsFixed(1),
        'lon': near.longitude.toStringAsFixed(1),
      },
    });
    return _cachedPlaces(uri, budget, active: active);
  }

  /// A single coarse focus for an explicit station search. Never query
  /// Photon's public instance automatically or send it the route polyline.
  Future<List<Place>> stations(LatLng near, {required bool electric}) =>
      _nearbyAmenity(near, electric ? 'charging_station' : 'fuel');

  Future<List<Place>> parking(LatLng near) => _nearbyAmenity(near, 'parking');

  Future<List<Place>> _nearbyAmenity(LatLng near, String amenity) async {
    if (!_valid(near)) throw const RouteException('Ungültiger Suchbereich.');
    String coarse(double coordinate) =>
        ((coordinate * 50).round() / 50).toStringAsFixed(2);
    final uri = Uri.https('photon.komoot.io', '/reverse', {
      'lat': coarse(near.latitude),
      'lon': coarse(near.longitude),
      'include': 'osm.amenity.$amenity',
      'lang': 'de',
      'radius': '12',
      'limit': '40',
    });
    return _resolve(
      (budget) => _cachedPlaces(uri, budget, amenity: amenity),
      (_) async => throw RouteException(
        amenity == 'parking'
            ? 'Parkplatzsuche benötigt Internet.'
            : 'Stationssuche benötigt Internet.',
      ),
    );
  }

  Future<List<Place>> _cachedPlaces(
    Uri uri,
    Stopwatch? budget, {
    String? amenity,
    bool Function()? active,
  }) async {
    final cached = _searches[uri];
    if (cached != null) {
      try {
        return await cached;
      } on _Superseded {
        // Explicit submit can overtake its own queued suggestion.
        if (active?.call() == false) rethrow;
        if (identical(_searches[uri], cached)) _searches.remove(uri);
        return _cachedPlaces(uri, budget, amenity: amenity, active: active);
      }
    }
    if (_searches.length >= 32) _searches.remove(_searches.keys.first);
    final pending = _places(uri, budget, amenity: amenity, active: active);
    _searches[uri] = pending;
    try {
      final places = await pending;
      // Share a pending request, but let the user retry a completed miss.
      if (places.isEmpty && identical(_searches[uri], pending)) {
        _searches.remove(uri);
      }
      return places;
    } catch (_) {
      if (_searches[uri] == pending) _searches.remove(uri);
      rethrow;
    }
  }

  Future<List<Place>> _places(
    Uri uri,
    Stopwatch? budget, {
    String? amenity,
    bool Function()? active,
  }) async {
    final features = (await _get(
      uri,
      _geocoding,
      budget,
      active: active,
    ))['features'];
    if (features is! List) {
      throw const RouteException('Ungültige Suchergebnisse.');
    }
    final results = <LatLng, Place>{};
    for (final feature in features) {
      if (feature case {
        'geometry': {'coordinates': final coords},
        'properties': Map props,
      }) {
        if (amenity != null) {
          final extra = props['extra'];
          if (props['osm_key'] != 'amenity' ||
              props['osm_value'] != amenity ||
              feature['geometry']['type'] != 'Point' ||
              (extra is Map &&
                  (extra['access'] == 'private' ||
                      extra['access'] == 'no' ||
                      extra['motor_vehicle'] == 'no'))) {
            continue;
          }
        }
        final p = _point(coords);
        if (p == null || results.containsKey(p)) continue;
        final street = _text(props['street']);
        final number = _text(props['housenumber']);
        final city = _text(props['city']);
        final name = _text(props['name']);
        if (amenity != null && name.isEmpty && street.isEmpty) continue;
        final parts = <String>{
          if (name.isNotEmpty && name != street && name != city) name,
          if (street.isNotEmpty) '$street $number'.trim(),
          if (city.isNotEmpty) '${_text(props["postcode"])} $city'.trim(),
          if (city.isEmpty && _text(props['state']).isNotEmpty)
            _text(props['state']),
        };
        if (parts.isEmpty) continue;
        if (_text(props['countrycode']) != 'DE' &&
            _text(props['country']).isNotEmpty) {
          parts.add(_text(props['country']));
        }
        results[p] = Place(parts.join(', '), p);
      }
    }
    return List.unmodifiable(results.values);
  }

  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async => (await _directions(here, destination, active: active)).single;

  /// Stops are visited in order, including the final destination. Each
  /// arrival is a cumulative offset on the same line used by progress().
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    _checkOpen();
    if (stops.isEmpty || stops.length > 10 || !_valid(here)) {
      throw const RouteException('Ungültiger Start oder ungültige Stopps.');
    }
    final goals = List<Place>.of(stops);
    final points = [here, for (final stop in goals) stop.point];
    for (var i = 1; i < points.length; i++) {
      if (!_valid(points[i]) || _roadDistance(points[i - 1], points[i]) < 1) {
        throw const RouteException('Ungültige oder zu nahe Routenpunkte.');
      }
    }
    if (goals.length == 1) {
      final route = await directions(here, goals.single.point, active: active);
      return (
        route: route,
        arrivals: List<double>.unmodifiable([route.totalMeters]),
      );
    }
    final options = preferences;
    final uri = _roadUri(points);
    return _resolve<_Itinerary>(
      (budget) async {
        final response = await _roadRequest(
          uri,
          points,
          budget,
          options,
          active: active,
        );
        _checkOpen();
        return _onlineItinerary(response, here, goals, options);
      },
      (store) async {
        final legs = <DriveRoute>[];
        var from = here;
        for (final goal in goals) {
          // Local legs share a frozen profile. The navigation owner may
          // still cancel an obsolete trip between any two engine calls.
          if (active?.call() == false) throw const _RoutingChanged();
          final data = await _localRoute(store, from, goal.point, options);
          _checkOpen();
          if (active?.call() == false) throw const _RoutingChanged();
          final leg = DriveRoute.fromOsrm({...data, 'offline': true});
          _checkEndpoints(
            leg,
            from,
            goal.point,
            first: legs.isEmpty,
            last: legs.length + 1 == goals.length,
          );
          legs.add(leg);
          // A POI can be set back from the road. Continue from the actual
          // on-road endpoint instead of snapping the POI a second time.
          from = leg.points.last;
        }
        return _joinItinerary(legs, goals);
      },
    );
  }

  /// OSRM must route both legs in one request. Never draw a straight link
  /// between independently snapped roads, or treat a waypoint as the goal.
  Future<({DriveRoute route, double toStop})> viaStation(
    LatLng here,
    Place station,
    LatLng destination, {
    required bool electric,
    bool Function()? active,
  }) async {
    final points = [here, station.point, destination];
    if (!points.every(_valid)) throw const RouteException('Ungültiger Stopp.');
    final uri = _roadUri(points);
    final options = preferences;
    final response = await _resolve(
      (budget) => _roadRequest(uri, points, budget, options, active: active),
      (_) async =>
          throw const RouteException('Eine Route mit Stopp benötigt Internet.'),
    );
    final data = switch (response['routes']) {
      [Map first, ...] => {
        ...response,
        'routes': [_alignedStops(first, response['waypoints'])],
      },
      _ => response,
    };
    const invalid = RouteException(
      'Keine durchgehende Route über diese Station.',
    );
    const distance = DistanceHaversine(roundResult: false);
    if (data case {
      'routes': [
        {
          'legs': [
            {
              'distance': num first,
              'steps': [
                ...,
                {'maneuver': {'type': 'arrive', 'location': final arrival}},
              ],
            },
            {
              'steps': [
                {'maneuver': {'type': 'depart', 'location': final departure}},
                ...,
              ],
            },
          ],
        },
        ...,
      ],
    }) {
      final stop = _point(arrival);
      if (stop == null ||
          stop != _point(departure) ||
          distance(stop, station.point) > 100 ||
          !first.isFinite ||
          first <= 0) {
        throw invalid;
      }
      final route = DriveRoute.fromOsrm(data);
      final steps = route._steps;
      final split = steps.indexWhere((s) => s.at > 0 && s.type == 'depart');
      _checkEndpoints(route, here, destination);
      if (split < 0) {
        throw invalid;
      }
      final step = steps[split];
      if (step.at >= route.totalMeters ||
          (step.at - first).abs() > math.max(25, first * .05) ||
          route.points[route._offsets.indexOf(step.at)] != stop) {
        throw invalid;
      }
      final kind = electric ? 'Ladestopp' : 'Tankstopp';
      steps[split] = (
        at: step.at,
        street: step.street,
        ref: step.ref,
        instruction: '$kind · ${station.name.split(',').first}',
        type: 'notification',
        modifier: '',
      );
      route._station = station;
      route._stationMeters = step.at;
      return (route: route, toStop: math.max(step.at, first.toDouble()));
    }
    throw invalid;
  }

  Future<List<DriveRoute>> alternatives(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) => _directions(here, destination, alternatives: true, active: active);

  List<DriveRoute> _choices(
    Map<String, dynamic> results,
    LatLng here,
    LatLng destination,
  ) {
    if (results case {'code': 'Ok', 'routes': List rows}) {
      final choices = <DriveRoute>[];
      for (final row in rows.take(3)) {
        try {
          final route = DriveRoute.fromOsrm({
            'code': 'Ok',
            'routes': [row],
            'offline': results['offline'] == true,
            'waypoints': results['waypoints'],
          });
          _checkEndpoints(route, here, destination);
          if (!choices.any((prior) => prior.samePath(route))) {
            choices.add(route);
          }
        } on RouteException {
          // A malformed secondary route does not invalidate the other choices.
        }
      }
      if (choices.isNotEmpty) return choices;
    }
    throw const RouteException('Keine Autoroute gefunden.');
  }

  Uri _roadUri(List<LatLng> points, {bool alternatives = false}) {
    if (preferences.bits != 0) {
      return preferences.directions(points, alternatives);
    }
    String coord(LatLng p) =>
        '${p.longitude.toStringAsFixed(6)},${p.latitude.toStringAsFixed(6)}';
    return Uri.https(
      'routing.openstreetmap.de',
      '/routed-car/route/v1/driving/${points.map(coord).join(';')}',
      {
        'steps': 'true',
        'geometries': 'geojson',
        'overview': 'full',
        if (alternatives) 'alternatives': 'true',
      },
    );
  }

  Future<List<DriveRoute>> _directions(
    LatLng here,
    LatLng destination, {
    bool alternatives = false,
    LatLng? firstStop,
    bool Function()? active,
  }) async {
    if (_closed) throw StateError('RouteService disposed');
    if (!_valid(here) || !_valid(destination)) {
      throw const RouteException('Ungültiger Start- oder Zielpunkt.');
    }
    final options = preferences;
    final uri = _roadUri([here, destination], alternatives: alternatives);
    List<DriveRoute> decode(Map<String, dynamic> data, {required bool local}) {
      if (firstStop != null && _alreadyAtEntrance(data, here, destination)) {
        return const [];
      }
      final result = {...data, 'offline': local};
      if (!alternatives && !options.shortest) {
        final route = DriveRoute.fromOsrm(result);
        _checkEndpoints(route, here, destination);
        return [route];
      }
      final choices = _choices(result, here, destination);
      if (options.shortest) {
        choices.sort((a, b) => a.totalMeters.compareTo(b.totalMeters));
      } else if (options.bits != 0) {
        choices.sort(
          (a, b) => (a.seconds ?? double.infinity).compareTo(
            b.seconds ?? double.infinity,
          ),
        );
      }
      return alternatives ? List.unmodifiable(choices) : [choices.first];
    }

    return _resolve<List<DriveRoute>>(
      (budget) async => decode(
        await _roadRequest(
          uri,
          [here, destination],
          budget,
          options,
          alternatives: alternatives,
          active: active,
        ),
        local: false,
      ),
      (store) async {
        bool current() => !_closed && active?.call() != false;
        if (!current()) throw const _RoutingChanged();
        final Map<String, dynamic> data;
        try {
          data = await _localRoute(store, here, destination, options);
        } on RouteException {
          if (firstStop != null &&
              await _sameLocalEntrance(
                store,
                here,
                destination,
                firstStop,
                options,
                current,
              )) {
            return const [];
          }
          rethrow;
        }
        if (!current()) throw const _RoutingChanged();
        return decode(data, local: true);
      },
    );
  }

  Future<Map<String, dynamic>> _localRoute(
    LocalDirections store,
    LatLng from,
    LatLng to,
    RoutePreferences options,
  ) async {
    if (options.bits == 0) return store.route(from, to);
    if (store is! ConfigurableDirections) {
      throw const RouteException(
        'Diese Routenoptionen sind offline nicht verfügbar.',
      );
    }
    return store.configured(from, to, options);
  }

  void dispose() {
    _closed = true;
    _searches.clear();
    _client.close();
  }
}

class RouteProgress {
  const RouteProgress({
    required this.remaining,
    required this.offRoute,
    required this.meters,
    required this.instruction,
    required this.turnMeters,
    required this.street,
    this.type = '',
    this.modifier = '',
    this.remainingSeconds,
    this.turnSeconds,
    this.guidance,
  });

  final List<LatLng> remaining;
  final bool offRoute;
  final double meters;
  final String instruction;
  final double turnMeters;
  final String street;
  final String type, modifier;
  final double? remainingSeconds, turnSeconds;
  final LaneGuidance? guidance;

  /// On short last legs the arrival radius can include a turn or a stop.
  bool get atDestination =>
      !offRoute &&
      type != 'approach' &&
      meters < 20 &&
      (type == 'arrive' || turnMeters >= meters);
}

typedef _Step = ({
  double at,
  String street,
  String ref,
  String instruction,
  String type,
  String modifier,
});

String _instruction(Map maneuver, String road) {
  final modifier = _text(maneuver['modifier']);
  final side = modifier.endsWith('left')
      ? 'Links'
      : modifier.endsWith('right')
      ? 'Rechts'
      : '';
  final exit = maneuver['exit'];
  final action = switch (_text(maneuver['type'])) {
    '' || 'depart' || 'arrive' || 'notification' => '',
    'new name' || 'continue' when side.isEmpty && modifier != 'uturn' => '',
    'rotary' || 'roundabout' || 'roundabout turn' =>
      exit is int && exit > 0
          ? 'Im Kreisverkehr die $exit. Ausfahrt nehmen'
          : 'In den Kreisverkehr fahren',
    'exit rotary' || 'exit roundabout' => 'Kreisverkehr verlassen',
    'merge' => side.isEmpty ? 'Einfädeln' : '$side einfädeln',
    'on ramp' => side.isEmpty ? 'Auffahrt nehmen' : '$side auffahren',
    'off ramp' => side.isEmpty ? 'Ausfahrt nehmen' : '$side abfahren',
    'fork' when side.isNotEmpty => '$side halten',
    _ => switch (modifier) {
      'uturn' => 'Wenden',
      'straight' => 'Geradeaus',
      'slight left' ||
      'slight right' => 'Leicht ${side.toLowerCase()} abbiegen',
      'sharp left' || 'sharp right' => 'Scharf ${side.toLowerCase()} abbiegen',
      _ => side.isEmpty ? '' : '$side abbiegen',
    },
  };
  return action.isEmpty || road.isEmpty ? action : '$action · $road';
}

double _wrap(double degrees) => degrees > 180
    ? degrees - 360
    : degrees < -180
    ? degrees + 360
    : degrees;

/// The same junction can be passed straight through before a later turn.
/// Anchor the next maneuver to the end of the provider's step if it matches
/// the full overview, ignoring consecutive duplicate coordinates as above.
int? _stepEnd(Map step, int start, List<LatLng> points) {
  final geometry = step['geometry'];
  if (geometry is! Map || geometry['coordinates'] is! List) return null;
  final line = geometry['coordinates'] as List;
  if (line.length < 2 || _point(line.first) != points[start]) return null;
  var cursor = start;
  for (final coordinate in line.skip(1)) {
    final point = _point(coordinate);
    if (point == null) return null;
    if (point == points[cursor]) continue;
    if (++cursor >= points.length || points[cursor] != point) return null;
  }
  return cursor > start ? cursor : null;
}

typedef RoadCrossing = ({double start, double end, String name, String kind});

// OSRM classes describe the outgoing stretch at an intersection. Keep them
// only on a verified step geometry, with every boundary in travel order.
void _collectCrossings(
  List<RoadCrossing> result,
  Map step,
  String street,
  List<LatLng> points,
  List<double> offsets,
  int start,
  int end,
) {
  final rows = step['intersections'];
  if (rows is! List ||
      !rows.any((row) => row is Map && row['classes'] is List)) {
    return;
  }
  final vertices = <int>[];
  var cursor = start;
  for (final row in rows) {
    if (row is! Map) return;
    final location = _point(row['location']);
    if (location == null) return;
    while (cursor < end && points[cursor] != location) {
      cursor++;
    }
    if (cursor >= end) return;
    vertices.add(cursor++);
  }
  vertices.add(end);
  for (var i = 0; i < rows.length; i++) {
    final classes = (rows[i] as Map)['classes'];
    if (classes is! List) continue;
    for (final kind in const ['toll', 'tunnel', 'bridge']) {
      if (!classes.contains(kind)) continue;
      result.add((
        start: offsets[vertices[i]],
        end: offsets[vertices[i + 1]],
        kind: kind,
        name: street.isNotEmpty
            ? street
            : switch (kind) {
                'toll' => 'Mautstraße',
                'bridge' => 'Brücke',
                _ => 'Tunnel',
              },
      ));
    }
  }
}

/// One active journey. Feed fixes in chronological order. A new route gets a
/// new cursor, so a nearby crossing or jitter cannot undo a completed turn.
class DriveRoute {
  DriveRoute._(
    this.points,
    this._offsets,
    this._steps, [
    this.seconds,
    this._profile = const [],
    this.offline = false,
    this._lanePoints = const [],
    this.classCrossings = const [],
  ]);

  final List<LatLng> points;
  final List<double> _offsets;
  final bool offline;
  final List<_Step> _steps;
  final List<_LanePoint> _lanePoints;
  final List<RoadCrossing> classCrossings;
  final double? seconds;
  final List<({double at, double seconds})> _profile;
  LatLng? _matchedStart, _matchedEnd;
  Place? _station;
  double? _stationMeters;
  Place? get station => _station;
  double? get stationMeters => _stationMeters;

  /// A checked itinerary can contain other visits on either side of the
  /// station. Use the exact leg boundary rather than a nearest-POI search.
  void noteFuelStop(Place place, double at) {
    final vertex = _offsets.indexOf(at);
    if (!at.isFinite ||
        at <= 0 ||
        at >= totalMeters ||
        vertex < 1 ||
        !_valid(place.point) ||
        _roadDistance(points[vertex], place.point) > 100) {
      throw _disconnected;
    }
    _station = place;
    _stationMeters = at;
    final index = _steps.indexWhere(
      (s) => s.at == at && s.type == 'notification',
    );
    if (index >= 0) {
      _steps[index] = _stopNotice(
        at,
        place.asFuelStop(),
        _steps[index].street,
        _steps[index].ref,
      );
    }
  }

  /// Elapsed time at a road offset, independent of the mutable GPS cursor.
  /// A step's duration belongs to the stretch *after* its maneuver.
  double? secondsAt(double offset) {
    final total = seconds;
    if (total == null || !offset.isFinite) return null;
    if (offset <= 0) return 0;
    if (offset >= totalMeters) return total;
    if (_profile.isEmpty) return total * offset / totalMeters;
    int a = 0, b = _profile.length - 1;
    while (b - a > 1) {
      final mid = (a + b) ~/ 2;
      if (_profile[mid].at <= offset) {
        a = mid;
      } else {
        b = mid;
      }
    }
    final start = _profile[a], end = _profile[b];
    return start.seconds +
        (end.seconds - start.seconds) *
            ((offset - start.at) / (end.at - start.at));
  }

  /// A street name for comparing alternatives before starting guidance.
  String get via {
    final spans = <String, double>{};
    for (var i = 0; i < _steps.length; i++) {
      final step = _steps[i];
      if (step.street.isEmpty) continue;
      final end = i + 1 < _steps.length ? _steps[i + 1].at : totalMeters;
      spans[step.street] = (spans[step.street] ?? 0) + end - step.at;
    }
    return spans.isEmpty
        ? ''
        : spans.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  int _segment = 0;
  int _laneCursor = 0;
  double _travelled = 0;

  double get totalMeters => _offsets.last;
  double offsetAtVertex(int index) => _offsets[index];

  LatLng positionAt(double metres) {
    if (metres <= 0) return points.first;
    if (metres >= totalMeters) return points.last;
    var low = 0, high = points.length - 1;
    while (high - low > 1) {
      final mid = (low + high) ~/ 2;
      if (_offsets[mid] <= metres) {
        low = mid;
      } else {
        high = mid;
      }
    }
    final a = points[low], b = points[high];
    final t = (metres - _offsets[low]) / (_offsets[high] - _offsets[low]);
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * t,
      (a.longitude + _wrap(b.longitude - a.longitude) * t + 540) % 360 - 180,
    );
  }

  bool samePath(DriveRoute other) {
    if (points.length != other.points.length) return false;
    for (int i = 0; i < points.length; i++) {
      if (points[i] != other.points[i]) return false;
    }
    return true;
  }

  /// Offsets refer to the untrimmed OSRM path, including name changes. The
  /// car's review mode can advance independently without moving this cursor.
  List<List<Object>> get projectionSteps => [
    for (final step in _steps)
      [step.at, step.instruction, step.street, step.type, step.modifier],
  ];

  /// Road numbers are independent of spoken street names. They survive
  /// waypoint notifications and joining legs without altering the car wire.
  List<({double at, String road})> get roadReferences => [
    for (final step in _steps)
      (at: step.at, road: step.ref.isEmpty ? step.street : step.ref),
  ];

  List<List<Object>> get projectionLanes => [
    for (final point in _lanePoints)
      [
        point.at,
        [for (final lane in point.lanes) lane.wire],
      ],
  ];

  /// Parse the first alternative of an OSRM route with a full GeoJSON overview.
  factory DriveRoute.fromOsrm(Map<String, dynamic> response) {
    final route = switch (response) {
      {'code': 'Ok', 'routes': [Map route, ...]} => route,
      _ => throw const RouteException('Keine Autoroute gefunden.'),
    };
    final coords = switch (route['geometry']) {
      {'type': final type} when type != 'LineString' =>
        throw const RouteException('Fehlerhafte Routengeometrie.'),
      {'coordinates': List coords} => coords,
      _ => throw const RouteException('Fehlende Routengeometrie.'),
    };
    final points = <LatLng>[];
    final offsets = <double>[];
    const distance = DistanceHaversine(roundResult: false);
    for (final c in coords) {
      final p = _point(c);
      if (p == null) {
        throw const RouteException('Fehlerhafte Routengeometrie.');
      }
      final length = points.isEmpty ? 0.0 : distance(points.last, p);
      if (!length.isFinite) {
        throw const RouteException('Fehlerhafte Routengeometrie.');
      }
      if (points.isNotEmpty && length < 0.01) continue;
      offsets.add(offsets.isEmpty ? 0.0 : offsets.last + length);
      points.add(p);
    }
    if (points.length < 2) {
      throw const RouteException('Start und Ziel liegen zu nah beieinander.');
    }

    // Use OSRM's road distance for the total, preserving each segment's share.
    final total = route['distance'];
    // The full line should closely track the reported road distance. Ignore
    // grossly inconsistent totals instead of collapsing or stretching turns.
    if (total is num &&
        total >= offsets.last / 2 &&
        total <= offsets.last * 2) {
      final scale = total / offsets.last;
      for (var i = 1; i < offsets.length; i++) {
        offsets[i] *= scale;
      }
    }

    final steps = <_Step>[];
    final lanePoints = <_LanePoint>[];
    final crossings = <RoadCrossing>[];
    void Function(int)? pendingLanes;
    var index = 0;
    int? expected;
    final times = <({double at, double seconds})>[];
    double elapsed = 0;
    bool complete = true;
    Iterable<Map> objects(Object? data) =>
        data is List ? data.whereType<Map>() : const [];
    for (final leg in objects(route['legs'])) {
      for (final step in objects(leg['steps'])) {
        final maneuver = step['maneuver'];
        if (maneuver is! Map) {
          expected = null;
          pendingLanes = null;
          complete = false;
          continue;
        }
        if (maneuver['type'] == 'arrive') continue;
        // Full OSRM overviews contain the maneuver vertices. Match in
        // order so repeated visits to a junction stay distinct.
        final p = _point(maneuver['location']);
        final end = expected;
        expected = null;
        final i = p == null
            ? -1
            : end != null && points[end] == p
            ? end
            : points.indexOf(p, index);
        if (i < 0) {
          pendingLanes = null;
          complete = false;
          continue;
        }
        index = i + 1;
        expected = _stepEnd(step, i, points);
        // The next maneuver bounds this step, including on repeated roads.
        pendingLanes?.call(i);
        pendingLanes = step['intersections'] is List
            ? (end) => _collectLanes(
                lanePoints,
                step,
                maneuver,
                points,
                offsets,
                i,
                end,
              )
            : null;
        final duration = step['duration'];
        if (duration is num && duration.isFinite && duration > 0) {
          times.add((at: offsets[i], seconds: elapsed));
          elapsed += duration;
        } else {
          complete = false;
        }
        final name = _text(step['name']);
        final street = name.isEmpty ? _text(step['ref']) : name;
        if (expected != null) {
          _collectCrossings(
            crossings,
            step,
            street,
            points,
            offsets,
            i,
            expected,
          );
        }
        steps.add((
          at: offsets[i],
          street: street,
          ref: _text(step['ref']),
          instruction: _instruction(maneuver, street),
          type: _text(maneuver['type']),
          modifier: _text(maneuver['modifier']),
        ));
      }
    }
    pendingLanes?.call(points.length - 1);
    final duration = route['duration'];
    final totalTime =
        duration is num &&
            duration.isFinite &&
            duration > 0 &&
            duration < 31 * 86400
        ? duration.toDouble()
        : null;
    // Partial step times must never masquerade as an entire journey.
    // OSRM rounds individual durations, so normalize small differences.
    if (!complete ||
        totalTime == null ||
        times.isEmpty ||
        times.first.at != 0 ||
        times.last.at >= offsets.last ||
        !elapsed.isFinite ||
        (elapsed - totalTime).abs() > math.max(1.0, totalTime * .02)) {
      times.clear();
    } else {
      for (int i = 1; i < times.length; ++i) {
        times[i] = (
          at: times[i].at,
          seconds: times[i].seconds * totalTime / elapsed,
        );
      }
      times.add((at: offsets.last, seconds: totalTime));
    }
    return DriveRoute._(
        List.unmodifiable(points),
        offsets,
        steps,
        totalTime,
        times,
        response['offline'] == true,
        lanePoints,
        List.unmodifiable(crossings),
      )
      .._matchedStart = _roadPoint(response, last: false)
      .._matchedEnd = _roadPoint(response, last: true);
  }

  RouteProgress progress(LatLng here, {double? course}) {
    if (!_valid(here)) throw const RouteException('Standort ungültig.');
    const latScale = 111320.0;
    final lonScale = latScale * math.cos(here.latitudeInRad);
    final bearing =
        course != null && course.isFinite && course >= 0 && course < 360
        ? course * math.pi / 180
        : null;
    final east = bearing == null ? 0.0 : math.sin(bearing);
    final north = bearing == null ? 0.0 : math.cos(bearing);
    var segment = _segment;
    var along = _travelled;
    var best = double.infinity;
    var gap = double.infinity;
    var projected = points[segment];
    for (var i = _segment; i < points.length - 1; i++) {
      // Beyond 220 m the lap penalty alone is 12. No remaining segment can
      // beat a closer match. Still scan the whole route after a GPS jump.
      if (best == 0 || best <= 12 && _offsets[i] - _travelled >= 220) break;
      final a = points[i];
      final b = points[i + 1];
      final x = _wrap(here.longitude - a.longitude) * lonScale;
      final y = (here.latitude - a.latitude) * latScale;
      final dx = _wrap(b.longitude - a.longitude) * lonScale;
      final dy = (b.latitude - a.latitude) * latScale;
      final length = _offsets[i + 1] - _offsets[i];
      final minimum = ((_travelled - _offsets[i]) / length).clamp(0.0, 1.0);
      final squared = dx * dx + dy * dy;
      final t = squared == 0
          ? minimum
          : ((x * dx + y * dy) / squared).clamp(minimum, 1.0);
      final px = x - dx * t, py = y - dy * t;
      final distance = math.sqrt(px * px + py * py);
      final at = _offsets[i] + t * length;
      // Prefer a nearby section over a later lap in the same GPS error area.
      // A GPS point on the wrong side of a median can otherwise advance
      // progress irreversibly onto the return leg. Penalize only strongly
      // opposing travel near the line. An ordinary turn incurs no penalty.
      var opposing = 0.0;
      if (bearing != null && distance <= 18 && squared >= 4) {
        final cosine = (dx * east + dy * north) / math.sqrt(squared);
        opposing = ((-cosine - .5) * 20).clamp(0.0, 10.0);
      }
      final score =
          distance +
          opposing +
          ((at - _travelled - 100) * 0.1).clamp(0.0, 12.0);
      if (score >= best) continue;
      best = score;
      gap = distance;
      segment = i;
      along = at;
      projected = t == 0
          ? a
          : t == 1
          ? b
          : LatLng(
              a.latitude + t * (b.latitude - a.latitude),
              _wrap(a.longitude + t * _wrap(b.longitude - a.longitude)),
            );
    }
    final offRoute = gap > 45;
    if (!offRoute) {
      _segment = segment;
      _travelled = along;
    }
    final meters = math.max(0.0, _offsets.last - along);
    var street = '';
    var instruction = meters <= 12 ? 'Ziel erreicht' : 'Ziel voraus';
    var type = 'arrive', modifier = '';
    var turnMeters = meters;
    for (final step in _steps) {
      if (step.at <= along + 0.5) {
        street = step.street;
      } else if (step.instruction.isNotEmpty) {
        instruction = step.instruction;
        type = step.type;
        modifier = step.modifier;
        turnMeters = step.at - along;
        break;
      }
    }
    if (projected == points[segment + 1]) segment++;
    final elapsed = offRoute ? null : secondsAt(along);
    double? remainingTime(double distance) => elapsed == null
        ? null
        : math.max(0, secondsAt(along + distance)! - elapsed);

    LaneGuidance? guidance;
    if (!offRoute && (meters >= 20 || turnMeters < meters)) {
      while (_laneCursor < _lanePoints.length &&
          _lanePoints[_laneCursor].at <= along + .5) {
        _laneCursor++;
      }
      if (_laneCursor < _lanePoints.length) {
        final point = _lanePoints[_laneCursor];
        final distance = point.at - along;
        // Never show lanes from the road after the upcoming turn.
        if (distance <= turnMeters && distance <= 400) {
          guidance = LaneGuidance(
            distance,
            point.lanes,
            seconds: remainingTime(distance),
          );
        }
      }
    }
    return RouteProgress(
      // The route geometry is immutable. Share its tail across fixes without
      // copying thousands of vertices on every location update.
      remaining: UnmodifiableListView(
        [projected].followedBy(points.skip(segment + 1)),
      ),
      offRoute: offRoute,
      meters: meters,
      instruction: offRoute ? 'Route verlassen' : instruction,
      turnMeters: turnMeters,
      street: street,
      type: offRoute ? '' : type,
      modifier: offRoute ? '' : modifier,
      remainingSeconds: remainingTime(meters),
      turnSeconds: remainingTime(turnMeters),
      guidance: guidance,
    );
  }
}
