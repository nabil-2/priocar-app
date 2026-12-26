import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'municipal_data.dart';
import 'parking_time.dart';
import 'route.dart';
import 'walk_air.dart';

/// UBA v4 JSON uses fixed CET, including during daylight saving time.
DateTime? _measured(Object? raw) {
  if (raw is! String ||
      !RegExp(r'^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$').hasMatch(raw)) {
    return null;
  }
  final iso = raw.replaceFirst(' ', 'T');
  final t = DateTime.tryParse('${iso}Z');
  if (t == null || t.toIso8601String() != '$iso.000Z') return null;
  return t.subtract(const Duration(hours: 1));
}

class FederalMonitor {
  const FederalMonitor(
    this.name,
    this.kind,
    this.meters,
    this.measured,
    this.grade,
    this.partial,
  );
  final String name, kind;
  final double meters;
  final DateTime? measured;
  final int? grade;
  final bool partial;
  String label(DateTime now) {
    final at = measured;
    if (at == null || at.isAfter(now)) return 'Keine aktuelle Messung';
    final stamp =
        '${civilTime(at)} Uhr · vor ${now.difference(at).inMinutes} Min.';
    if (now.difference(at) > const Duration(hours: 2)) {
      return '$stamp · veraltet';
    }
    const labels = ['sehr gut', 'gut', 'mäßig', 'schlecht', 'sehr schlecht'];
    final value = grade;
    if (value == null || value < 0 || value > 4) return '$stamp · Index fehlt';
    return '$stamp · ${labels[value]}${partial ? ' · Messreihe unvollständig' : ''}';
  }
}

List<FederalMonitor> federalMonitors(
  StreetPath walk,
  Map stations,
  Map reports,
  DateTime now,
) {
  if (walk.points.isEmpty || walk.points.length > 40000) return [];
  final names = stations['indices'],
      rows = stations['data'],
      all = reports['data'];
  if (names is! List || rows is! Map || all is! Map || rows.length > 2000) {
    throw noCityData;
  }
  int column(String name) {
    final index = names.indexOf(name);
    if (index < 0) throw noCityData;
    return index;
  }

  final title = column('station name'),
      lon = column('station longitude'),
      lat = column('station latitude'),
      type = column('station type name'),
      setting = column('station setting name');
  final x = walk.points.map((p) => p.longitude);
  final y = walk.points.map((p) => p.latitude);
  final left = x.reduce(math.min) - .1,
      right = x.reduce(math.max) + .1,
      bottom = y.reduce(math.min) - .05,
      top = y.reduce(math.max) + .05;
  final result = <FederalMonitor>[];
  for (final entry in rows.entries) {
    final row = entry.value;
    if (row is! List || row.length < names.length) continue;
    final longitude = double.tryParse('${row[lon]}'),
        latitude = double.tryParse('${row[lat]}');
    final name = cleanCityLabel(row[title]);
    if (longitude == null ||
        latitude == null ||
        name.isEmpty ||
        !(longitude >= left &&
            longitude <= right &&
            latitude >= bottom &&
            latitude <= top)) {
      continue;
    }
    final meters = monitorDistance(LatLng(latitude, longitude), walk.points);
    if (meters > 5000) continue;
    final kind = [
      cleanCityLabel(row[type]),
      cleanCityLabel(row[setting]),
    ].where((s) => s.isNotEmpty).join(' · ');
    final hours = all[entry.key];
    DateTime? measured;
    int? grade;
    bool partial = true;
    if (hours is Map) {
      for (final slice in hours.values) {
        if (slice is! List || slice.length < 3) continue;
        final stamp = _measured(slice[0]);
        if (stamp == null ||
            stamp.isAfter(now) ||
            measured != null && !stamp.isAfter(measured)) {
          continue;
        }
        measured = stamp;
        grade = slice[1] is int ? slice[1] as int : null;
        partial = slice[2] != 0;
      }
    }
    result.add(
      FederalMonitor(
        name,
        kind.isEmpty ? 'Stationstyp unbekannt' : kind,
        meters,
        measured,
        grade,
        partial,
      ),
    );
  }
  result.sort((a, b) => a.meters.compareTo(b.meters));
  return result.take(3).toList();
}

Future<List<FederalMonitor>> federalAir(
  StreetPath walk, {
  required bool Function() current,
  http.Client? client,
  DateTime? at,
}) async {
  final now = at ?? DateTime.now().toUtc();
  final stations = await federalAirTable(
    null,
    current: current,
    client: client,
  );
  if (!current()) throw noCityData;
  final observations = await federalAirTable(
    now,
    current: current,
    client: client,
  );
  if (!current()) throw noCityData;
  return federalMonitors(walk, stations, observations, now);
}
