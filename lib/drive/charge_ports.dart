import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart' show LatLng;
import 'municipal_data.dart';
import 'route.dart';

class ChargePort {
  const ChargePort(
    this.id,
    this.place,
    this.connector,
    this.status,
    this.observed,
    this.meters, {
    this.streamName,
  });
  final int id;
  final String? streamName;
  final Place place;
  final String connector, status;
  final DateTime? observed;
  final double meters;
  bool free(DateTime now) =>
      status == 'AVAILABLE' && freshReport(observed, now, 5);
  bool get blocked => !const {'AVAILABLE', 'UNKNOWN'}.contains(status);
  bool occupied(DateTime now) => blocked && freshReport(observed, now, 5);
  String availability(DateTime now) {
    if (free(now)) return 'Frei gemeldet';
    if (blocked) return 'Zuletzt belegt oder außer Betrieb';
    return 'Verfügbarkeit unbekannt';
  }
}

Future<List<ChargePort>> chargePorts(
  LatLng point, {
  required bool Function() current,
  http.Client? client,
  DateTime? receivedAt,
}) async {
  const service = 'HH_STA_E-Ladestationen';
  final rows = await cityRows(
    observationQuery(service, point),
    current: current,
    client: client,
  );
  final result = <ChargePort>[];
  final received = receivedAt ?? DateTime.now();
  // Identical repeats carry no extra evidence. Conflicting repeats can
  // otherwise hide an occupied reading behind an earlier free one.
  final unique = <int, Map?>{};
  for (final row in rows) {
    final id = row['@iot.id'];
    if (id is! int) continue;
    if (!unique.containsKey(id)) {
      unique[id] = row;
    } else if (unique[id] != null &&
        jsonEncode(unique[id]) != jsonEncode(row)) {
      unique[id] = null;
    }
  }
  for (final MapEntry(key: id, value: row) in unique.entries) {
    if (row == null) continue;
    final location = sensorPoint(row);
    final props = row['properties'];
    if (location == null ||
        props is! Map ||
        props['serviceName'] != service ||
        props['layerName'] != 'Status_E-Ladepunkt') {
      continue;
    }
    final connector = cleanCityLabel(props['connectorType']);
    final locations = row['Thing']['Locations'] as List;
    final title = cleanCityLabel(locations.single['description']);
    final gap = nearbyDistance(location, point);
    if (gap > 1000 || connector.isEmpty) continue;
    final obs = row['Observations'];
    final entry = obs is List && obs.isNotEmpty && obs.first is Map
        ? obs.first as Map
        : const {};
    final state = cleanCityLabel(entry['result']);
    final observed = measuredUtc(entry['phenomenonTime']);
    result.add(
      ChargePort(
        id,
        Place(title.isEmpty ? 'Ladepunkt $id' : title, location),
        connector,
        state.isEmpty ? 'UNKNOWN' : state,
        observed?.isAfter(received) == true ? null : observed,
        gap,
        streamName: cleanCityLabel(row['name']),
      ),
    );
  }
  result.sort((a, b) => a.meters.compareTo(b.meters));
  return result;
}
