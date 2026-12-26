part of 'regional_trains.dart';

class TrainUpdate {
  const TrainUpdate({
    this.departure,
    this.arrival,
    this.cancelled = false,
    this.skipped = false,
  });
  final DateTime? departure, arrival;
  final bool cancelled, skipped;
}

/// Read only GTFS-Realtime FeedHeader and TripUpdate fields. Length-delimited
/// fields share the input buffer. Invalid wire types invalidate the snapshot.
class _Message {
  _Message(this.bytes);
  final Uint8List bytes;
  int i = 0;
  int _uint() {
    var v = 0;
    for (var shift = 0; shift < 64; shift += 7) {
      if (i >= bytes.length) break;
      final n = bytes[i++];
      v |= (n & 127) << shift;
      if (n < 128) return v;
    }
    throw const FormatException('GTFS-RT varint');
  }

  Iterable<(int, Object)> fields() sync* {
    while (i < bytes.length) {
      final tag = _uint(), field = tag >> 3;
      if (field <= 0) throw const FormatException('GTFS-RT field');
      switch (tag & 7) {
        case 0:
          yield (field, _uint());
        case 1:
          i += 8;
        case 2:
          final length = _uint();
          if (length < 0 || length > bytes.length - i) {
            throw const FormatException('GTFS-RT size');
          }
          final start = i;
          i += length;
          yield (field, Uint8List.sublistView(bytes, start, i));
        case 5:
          i += 4;
        default:
          throw const FormatException('GTFS-RT wire');
      }
      if (i > bytes.length) throw const FormatException('GTFS-RT truncated');
    }
  }
}

extension on Uint8List {
  Iterable<(int, Object)> get _fields => _Message(this).fields();
  Map<int, Object> get _parts => {for (final (k, v) in _fields) k: v};
}

extension on Map<int, Object> {
  String? text(int field) =>
      this[field] == null ? null : utf8.decode(this[field] as Uint8List);
  DateTime? instant(int field) => this[field] == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(
          (this[field] as int) * 1000,
          isUtc: true,
        );
}

class TrainRealtime {
  const TrainRealtime(this.stamp, this.updates);
  final DateTime stamp;
  final Map<TrainKey, TrainUpdate> updates;
  static bool fresh(DateTime stamp, DateTime now) =>
      !stamp.isAfter(now.add(const Duration(seconds: 15))) &&
      now.difference(stamp) < const Duration(minutes: 2);

  static TrainRealtime decode(
    Uint8List bytes,
    List<RegionalTrain> trains,
    DateTime now,
  ) {
    final byKey = {for (final train in trains) train.key: train};
    // A non-frequency train may omit its start clock. Match a missing
    // clock only when this trip and operating day identify exactly one run.
    final unique = <(String, String), RegionalTrain?>{};
    for (final train in trains) {
      final day = (train.key.id, train.key.day);
      unique[day] = unique.containsKey(day) ? null : train;
    }
    final result = <TrainKey, TrainUpdate>{};
    final seen = <TrainKey>{};
    DateTime? stamp;
    for (final (field, v) in bytes._fields) {
      if (field == 1) {
        final header = (v as Uint8List)._parts;
        stamp = header.instant(3);
        if (stamp == null || !fresh(stamp, now) || (header[2] ?? 0) != 0) {
          throw const FormatException('GTFS-RT stale');
        }
      }
      if (field != 2) continue;
      final entity = (v as Uint8List)._parts;
      if (entity[2] == 1 || entity[3] == null) continue;
      final update = entity[3] as Uint8List;
      final parts = update._parts;
      final trip = (parts[1] as Uint8List)._parts;
      final id = trip.text(1), date = trip.text(3);
      if (id == null || date == null) continue;
      final clock = trip.text(2);
      final train = clock == null
          ? unique[(id, date)]
          : byKey[(id: id, day: date, startTime: clock)] ??
                byKey[(id: id, day: date, startTime: null)];
      if (train == null) continue;
      final key = train.key;
      if (!seen.add(key)) {
        result.remove(key);
        continue;
      }
      final observed = parts.instant(4);
      if (observed != null && !fresh(observed, now)) continue;
      if (trip[4] == 3) {
        result[key] = const TrainUpdate(cancelled: true);
        continue;
      }
      if ((trip[4] ?? 0) != 0) continue;
      DateTime? departure, arrival;
      var skipped = false;
      for (final (k, value) in update._fields) {
        if (k != 2) continue;
        final stop = (value as Uint8List)._parts;
        bool same(TrainStop s) =>
            (stop[1] == s.sequence || stop.text(4) == s.id) &&
            (stop[1] == null || stop[1] == s.sequence) &&
            (stop[4] == null || stop.text(4) == s.id);
        final first = same(train.from);
        if (!first && !same(train.to)) continue;
        if (stop[5] == 1) skipped = true;
        if ((stop[5] ?? 0) != 0) continue;
        final raw = stop[first ? 3 : 2] as Uint8List?;
        if (raw == null) continue;
        final event = raw._parts;
        final delay = (event[1] as int?)?.toSigned(32);
        final scheduled = first ? train.from.at : train.to.at;
        final at =
            event.instant(2) ??
            (delay == null ? null : scheduled.add(Duration(seconds: delay)));
        if (at == null || at.difference(scheduled).inSeconds.abs() > 21600) {
          continue;
        }
        if (first) {
          departure = at;
        } else {
          arrival = at;
        }
      }
      if (skipped || departure != null || arrival != null) {
        result[key] = TrainUpdate(
          departure: departure,
          arrival: arrival,
          skipped: skipped,
        );
      }
    }
    if (stamp == null) throw const FormatException('GTFS-RT header');
    return TrainRealtime(stamp, result);
  }
}
