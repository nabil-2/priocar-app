import 'dart:async';

import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'route.dart';

/// The phone and both automotive surfaces share the same engine and map store.
class OfflineAccess implements ConfigurableDirections {
  static const _channel = MethodChannel('priocar/offline');
  int _revision = 0;
  bool _closed = false;
  bool _weatherOnline = false;
  bool get weatherOnline => !_closed && _weatherOnline;
  void Function(bool)? _listener;

  void watch(void Function(bool) onMode) {
    _listener = onMode;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'modeChanged') {
        _revision++;
        _update(call.arguments as Map);
      }
    });
    unawaited(policy().onError<RouteException>((_, _) => LocalPolicy.none));
  }

  LocalPolicy _update(Map? state) {
    // Stay silent until Android reports both connectivity and local policy.
    _weatherOnline =
        state?['online'] == true && state?['preferOffline'] == false;
    final policy = state?['available'] != true
        ? LocalPolicy.none
        : state?['online'] != true || state?['preferOffline'] == true
        ? LocalPolicy.local
        : LocalPolicy.fallback;
    if (!_closed) _listener?.call(policy == LocalPolicy.local);
    return policy;
  }

  @override
  Future<LocalPolicy> policy() async {
    final rev = _revision;
    try {
      final current = await _channel.invokeMapMethod<String, dynamic>('mode');
      if (_closed) throw const RouteException('Anfrage beendet.');
      if (rev != _revision) return policy();
      return _update(current);
    } on MissingPluginException {
      return LocalPolicy.none;
    } on PlatformException {
      throw const RouteException('Offline-Einstellungen nicht verfügbar.');
    }
  }

  @override
  Future<List<Place>> search(String query, LatLng? near) async {
    try {
      final rows = await _channel.invokeListMethod<dynamic>('search', {
        'query': query,
        'lat': near?.latitude,
        'lon': near?.longitude,
      });
      return [
        for (final row in rows ?? const [])
          if (row case {'name': String name, 'lat': num lat, 'lon': num lon})
            if (name.isNotEmpty && lat.abs() <= 90 && lon.abs() <= 180)
              Place(
                name,
                LatLng(lat.toDouble(), lon.toDouble()),
                offline: true,
              ),
      ];
    } on PlatformException {
      throw const RouteException('Offline-Suche fehlgeschlagen.');
    }
  }

  @override
  Future<Map<String, dynamic>> route(LatLng here, LatLng destination) =>
      configured(here, destination, const RoutePreferences());

  @override
  Future<Map<String, dynamic>> configured(
    LatLng here,
    LatLng destination,
    RoutePreferences preferences,
  ) async {
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>('route', {
        'startLat': here.latitude,
        'startLon': here.longitude,
        'endLat': destination.latitude,
        'endLon': destination.longitude,
        if (preferences.bits != 0) ...preferences.payload,
      });
      if (data == null) {
        throw const RouteException('Keine Offline-Autoroute gefunden.');
      }
      return data;
    } on PlatformException catch (e) {
      throw RouteException(e.message ?? 'Offline-Routing fehlgeschlagen.');
    }
  }

  void close() {
    _closed = true;
    if (_listener != null) _channel.setMethodCallHandler(null);
    _listener = null;
  }
}
