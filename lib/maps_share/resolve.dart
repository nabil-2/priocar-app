import 'dart:async';
import 'dart:io';

import 'package:priobike/routing/models/waypoint.dart';

/// A selected point, or a place name/address to look up in the local search.
/// A search can be ambiguous, so let the user choose among multiple matches.
final class MapsDestination {
  final Waypoint? waypoint;
  final String? query;

  MapsDestination._point(Waypoint point) : waypoint = point, query = null;
  MapsDestination._search(String name) : waypoint = null, query = name;
}

const _maxLength = 16384;
final _link = RegExp(
  r'''https?(?:://|%3a%2f%2f)[^\s<>"“”]+''',
  caseSensitive: false,
);
final _coordinates = RegExp(
  r'^(?:loc:\s*)?([+-]?\d+(?:\.\d+)?)\s*,\s*([+-]?\d+(?:\.\d+)?)(?:\s*\((.+)\))?$',
  caseSensitive: false,
);
final _pin = RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)(?=!|$)');
final _mapsDomain = RegExp(
  r'^(?:(?:www|maps)\.)?google\.(?:com|de|at|ch|fr|nl|it|dk|be|pl|es|co\.uk)$',
);
final _shortPath = RegExp(r'^/[a-zA-Z0-9_-]{4,128}/?$');
final _legacyShortPath = RegExp(r'^/maps/[a-zA-Z0-9_-]{4,128}/?$');

/// Pasted coordinates and map links must not be sent to a text geocoder.
/// Regular street addresses (including numbers) are still searchable.
bool isMapInput(String input) =>
    input.contains('://') ||
    _link.hasMatch(input) ||
    input.toLowerCase().startsWith('geo:') ||
    input.toLowerCase().startsWith('google.navigation:') ||
    _coordinates.hasMatch(input);

/// Only Maps short URLs need network access. The redirect callback is
/// injectable so tests can cover complete redirect chains while offline.
Future<MapsDestination?> resolveMapsShare(
  String text, {
  Future<Uri?> Function(Uri) redirect = _redirect,
}) async {
  if (text.isEmpty || text.length > _maxLength) return null;
  try {
    text = text.trim();
    final link = _link.firstMatch(text);
    if (link == null) {
      // Do not forward arbitrary messages, selected text or unrelated links
      // to the geocoder. A geo: URI's first pair is only the map center.
      if (text.toLowerCase().startsWith('geo:')) {
        return _value(Uri.parse(text).queryParameters['q']);
      }
      if (text.toLowerCase().startsWith('google.navigation:')) {
        return _value(
          Uri.splitQueryString(
            text.substring('google.navigation:'.length),
          )['q'],
        );
      }
      return _coordinates.hasMatch(text) ? _value(text) : null;
    }

    var token = link.group(0)!;
    if (!token.contains('://')) token = Uri.decodeComponent(token);
    token = token.replaceFirst(RegExp(r'[.,;»]+$'), '');
    if (token.endsWith(')') && !token.contains('(')) {
      token = token.substring(0, token.length - 1);
    }
    var uri = Uri.parse(token);
    final visited = <Uri>{};
    final elapsed = Stopwatch()..start();
    while (uri.scheme == 'https' && uri.port == 443 && uri.userInfo.isEmpty) {
      if (uri.toString().length > _maxLength) return null;
      if (_mapsDomain.hasMatch(uri.host)) return _mapsUrl(uri);
      final isShort =
          uri.host == 'maps.app.goo.gl' && _shortPath.hasMatch(uri.path);
      final isLegacy =
          uri.host == 'goo.gl' && _legacyShortPath.hasMatch(uri.path);
      if (!isShort && !isLegacy) return null;
      // Do not send query/tracking parameters, fragments, credentials or any
      // part of the surrounding message. Never follow a redirect automatically.
      final short = Uri.https(uri.host, uri.path);
      if (visited.length >= 3 || !visited.add(short)) return null;
      final remaining = const Duration(seconds: 8) - elapsed.elapsed;
      if (remaining <= Duration.zero) return null;
      final next = await redirect(short).timeout(remaining);
      if (next == null) return null;
      uri = next;
    }
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  } on IOException {
    return null;
  } on TimeoutException {
    return null;
  }
  return null;
}

Future<Uri?> _redirect(Uri short) async {
  // Isolate this request from the app's backend cookies and legacy TLS policy.
  final client = HttpClient()
    ..badCertificateCallback = null
    ..connectionTimeout = const Duration(seconds: 3);
  try {
    final request = await client
        .getUrl(short)
        .timeout(const Duration(seconds: 4));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 4));
    if (!const {301, 302, 303, 307, 308}.contains(response.statusCode)) {
      return null;
    }
    final locations = response.headers[HttpHeaders.locationHeader];
    if (locations == null ||
        locations.length != 1 ||
        locations.single.length > _maxLength) {
      return null;
    }
    return short.resolve(locations.single);
  } finally {
    // Headers are enough. Do not fetch a landing page or parse website HTML.
    client.close(force: true);
  }
}

MapsDestination? _mapsUrl(Uri uri) {
  // Decode each component independently. Encoded slashes in a place name
  // are not route separators, and literal plus codes use %2B.
  final segments = uri.path
      .split('/')
      .skip(1)
      .map(Uri.decodeQueryComponent)
      .toList();
  if (segments.isNotEmpty && segments.first == 'maps') {
    segments.removeAt(0);
  } else if (!uri.host.startsWith('maps.google.')) {
    return null;
  }
  final kind = segments.isEmpty ? '' : segments.first;
  final params = uri.queryParameters;
  final destination = params['destination'] ?? params['daddr'];
  if (destination != null) return _value(destination);

  if (kind == 'dir') {
    // /dir/origin/[waypoints...]/destination permits an empty origin.
    // The following @ and data fields also describe the camera and route.
    final stops = segments
        .skip(1)
        .takeWhile((s) => !s.startsWith('@') && !s.startsWith('data='))
        .toList();
    while (stops.isNotEmpty && stops.last.isEmpty) {
      stops.removeLast();
    }
    return stops.length < 2 ? null : _value(stops.last);
  }
  final search = params['query'] ?? params['q'];
  if (kind != 'place' && kind != 'search') return _value(search);

  final name = segments.length > 1 ? segments[1] : '';
  final label = name.startsWith('@') || name.startsWith('data=') ? '' : name;
  if (kind == 'place') {
    // A selected place can be far from the @lat,lng camera position.
    // Take only explicit, unambiguous place coordinates.
    // A residual search query can describe the category originally typed
    // in Maps. An explicit selected pin is more precise. Check all data
    // sections together so two conflicting pins never select the first one.
    final markers = segments
        .where((s) => s.startsWith('data='))
        .expand(_pin.allMatches)
        .take(2)
        .toList();
    if (markers.length == 1) {
      final marker = markers.single;
      return _point(marker[1]!, marker[2]!, label);
    }
    if (markers.length > 1) return _value(label);
  }
  return _value(search ?? label);
}

MapsDestination? _value(String? raw) {
  if (raw == null) return null;
  final value = raw.trim();
  if (value.isEmpty || value.length > 512 || value.startsWith('@')) return null;
  final match = _coordinates.firstMatch(value);
  if (match != null) return _point(match[1]!, match[2]!, match[3]);
  if (value.contains('://') ||
      value.startsWith('place_id:') ||
      value.startsWith('loc:')) {
    return null;
  }
  if (RegExp(r'^[+\-.,\d\s]+$').hasMatch(value) ||
      RegExp(r'[\x00-\x1f]').hasMatch(value)) {
    return null;
  }
  return MapsDestination._search(value);
}

MapsDestination? _point(String latitude, String longitude, String? name) {
  final lat = double.tryParse(latitude);
  final lon = double.tryParse(longitude);
  if (lat == null ||
      lon == null ||
      !lat.isFinite ||
      !lon.isFinite ||
      lat.abs() > 90 ||
      lon.abs() > 180) {
    return null;
  }
  final label = name?.trim();
  final hasName =
      label != null &&
      label.isNotEmpty &&
      label.length <= 512 &&
      !RegExp(r'[\x00-\x1f]').hasMatch(label) &&
      !_coordinates.hasMatch(label);
  return MapsDestination._point(
    Waypoint(lat, lon, address: hasName ? label : null),
  );
}
