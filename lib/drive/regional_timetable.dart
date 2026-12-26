import 'dart:isolate';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart' show LatLng;
import 'municipal_data.dart';
import 'rail_connection.dart' hide serviceTime;
import 'regional_rides.dart';
import 'regional_trains.dart';

typedef _StopTime = ({
  String group,
  String id,
  int sequence,
  String arrival,
  String departure,
  bool board,
  bool leave,
});
typedef _Run = ({
  String id,
  String line,
  String calendar,
  String start,
  List<_StopTime> times,
});
typedef _Service = ({String line, String from, String to, RegionalTrain train});
const _unsupported = FormatException(
  'Regionalfahrplan nicht lesbar oder zu groß. Fahrten von Hand eingeben.',
);

Future<RegionalTimetable> _parse(Uint8List bytes, DateTime now) =>
    Isolate.run(() => RegionalTimetable.read(bytes, now));
Future<TrainRealtime> _decode(
  Uint8List bytes,
  List<RegionalTrain> trains,
  DateTime at,
) => Isolate.run(() => TrainRealtime.decode(bytes, trains, at));

/// One bounded index of Hamburg rail services per locally loaded feed.
/// Never extract files, save the feed or send selected points to GTFS.de.
class RegionalTimetable {
  RegionalTimetable._(
    this.stops,
    this._runs,
    this._days,
    this._active,
    this.received,
  );
  final List<RegionalStop> stops;
  final List<_Run> _runs;
  final Map<String, DateTime> _days;
  final Map<String, Set<String>> _active;
  final DateTime received;
  static RegionalTimetable? _cached;
  static Future<RegionalTimetable> load(bool Function() current) async {
    final old = _cached, now = DateTime.now().toUtc();
    if (old != null && old._fresh(now) && current()) return old;
    final bytes = await regionalBytes(realtime: false, current: current);
    if (!current()) throw _unsupported;
    try {
      final board = await _parse(bytes, now);
      if (!current()) throw _unsupported;
      return _cached = board;
    } catch (_) {
      throw _unsupported;
    }
  }

  bool _fresh(DateTime now) =>
      !now.isBefore(received) &&
      now.difference(received) < const Duration(hours: 4);

  static Future<RegionalTimetable> read(Uint8List bytes, DateTime now) async {
    if (bytes.length > 16 << 20) throw _unsupported;
    final data = RegionalSchedule(bytes);
    final (days, active) = await data.activeDays(now, longVisit: true);
    // This pilot only handles the rv_free static feed, without transfer rules.
    // Do not infer access when a new feed adds restrictions we cannot apply.
    if (data.hasTable('transfers')) throw _unsupported;
    final groups = <String, RegionalStop>{};
    final parents = <String, String>{};
    await data.readRows('stops', (r) {
      final lat = double.tryParse(r('stop_lat')),
          lon = double.tryParse(r('stop_lon'));
      if (lat == null ||
          lon == null ||
          !(lat >= 53.4 && lat <= 53.68 && lon >= 9.75 && lon <= 10.25)) {
        return;
      }
      final id = r('stop_id'),
          parent = r('parent_station'),
          name = cleanCityLabel(r('stop_name'), max: 96);
      if (id.isEmpty || name.isEmpty || id.length > 120) return;
      if (parent.isEmpty) {
        groups[id] = (id: id, name: name, point: LatLng(lat, lon));
      }
      if (r('location_type') == '0' || r('location_type').isEmpty) {
        parents[id] = parent.isEmpty ? id : parent;
      }
      if (groups.length > 300 || parents.length > 1500) throw _unsupported;
    });
    final lines = <String, String>{};
    await data.readRows('routes', (r) {
      final label = cleanCityLabel(r('route_short_name'), max: 40);
      if (label.isNotEmpty &&
          const {'2', '100', '106', '109'}.contains(r('route_type'))) {
        lines[r('route_id')] = label;
      }
      if (lines.length > 5000) throw _unsupported;
    });
    final runs = <String, _Run>{};
    await data.readRows('trips', (r) {
      final line = lines[r('route_id')],
          id = r('trip_id'),
          service = r('service_id');
      if (line == null ||
          id.isEmpty ||
          !active.values.any((s) => s.contains(service))) {
        return;
      }
      if (runs.length >= 125000 || runs.containsKey(id)) throw _unsupported;
      runs[id] = (
        id: id,
        line: line,
        calendar: service,
        start: '',
        times: <_StopTime>[],
      );
    });
    final first = <String, ({int seq, String clock})>{};
    var kept = 0;
    await data.readRows('stop_times', (r) {
      final run = runs[r('trip_id')];
      if (run == null) return;
      final seq = int.parse(r('stop_sequence'));
      if (seq < 0) throw _unsupported;
      if (!first.containsKey(run.id) || seq < first[run.id]!.seq) {
        first[run.id] = (seq: seq, clock: r('departure_time'));
      }
      final id = r('stop_id'), group = parents[id];
      if (group == null || !groups.containsKey(group)) return;
      if (++kept > 120000 || run.times.length > 100) throw _unsupported;
      bool regular(String s) => s == '0' || s.isEmpty;
      run.times.add((
        group: group,
        id: id,
        sequence: seq,
        arrival: r('arrival_time'),
        departure: r('departure_time'),
        board: regular(r('pickup_type')),
        leave: regular(r('drop_off_type')),
      ));
    });
    final valid = <_Run>[];
    final served = <String>{};
    for (final run in runs.values) {
      if (run.times.length < 2) continue;
      run.times.sort((a, b) => a.sequence.compareTo(b.sequence));
      if (run.times.map((t) => t.sequence).toSet().length != run.times.length) {
        continue;
      }
      valid.add((
        id: run.id,
        line: run.line,
        calendar: run.calendar,
        start: first[run.id]!.clock,
        times: run.times,
      ));
      served.addAll(run.times.map((s) => s.group));
    }
    final list = groups.values.where((g) => served.contains(g.id)).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    if (list.isEmpty) throw _unsupported;
    return RegionalTimetable._(
      List.unmodifiable(list),
      valid,
      days,
      active,
      now,
    );
  }

  List<_Service> _services(RideSearch q) {
    if (q.stepFree) {
      throw const FormatException(
        'Stufenfreiheit im Regionalfahrplan unbekannt. Geprüfte Fahrten bitte von Hand eingeben.',
      );
    }
    if (q.until.difference(q.start) > const Duration(days: 1) ||
        !q.until.isAfter(q.start) ||
        q.start.difference(received) > const Duration(hours: 20)) {
      throw const FormatException(
        'Regionalfahrplan bis 24 Stunden Parkzeit und für Anfahrt am selben Tag.',
      );
    }
    final result = <_Service>[];
    final start = q.start.subtract(const Duration(hours: 6));
    for (final run in _runs) {
      _StopTime? at(String? id) =>
          run.times.where((t) => t.group == id).singleOrNull;
      final a = at(q.from.id),
          b = at(q.to.id),
          hub = q.via == null ? null : at(q.via!.id);
      // One segment per train. Prefer staying on the same train via the hub.
      final x = a ?? hub, y = b ?? hub;
      if (x == null || y == null || x == y) continue;
      final (from, to) = x.sequence < y.sequence ? (x, y) : (y, x);
      if (!from.board || !to.leave) continue;
      for (final day in _days.entries) {
        if (!_active[day.key]!.contains(run.calendar)) continue;
        final dep = serviceTime(day.value, from.departure),
            arr = serviceTime(day.value, to.arrival);
        if (dep == null ||
            arr == null ||
            !dep.isBefore(arr) ||
            dep.isBefore(start) ||
            dep.isAfter(q.until.add(const Duration(hours: 1)))) {
          continue;
        }
        final train = RegionalTrain(
          (id: run.id, day: day.key, startTime: run.start),
          (id: from.id, sequence: from.sequence, at: dep),
          (id: to.id, sequence: to.sequence, at: arr),
          false,
        );
        result.add((
          line: run.line,
          from: from.group,
          to: to.group,
          train: train,
        ));
        if (result.length > 4000) {
          throw const FormatException('Fahrplanauswahl eingrenzen.');
        }
      }
    }
    return result;
  }

  Future<RailResponse> connections(
    RideSearch q,
    bool Function() current, {
    Future<Uint8List> Function()? updates,
    DateTime Function()? clock,
  }) async {
    DateTime now() => clock?.call() ?? DateTime.now().toUtc();
    if (!_fresh(now()) || !current()) {
      throw const FormatException('Regionalfahrplan neu laden.');
    }
    final services = _services(q);
    TrainRealtime? rt;
    if (services.isNotEmpty) {
      try {
        final bytes =
            await (updates?.call() ??
                regionalBytes(realtime: true, current: current));
        if (bytes.length <= 16 << 20 && current()) {
          rt = await _decode(bytes, [for (final s in services) s.train], now());
        }
      } catch (_) {
        // The timetable still works without an up-to-date matching trip update.
      }
    }
    if (!current()) throw _unsupported;
    if (rt != null && !TrainRealtime.fresh(rt.stamp, now())) rt = null;
    var cancelled = 0, skipped = 0, matched = 0;
    final legs = <RegionalLeg>[];
    for (final s in services) {
      final t = s.train, u = rt?.updates[t.key];
      if (u?.cancelled == true) {
        cancelled++;
        continue;
      }
      if (u?.skipped == true) {
        skipped++;
        continue;
      }
      final depart = u?.departure ?? t.from.at;
      final lag = depart.difference(t.from.at);
      final arrive =
          u?.arrival ?? t.to.at.add(lag.isNegative ? Duration.zero : lag);
      if (!arrive.isAfter(depart)) continue;
      if (u != null) matched++;
      final status = u == null
          ? 'Plan'
          : u.departure != null && u.arrival != null
          ? 'Echtzeit'
          : u.departure != null
          ? 'Abfahrt aktuell, Ankunft geschätzt'
          : 'Abfahrt laut Plan, Ankunft aktuell';
      legs.add(
        RegionalLeg(
          '${t.key.day}/${t.key.id}',
          s.from,
          s.to,
          RailConnection(
            label: '${s.line} · $status',
            depart: depart,
            arrive: arrive,
            changes: 0,
            accessible: false,
          ),
        ),
      );
    }
    return (
      outbound: railDirection(legs, q),
      inbound: railDirection(legs, q, reverse: true),
      reported: matched + cancelled + skipped > 0 ? rt?.stamp : null,
      source:
          'GTFS.de · ${q.from.name} ↔ ${q.to.name} · $matched aktualisiert · $cancelled Ausfälle · $skipped ausgelassene Halte',
    );
  }
}
