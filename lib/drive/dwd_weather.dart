import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng, Distance;

import 'odim_radar.dart';
import 'route_check.dart';
import 'route_rain.dart';
import 'route_weather.dart';
import 'solar_position.dart';

const dwdBase = 'https://opendata.dwd.de/weather';
const dwdKind =
    '$dwdBase/radar/composite/hymecng/composite_HymecNG_LATEST_000-hd5';
const dwdRain = '$dwdBase/radar/composite/rv/composite_rv_LATEST.tar';
const dwdStation = '$dwdBase/weather_reports/poi/10147-BEOB.csv';

Precipitation? kindOf(int value) => switch (value) {
  0 => Precipitation.dry,
  2 || 3 || 4 || 5 => Precipitation.rain,
  6 => Precipitation.sleet,
  7 => Precipitation.snow,
  8 => Precipitation.graupel,
  9 => Precipitation.hail,
  10 => Precipitation.heavyHail,
  _ => null,
};

typedef Station = ({
  DateTime at,
  double? cloud,
  double? speed,
  double? from,
  double? visibility,
});
Station? weatherStation(String csv, DateTime now) {
  final lines = const LineSplitter()
      .convert(csv)
      .map((s) => s.split(';'))
      .toList();
  if (lines.length < 4 || lines[1].first != '10147') return null;
  final names = lines.first, units = lines[1];
  Station? latest;
  for (final row in lines.skip(3)) {
    if (row.length < 2) continue;
    final stamp = RegExp(
      r'^(\d\d)\.(\d\d)\.(\d\d) (\d\d):(\d\d)$',
    ).firstMatch('${row[0]} ${row[1]}');
    if (stamp == null) continue;
    int v(int i) => int.parse(stamp[i]!);
    final at = DateTime.utc(2000 + v(3), v(2), v(1), v(4), v(5));
    if (at.isAfter(now) ||
        now.difference(at) >= const Duration(minutes: 90) ||
        latest != null && !at.isAfter(latest.at)) {
      continue;
    }
    double? value(String name, String unit, double max) {
      final i = names.indexOf(name);
      if (i < 0 || i >= units.length || i >= row.length || units[i] != unit) {
        return null;
      }
      final n = double.tryParse(row[i].replaceAll(',', '.'));
      return n != null && n >= 0 && n <= max ? n : null;
    }

    final cloud = value('cloud_cover_total', '%', 100);
    final direction = value(
      'mean_wind_direction_during_last_10 min_at_10_meters_above_ground',
      'Grad',
      360,
    );
    final speed = value(
      'mean_wind_speed_during last_10_min_at_10_meters_above_ground',
      'km/h',
      360,
    );
    latest = (
      at: at,
      cloud: cloud == null ? null : cloud / 100,
      speed: speed == null ? null : speed / 3.6,
      from: direction == null || speed == 0 ? null : direction % 360,
      visibility: value('horizontal_visibility', 'km', 200),
    );
  }
  return latest;
}

typedef Raster = ({DateTime at, ByteData data});
Raster readKind(Uint8List bytes) {
  final image = OdimGrid(bytes);
  if (image.text('quantity') != 'CLASS' ||
      image.text('prodname') != 'HymecNG_top_view' ||
      image.number('gain') != 1 ||
      image.number('offset') != 0 ||
      image.number('nodata') != 255 ||
      image.number('undetect') != 254) {
    throw const FormatException('HYMEC');
  }
  return (at: image.time('end'), data: image.grid(1));
}

double? rateAt(ByteData data, int? cell) {
  if (cell == null) return null;
  final raw = data.getUint32(cell * 4, Endian.little);
  if (raw == 0xffffffff || raw > 100000) return null;
  return raw == 0 ? 0 : (raw - 1) * .012;
}

typedef RadarSeries = ({List<RainGrid> grids, Raster current});
RadarSeries readRain(
  Uint8List tar,
  Set<int> routeCells,
  DateTime now, {
  bool currentOnly = false,
}) {
  final grids = <RainGrid>[];
  Raster? current;
  final ends = <DateTime>{};
  for (var cursor = 0; cursor + 512 <= tar.length;) {
    if (tar[cursor] == 0) break;
    int octal(int start, int len) => int.parse(
      ascii
          .decode(tar.sublist(cursor + start, cursor + start + len))
          .replaceAll('\u0000', '')
          .trim(),
      radix: 8,
    );
    final n = octal(124, 12);
    var sum = 0;
    for (var i = 0; i < 512; i++) {
      sum += i >= 148 && i < 156 ? 32 : tar[cursor + i];
    }
    if (sum != octal(148, 8) ||
        n <= 0 ||
        cursor + 512 + n > tar.length ||
        ![0, 48].contains(tar[cursor + 156]) ||
        grids.length >= 25) {
      throw const FormatException('Radar archive');
    }
    final image = OdimGrid(
      Uint8List.sublistView(tar, cursor + 512, cursor + 512 + n),
    );
    cursor += 512 + ((n + 511) ~/ 512) * 512;
    final run = image.time(''), end = image.time('end');
    if (image.text('quantity') != 'ACRR' ||
        image.text('prodname') != 'RV_top_view' ||
        (image.number('gain') - .001).abs() > 1e-8 ||
        (image.number('offset') + .001).abs() > 1e-8 ||
        image.number('nodata') != 4294967295 ||
        image.number('undetect') != 0 ||
        end.difference(image.time('start')) != const Duration(minutes: 5) ||
        end.millisecondsSinceEpoch % 300000 != 0 ||
        !ends.add(end) ||
        run.isAfter(now) ||
        now.difference(run) >= const Duration(minutes: 15) ||
        end.isBefore(run) ||
        end.difference(run) > const Duration(hours: 2) ||
        grids.isNotEmpty && run != grids.first.run) {
      throw const FormatException('RV metadata');
    }
    final data = image.grid(4);
    if (run == end) current = (at: run, data: data);
    // The automatic reader requests only the first member. Never treat a
    // forecast as a current observation if the order changes.
    if (currentOnly) break;
    grids.add((
      run: run,
      end: end,
      rates: {for (final cell in routeCells) cell: ?rateAt(data, cell)},
    ));
  }
  if (current == null) throw const FormatException('RV current');
  grids.sort((a, b) => a.end.compareTo(b.end));
  return (grids: grids, current: current);
}

class DwdField {
  const DwdField(this.received, this.kind, this.intensity, this.station);
  final DateTime received;
  final Raster? kind, intensity;
  final Station? station;

  RouteWeather at(LatLng p, DateTime instant) {
    final sun = solarPosition(p, instant);
    final site = const Distance()(p, const LatLng(53.6332, 9.9881)) <= 25000
        ? station
        : null;
    final cell = radarCell(p);
    WeatherValue<T>? read<T>(
      T? value,
      DateTime? time,
      String source, {
      bool measured = false,
    }) {
      if (value == null || time == null || time.isAfter(received)) return null;
      final expiry = time.add(Duration(minutes: measured ? 90 : 15));
      return WeatherValue<T>(
        value: value,
        source: source,
        observedAt: time,
        receivedAt: received,
        validUntil: expiry,
        status: !instant.isBefore(expiry)
            ? WeatherStatus.historical
            : measured
            ? WeatherStatus.reported
            : WeatherStatus.estimated,
      );
    }

    const label = 'DWD Hamburg-Fuhlsbüttel';
    return RouteWeather(
      validAt: instant,
      latitude: p.latitude,
      longitude: p.longitude,
      sunAzimuthDeg: sun.azimuth,
      sunElevationDeg: sun.elevation,
      precipitation: read(
        cell == null || kind == null ? null : kindOf(kind!.data.getUint8(cell)),
        kind?.at,
        'DWD HYMEC NG',
      ),
      intensityMmPerHour: read(
        intensity == null ? null : rateAt(intensity!.data, cell),
        intensity?.at,
        'DWD RV',
      ),
      cloudFraction: read(site?.cloud, site?.at, label, measured: true),
      windSpeedMps: read(site?.speed, site?.at, label, measured: true),
      windFromDeg: read(site?.from, site?.at, label, measured: true),
      visibilityKm: read(site?.visibility, site?.at, label, measured: true),
    );
  }
}

typedef WeatherBoard = ({DwdField field, List<RainGrid> grids});
Future<RadarSeries> _rain(Uint8List bytes, Set<int> cells, DateTime now) =>
    Isolate.run(() => readRain(bytes, cells, now));
Future<Raster> _kind(Uint8List bytes) => Isolate.run(() => readKind(bytes));
Future<WeatherBoard> loadDwd(
  http.Client client,
  Set<int> cells, {
  DwdField? cached,
}) async {
  Future<Uint8List> get(String url, int limit) =>
      publicBytes(client, Uri.parse(url), limit: limit);
  final observed = await currentReports(client, cached, kindLimit: 2 << 20);
  final kind = observed.kind, station = observed.station;
  RadarSeries? series;
  try {
    series = await _rain(
      await get(dwdRain, 16 << 20),
      cells,
      DateTime.now().toUtc(),
    );
  } catch (_) {}
  if (kind == null && station == null && series == null) {
    throw const FormatException('DWD');
  }
  return (
    field: DwdField(
      DateTime.now().toUtc(),
      kind,
      series?.current ??
          (_recent(cached?.intensity?.at, DateTime.now().toUtc(), 15)
              ? cached?.intensity
              : null),
      station,
    ),
    grids: series?.grids ?? const <RainGrid>[],
  );
}

bool _recent(DateTime? at, DateTime now, int minutes) =>
    at != null &&
    !at.isAfter(now) &&
    now.difference(at) < Duration(minutes: minutes);

/// These are the same national products for everyone. Neither location nor
/// an itinerary forms part of the request. Reuse an existing preview first.
Future<({Raster? kind, Station? station})> currentReports(
  http.Client client,
  DwdField? cached, {
  int kindLimit = 1 << 20,
}) async {
  final now = DateTime.now().toUtc();
  Raster? kind = cached?.kind;
  Station? station = cached?.station;
  if (!_recent(kind?.at, now, 5)) {
    try {
      final next = await _kind(
        await publicBytes(client, Uri.parse(dwdKind), limit: kindLimit),
      );
      if (_recent(next.at, DateTime.now().toUtc(), 15) &&
          (kind == null || next.at.isAfter(kind.at) || kind.at.isAfter(now))) {
        kind = next;
      }
    } catch (_) {}
  }
  if (!_recent(station?.at, now, 30)) {
    try {
      final bytes = await publicBytes(
        client,
        Uri.parse(dwdStation),
        limit: 128 << 10,
      );
      final next = weatherStation(latin1.decode(bytes), DateTime.now().toUtc());
      if (next != null &&
          (station == null ||
              next.at.isAfter(station.at) ||
              station.at.isAfter(now))) {
        station = next;
      }
    } catch (_) {}
  }
  return (
    kind: _recent(kind?.at, now, 15) ? kind : null,
    station: _recent(station?.at, now, 90) ? station : null,
  );
}

Future<Uint8List> currentRainBytes(http.Client client) async {
  const max = 1 << 20;
  final request = http.Request('GET', Uri.parse(dwdRain))
    ..followRedirects = false
    ..headers['Range'] = 'bytes=0-1048575';
  final response = await client
      .send(request)
      .timeout(const Duration(seconds: 15));
  final range = RegExp(
    r'^bytes 0-(\d{1,7})/(\d{1,12})$',
  ).firstMatch(response.headers['content-range'] ?? '');
  final length = range == null ? 0 : int.parse(range[1]!) + 1;
  if (response.statusCode != 206 ||
      range == null ||
      length < 513 ||
      length > max ||
      int.parse(range[2]!) < length ||
      (response.contentLength ?? length) != length) {
    await response.stream.listen(null).cancel();
    throw const FormatException('DWD range');
  }
  final bytes = BytesBuilder(copy: false);
  int? wanted;
  await for (final part in response.stream.timeout(
    const Duration(seconds: 10),
  )) {
    if (bytes.length + part.length > length) {
      throw const FormatException('DWD range size');
    }
    bytes.add(part);
    if (wanted == null && bytes.length >= 512) {
      final header = bytes.toBytes();
      wanted =
          512 +
          int.parse(
            ascii
                .decode(header.sublist(124, 136))
                .replaceAll('\u0000', '')
                .trim(),
            radix: 8,
          );
      if (wanted <= 512 || wanted > length) {
        throw const FormatException('DWD first member');
      }
    }
    if (wanted != null && bytes.length >= wanted) {
      return Uint8List.sublistView(bytes.takeBytes(), 0, wanted);
    }
  }
  throw const FormatException('DWD short range');
}

Future<Raster> _currentRain(Uint8List bytes) => Isolate.run(
  () => readRain(
    bytes,
    const {},
    DateTime.now().toUtc(),
    currentOnly: true,
  ).current,
);

Future<DwdField> loadCurrentDwd(http.Client client, DwdField? cached) async {
  final observed = await currentReports(client, cached);
  Raster? intensity = cached?.intensity;
  if (!_recent(intensity?.at, DateTime.now().toUtc(), 5)) {
    try {
      final next = await _currentRain(await currentRainBytes(client));
      if (intensity == null ||
          next.at.isAfter(intensity.at) ||
          intensity.at.isAfter(DateTime.now().toUtc())) {
        intensity = next;
      }
    } catch (_) {}
  }
  final at = DateTime.now().toUtc();
  if (!_recent(intensity?.at, at, 15)) intensity = null;
  if (observed.kind == null && intensity == null && observed.station == null) {
    throw const FormatException('DWD');
  }
  return DwdField(at, observed.kind, intensity, observed.station);
}
