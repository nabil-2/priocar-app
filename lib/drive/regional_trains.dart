import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show ZipDirectory, InputStream, getCrc32;

import 'roadwork_time.dart';

part 'train_updates.dart';

typedef TrainKey = ({String id, String day, String? startTime});
typedef TrainStop = ({String id, int sequence, DateTime at});

class RegionalTrain {
  const RegionalTrain(this.key, this.from, this.to, this.northbound);
  final TrainKey key;
  final TrainStop from, to;
  final bool northbound;

  /// Straight-line station distances only. The feed has no train shapes.
  DateTime? passage([TrainUpdate? update]) {
    if (update?.cancelled == true) return null;
    // Carry a single observed shift across this adjacent pair. Combining
    // a late departure with an unchanged arrival can reverse the interval.
    final shift =
        update?.departure?.difference(from.at) ??
        update?.arrival?.difference(to.at) ??
        Duration.zero;
    final a = update?.departure ?? from.at.add(shift);
    final b = update?.arrival ?? to.at.add(shift);
    final time = b.difference(a).inSeconds;
    if (time < 60 || time > 1200) return null;
    // Equal acceleration and braking ramps of up to 20 seconds. At 15.5%
    // and 84.5% the crossing always lies in the constant-speed section.
    final ramp = update?.skipped == true ? 0 : (time / 5).clamp(0, 20);
    final fraction = northbound ? .155 : .845;
    return a.add(
      Duration(seconds: (ramp / 2 + fraction * (time - ramp)).round()),
    );
  }
}

int? _clock(String s) {
  final m = RegExp(r'^(\d{1,2}):([0-5]\d):([0-5]\d)$').firstMatch(s);
  if (m == null) return null;
  return int.parse(m[1]!) * 3600 + int.parse(m[2]!) * 60 + int.parse(m[3]!);
}

/// GTFS times count from local noon minus 12 hours, including on DST days.
DateTime? serviceTime(DateTime calendar, String clock) {
  final seconds = _clock(clock);
  if (seconds == null) return null;
  final noon = hamburgTimestamp(
    '${calendar.toIso8601String().substring(0, 10)}T12:00:00',
  )!;
  return noon.add(Duration(seconds: seconds - 43200));
}

List<String> _csv(String line) {
  if (!line.contains('"')) return line.split(',');
  final cells = <String>[];
  var quote = false;
  final field = StringBuffer();
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      if (quote && i + 1 < line.length && line[i + 1] == '"') {
        field.write('"');
        i++;
      } else {
        quote = !quote;
      }
    } else if (!quote && c == ',') {
      cells.add(field.toString());
      field.clear();
    } else {
      field.write(c);
    }
  }
  if (quote) throw const FormatException('GTFS CSV');
  return cells..add(field.toString());
}

String railDay(DateTime at) =>
    hamburgClock(at).toIso8601String().substring(0, 10).replaceAll('-', '');

class RailDayMissing extends FormatException {
  const RailDayMissing()
    : super('Für diesen Tag fehlt ein gültiger Regionalfahrplan.');
}

DateTime _date(String text) {
  final parsed = DateTime.tryParse('${text}T00:00:00Z');
  if (text.length != 8 || parsed == null || railDay(parsed) != text) {
    throw const FormatException('GTFS date');
  }
  return parsed;
}

/// In-memory, streaming ZIP reader. Never extract paths or keep stop_times.
class RegionalSchedule {
  RegionalSchedule(Uint8List bytes)
    : _zip = ZipDirectory.read(InputStream(_bounded(bytes)));

  static Uint8List _bounded(Uint8List bytes) {
    if (bytes.length > 16 << 20) throw const FormatException('GTFS size');
    return bytes;
  }

  /// Civil date of the issue. Distinct from the last local HTTP check.
  Future<DateTime?> edition() async {
    if (!hasTable('feed_info')) return null;
    DateTime? day;
    await readRows('feed_info', (r) {
      final version = r('feed_version');
      const prefix = 'latest-free-';
      if (day != null || !version.startsWith(prefix)) {
        throw const FormatException('GTFS version');
      }
      day = _date(version.substring(prefix.length));
    });
    if (day == null) throw const FormatException('GTFS version');
    return day;
  }

  final ZipDirectory _zip;
  bool hasTable(String name) =>
      _zip.fileHeaders.any((h) => h.filename == '$name.txt');

  /// Bounded, CRC-checked iteration. Callers must still check exact field
  /// matches when using the optional substring prefilter.
  Future<void> readRows(
    String name,
    void Function(String Function(String)) read, {
    Set<String>? filter,
  }) async {
    final header = _zip.fileHeaders.singleWhere(
      (h) => h.filename == '$name.txt',
    );
    final file = header.file!;
    final data = file.rawContent!.toUint8List();
    const maxBytes = 80 * 1024 * 1024;
    if ((file.flags & 1) != 0 ||
        ![0, 8].contains(file.compressionMethod) ||
        header.uncompressedSize! > maxBytes) {
      throw const FormatException('GTFS ZIP');
    }
    Stream<List<int>> compressed() async* {
      for (var i = 0; i < data.length; i += 8192) {
        yield Uint8List.sublistView(data, i, (i + 8192).clamp(0, data.length));
      }
    }

    var stream = compressed();
    if (file.compressionMethod == 8) {
      stream = stream.transform(ZLibDecoder(raw: true));
    }
    var size = 0, crc = 0;
    final lines = stream
        .map((chunk) {
          size += chunk.length;
          if (size > maxBytes) throw const FormatException('GTFS size');
          crc = getCrc32(chunk, crc);
          return chunk;
        })
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    final fields = <String, int>{};
    await for (final line in lines) {
      if (line.isEmpty) continue;
      if (line.length > 16384) throw const FormatException('GTFS row');
      if (fields.isEmpty) {
        for (final (i, key) in _csv(line).indexed) {
          if (key.isEmpty || fields.containsKey(key)) {
            throw const FormatException('GTFS duplicate column');
          }
          fields[key] = i;
        }
        continue;
      }
      if (filter != null && !filter.any(line.contains)) continue;
      final row = _csv(line);
      if (row.length != fields.length) throw const FormatException('GTFS row');
      String cell(String key) {
        final i = fields[key];
        if (i == null || i >= row.length) {
          throw const FormatException('GTFS column');
        }
        return row[i];
      }

      read(cell);
    }
    if (size != header.uncompressedSize ||
        crc != header.crc32 ||
        fields.isEmpty) {
      throw const FormatException('GTFS incomplete');
    }
  }

  /// Schedules covering a visit of at most 24 hours, including a previous
  /// operating day's late trains and the extra date across a DST change.
  Future<(Map<String, DateTime>, Map<String, Set<String>>)> activeDays(
    DateTime at, {
    bool longVisit = false,
  }) async {
    if (hasTable('frequencies')) {
      throw const FormatException('GTFS frequencies');
    }
    await readRows('agency', (r) {
      if (r('agency_timezone') != 'Europe/Berlin') {
        throw const FormatException('GTFS zone');
      }
    });
    final local = hamburgClock(at);
    final days = <String, DateTime>{};
    for (final shift in [-1, 0, 1, if (longVisit) 2]) {
      final date = DateTime.utc(local.year, local.month, local.day + shift);
      days[date.toIso8601String().substring(0, 10).replaceAll('-', '')] = date;
    }
    final active = {for (final d in days.keys) d: <String>{}};
    const weekdays = [
      'monday',
      'tuesday',
      'wednesday',
      'thursday',
      'friday',
      'saturday',
      'sunday',
    ];
    if (hasTable('calendar')) {
      final seen = <String>{};
      await readRows('calendar', (r) {
        if (r('service_id').isEmpty ||
            !seen.add(r('service_id')) ||
            _date(r('start_date')).isAfter(_date(r('end_date')))) {
          throw const FormatException('GTFS calendar');
        }
        for (final entry in days.entries) {
          final day = entry.key;
          if (day.compareTo(r('start_date')) < 0 ||
              day.compareTo(r('end_date')) > 0) {
            continue;
          }
          final flag = r(weekdays[entry.value.weekday - 1]);
          if (flag != '0' && flag != '1') {
            throw const FormatException('GTFS weekday');
          }
          if (flag == '1') active[day]!.add(r('service_id'));
        }
      });
    }
    if (hasTable('calendar_dates')) {
      final seen = <(String, String)>{};
      await readRows('calendar_dates', (r) {
        final day = active[r('date')];
        if (day == null) return;
        if (r('service_id').isEmpty ||
            !seen.add((r('date'), r('service_id')))) {
          throw const FormatException('GTFS duplicate exception');
        }
        if (r('exception_type') == '1') {
          day.add(r('service_id'));
        } else if (r('exception_type') == '2') {
          day.remove(r('service_id'));
        } else {
          throw const FormatException('GTFS exception');
        }
      });
    }
    if (active[railDay(at)]!.isEmpty) throw const RailDayMissing();
    return (days, active);
  }

  /// Koppeldamm pilot, adjacent scheduled stops only. No inference about
  /// other passenger services, freight or a specific track assignment.
  Future<List<RegionalTrain>> corridor(DateTime at) async {
    final (days, active) = await activeDays(at);
    final stops = <String, String>{};
    await readRows('stops', (r) {
      final name = r('stop_name').split(',').first;
      if (name == 'Tornesch' || name == 'Elmshorn') stops[r('stop_id')] = name;
    });
    if (stops.values.toSet().length != 2) {
      throw const FormatException('GTFS stops');
    }
    final pairs =
        <String, List<({String stop, int seq, String dep, String arr})>>{};
    await readRows('stop_times', (r) {
      final stop = r('stop_id');
      if (!stops.containsKey(stop)) return;
      (pairs[r('trip_id')] ??= []).add((
        stop: stop,
        seq: int.parse(r('stop_sequence')),
        dep: r('departure_time'),
        arr: r('arrival_time'),
      ));
    }, filter: stops.keys.toSet());
    final result = <RegionalTrain>[];
    await readRows('trips', (r) {
      final id = r('trip_id');
      final rows = pairs[id];
      if (rows == null || rows.length != 2) return;
      rows.sort((a, b) => a.seq.compareTo(b.seq));
      final a = rows.first, b = rows.last;
      if (stops[a.stop] == stops[b.stop] || a.seq + 1 != b.seq) return;
      for (final entry in days.entries) {
        if (!active[entry.key]!.contains(r('service_id'))) continue;
        final dep = serviceTime(entry.value, a.dep),
            arr = serviceTime(entry.value, b.arr);
        if (dep == null || arr == null || !arr.isAfter(dep)) continue;
        result.add(
          RegionalTrain(
            (id: id, day: entry.key, startTime: null),
            (id: a.stop, sequence: a.seq, at: dep),
            (id: b.stop, sequence: b.seq, at: arr),
            stops[a.stop] == 'Tornesch',
          ),
        );
      }
    });
    final day = railDay(at);
    if (!result.any((t) => t.key.day == day || railDay(t.from.at) == day)) {
      throw const RailDayMissing();
    }
    return result;
  }
}
