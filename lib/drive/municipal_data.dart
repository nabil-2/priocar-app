import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;
import 'route.dart';

const nearbyDistance = DistanceHaversine(roundResult: false);
const noCityData = RouteException('Stadtdaten derzeit nicht verfügbar.');

/// All calls originate from a user action. No server-supplied continuation
/// link or redirect is followed. Cancel when the originating screen goes away.
Future<String> cityText(
  Uri uri, {
  required bool Function() current,
  http.Client? client,
  int limit = 1200000,
}) async {
  if (!current() ||
      uri.scheme != 'https' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty ||
      !const {'iot.hamburg.de', 'geodienste.hamburg.de'}.contains(uri.host)) {
    throw noCityData;
  }
  final bytes = await _publicBytes(
    uri,
    current: current,
    client: client,
    limit: limit,
  );
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw noCityData;
  }
}

Future<Uint8List> regionalBytes({
  required bool realtime,
  required bool Function() current,
  http.Client? client,
}) => _publicBytes(
  realtime
      ? Uri.https('realtime.gtfs.de', '/realtime-free.pb')
      : Uri.https('download.gtfs.de', '/germany/rv_free/latest.zip'),
  current: current,
  client: client,
  limit: 16 << 20,
);

/// UBA receives time parameters only. Identify nearby stations locally.
Future<Map> federalAirTable(
  DateTime? at, {
  required bool Function() current,
  http.Client? client,
}) async {
  final to = at?.toUtc().add(const Duration(hours: 1));
  final from = to?.subtract(const Duration(hours: 3));
  String day(DateTime d) => d.toIso8601String().substring(0, 10);
  final url = Uri.https(
    'luftdaten.umweltbundesamt.de',
    '/api/air-data/v4/${to == null ? 'stations' : 'airquality'}/json',
    {
      'lang': 'de',
      if (to == null)
        'use': 'airquality'
      else ...{
        'date_from': day(from!),
        'time_from': '${from.hour}',
        'date_to': day(
          to.hour == 0 ? to.subtract(const Duration(days: 1)) : to,
        ),
        'time_to': '${to.hour == 0 ? 24 : to.hour}',
      },
    },
  );
  final bytes = await _publicBytes(
    url,
    current: current,
    client: client,
    limit: 800000,
  );
  final result = jsonDecode(utf8.decode(bytes));
  if (result is! Map || result['data'] is! Map) throw noCityData;
  return result;
}

Future<Uint8List> _publicBytes(
  Uri uri, {
  required bool Function() current,
  required int limit,
  http.Client? client,
}) async {
  if (!current()) throw noCityData;
  final transport = client ?? http.Client();
  final abort = Completer<void>();
  final timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
    if (!abort.isCompleted && !current()) abort.complete();
  });
  Future<Uint8List> fetch() async {
    final request =
        http.AbortableRequest('GET', uri, abortTrigger: abort.future)
          ..headers['User-Agent'] =
              'de.nabil.priocar/2.0 (https://github.com/nabil-2/priocar-app)'
          ..followRedirects = false;
    final reply = await transport.send(request);
    if (reply.statusCode != 200 ||
        (reply.contentLength ?? 0) > limit ||
        !current()) {
      await reply.stream.listen(null).cancel();
      throw noCityData;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in reply.stream) {
      if (!current() ||
          abort.isCompleted ||
          part.length + bytes.length > limit) {
        throw noCityData;
      }
      bytes.add(part);
    }
    if (!current()) throw noCityData;
    return bytes.takeBytes();
  }

  try {
    return await fetch().timeout(const Duration(seconds: 12));
  } on Exception {
    throw noCityData;
  } finally {
    timer.cancel();
    if (!abort.isCompleted) abort.complete();
    if (client == null) transport.close();
  }
}

Future<List<Map>> cityRows(
  Uri uri, {
  required bool Function() current,
  http.Client? client,
  String field = 'value',
  int limit = 1200000,
}) async {
  final raw = await cityText(
    uri,
    current: current,
    client: client,
    limit: limit,
  );
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded[field] is List) {
      return (decoded[field] as List).whereType<Map>().toList();
    }
  } on FormatException {
    throw noCityData;
  }
  throw noCityData;
}

String cleanCityLabel(Object? value, {int max = 180}) =>
    value is String &&
        value.length <= max &&
        !RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(value)
    ? value.trim()
    : '';

LatLng? hamburgPoint(Object? value) {
  if (value case [num x, num y, ...]) {
    if (x >= 8 && x <= 11 && y >= 53 && y <= 54) {
      return LatLng(y.toDouble(), x.toDouble());
    }
  }
  return null;
}

DateTime? measuredUtc(Object? raw) {
  if (raw is! String || !RegExp(r'(?:Z|[+-]\d\d:\d\d)$').hasMatch(raw)) {
    return null;
  }
  return DateTime.tryParse(raw)?.toUtc();
}

bool freshReport(DateTime? at, DateTime now, int minutes) =>
    at != null &&
    !at.isAfter(now) &&
    now.difference(at) <= Duration(minutes: minutes);
String twoDigits(int n) => n.toString().padLeft(2, '0');
String reportStamp(DateTime? at) {
  if (at == null) return 'Messzeit unbekannt';
  final t = at.toUtc();
  return '${twoDigits(t.day)}.${twoDigits(t.month)}.${t.year} ${twoDigits(t.hour)}:${twoDigits(t.minute)} UTC';
}

String cityBox(LatLng point, {double km = 1}) {
  final lat = double.parse(point.latitude.toStringAsFixed(3)),
      lon = double.parse(point.longitude.toStringAsFixed(3));
  final x = (lon - .016 * km).toStringAsFixed(4),
      y = (lat - .01 * km).toStringAsFixed(4),
      u = (lon + .016 * km).toStringAsFixed(4),
      v = (lat + .01 * km).toStringAsFixed(4);
  return 'POLYGON(($x $y,$u $y,$u $v,$x $v,$x $y))';
}

Uri observationQuery(
  String service,
  LatLng point, {
  double km = 1,
}) => Uri.https('iot.hamburg.de', '/v1.1/Datastreams', {
  r'$top': '100',
  r'$filter':
      "properties/serviceName eq '$service' and st_within(Thing/Locations/location, geography'${cityBox(point, km: km)}')",
  r'$expand':
      r'Thing($expand=Locations),Observations($orderby=phenomenonTime desc;$top=1)',
});

LatLng? sensorPoint(Map row) {
  if (row['Thing'] case {'Locations': [{'location': final Map loc}]}) {
    if (loc['type'] == 'Feature' && loc['geometry'] is Map) {
      return hamburgPoint(loc['geometry']['coordinates']);
    }
    if (loc['type'] == 'Point') return hamburgPoint(loc['coordinates']);
  }
  return null;
}
