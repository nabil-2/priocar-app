// Current German civil time rules (Sommerzeitverordnung § 2). Calendar
// arithmetic uses UTC fields, independent of the phone's configured zone.
const _day = Duration(days: 1);
const _cet = Duration(hours: 1), _cest = Duration(hours: 2);

Duration _offset(DateTime utc) {
  DateTime change(int month) {
    final last = DateTime.utc(utc.year, month, 31, 1);
    return last.subtract(Duration(days: last.weekday % 7));
  }

  return !utc.isBefore(change(3)) && utc.isBefore(change(10)) ? _cest : _cet;
}

/// Hamburg clock fields for display. This is no longer an instant.
DateTime hamburgClock(DateTime instant) {
  final utc = instant.toUtc();
  return utc.add(_offset(utc));
}

final _timestamp = RegExp(
  r'^(\d{4}-\d\d-\d\d[T ](?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d+)?)'
  r'(Z|[+-](?:(?:0\d|1[0-3]):?[0-5]\d|14:?00))?$',
);

/// WFS feature timestamps omit the zone. Reject skipped or ambiguous local
/// times, but respect an explicit UTC offset on a collection or feature.
DateTime? hamburgTimestamp(String raw) {
  final match = _timestamp.firstMatch(raw.trim());
  if (match == null) return null;
  final wall = DateTime.parse('${match[1]}Z');
  if (!wall.toIso8601String().startsWith(match[1]!.substring(0, 10))) {
    return null; // DateTime.parse normalizes out-of-range calendar dates.
  }
  if (match[2] != null) return DateTime.parse(match[0]!);
  final winter = wall.subtract(_cet), summer = wall.subtract(_cest);
  final a = _offset(winter) == _cet, b = _offset(summer) == _cest;
  if (a == b) return null;
  return a ? winter : summer;
}

DateTime? _date(String raw) {
  final m = RegExp(r'^(\d\d)\.(\d\d)\.(\d{4})$').firstMatch(raw.trim());
  if (m == null) return null;
  final day = int.parse(m[1]!), month = int.parse(m[2]!);
  final date = DateTime.utc(int.parse(m[3]!), month, day);
  return date.day == day && date.month == month ? date : null;
}

final _repeat = RegExp(r'\b(täglich|jede nacht|jeden tag|nachts)\b');
final _times = RegExp(
  r'\b([01]?\d|2[0-3])(?:[:.]([0-5]\d))?\s*(?:uhr\s*)?'
  r'(?:bis(?:\s+um)?|[-–—])\s*'
  r'([01]?\d|2[0-4])(?:[:.]([0-5]\d))?\s*(?:uhr)?\b',
);
final _complex = RegExp(
  r'\d[:.]\d|\b(uhr|werktags?|wochenend\w*|feiertag\w*|tagsüber|'
  r'mo|di|mi|do|fr|sa|so|montags?|dienstags?|mittwochs?|donnerstags?|'
  r'freitags?|samstags?|sonntags?|außer|ausgenommen|zeitweise|nicht)\b',
);
final _opening = RegExp(
  r'\b(teilöffnung|freigabe|geöffnet|freigegeben|befahrbar|aufgehoben)\b',
);
// An exception for e.g. buses or residents cannot clear a general warning.
final _limited = RegExp(
  r'\b(gesperrt|für|nur|teil\w*|anlieger\w*|liefer\w*|bus\w*|rad\w*|fuß\w*|'
  r'rettungs\w*|einsatz\w*|linien\w*|fahrstreifen\w*|spur\w*)\b|öpnv',
);

class RoadworkSchedule {
  const RoadworkSchedule._(
    this._first,
    this._last,
    this.uncertain, [
    this._from = 0,
    this._to = 1440,
    this._except = false,
  ]);
  final DateTime _first, _last;
  final int _from, _to;
  final bool _except;

  /// Only the outer date range is reliable for complex multi-phase text.
  final bool uncertain;

  static RoadworkSchedule? tryParse(String begin, String end, String scope) {
    final first = _date(begin), last = _date(end);
    if (first == null || last == null || first.isAfter(last)) return null;
    final text = scope.toLowerCase();
    final times = _times.firstMatch(text);
    final repeat = _repeat.hasMatch(text);
    final opening = _opening.hasMatch(text);
    final rest = times == null ? text : text.replaceFirst(times[0]!, '');
    if (times == null ||
        !repeat ||
        (opening && _limited.hasMatch(text)) ||
        _complex.hasMatch(rest) ||
        _times.hasMatch(rest) ||
        (!times[0]!.contains('uhr') && times[2] == null && times[4] == null)) {
      return RoadworkSchedule._(
        first,
        last,
        times != null || repeat || _complex.hasMatch(text),
      );
    }
    int minutes(int i) =>
        int.parse(times[i]!) * 60 + int.parse(times[i + 1] ?? '0');
    final from = minutes(1), to = minutes(3);
    if (from == to || to > 1440 || (from == 0 && to == 1440)) {
      return RoadworkSchedule._(first, last, true);
    }
    return RoadworkSchedule._(first, last, false, from, to, opening);
  }

  // Clock minutes within the construction dates (inclusive). No previous
  // night's work can spill into the first day before construction starts.
  List<(int, int)> _periods(DateTime day) {
    if (_from < _to) {
      return _except ? [(0, _from), (_to, 1440)] : [(_from, _to)];
    }
    final morning = day == _first ? 0 : _to;
    return _except ? [(morning, _from)] : [(0, morning), (_from, 1440)];
  }

  /// Fraction of possible shifts of [enter, leave) that intersect the works.
  /// A uniform +/- uncertainty shifts both ends together. Merge the shifts,
  /// since a single trip can intersect several separate working periods.
  double overlap(
    DateTime enter,
    DateTime leave, {
    Duration uncertainty = Duration.zero,
  }) {
    if (!enter.isBefore(leave) || uncertainty.isNegative) return 0;
    final radius = uncertainty.inMicroseconds;
    var cursor = -radius, covered = 0;
    final earliest = hamburgClock(enter.subtract(uncertainty));
    final latest = hamburgClock(leave.add(uncertainty));
    var day = DateTime.utc(earliest.year, earliest.month, earliest.day);
    if (day.isBefore(_first)) day = _first;
    while (!day.isAfter(_last) && !day.isAfter(latest)) {
      // Split at 01:00 UTC on clock-change days. A repeated hour can
      // contribute twice, and a skipped hour contributes no elapsed time.
      final before = _offset(day), after = _offset(day.add(_day));
      final change = day.add(const Duration(hours: 1));
      for (final offset in {before, after}) {
        for (final (a, b) in _periods(day)) {
          var start = day.add(Duration(minutes: a)).subtract(offset);
          var end = day.add(Duration(minutes: b)).subtract(offset);
          if (offset != before && start.isBefore(change)) start = change;
          if (offset != after && end.isAfter(change)) end = change;
          if (!start.isBefore(end)) continue;
          final low = start.difference(leave).inMicroseconds;
          final high = end.difference(enter).inMicroseconds;
          if (radius == 0 && low < 0 && high > 0) return 1;
          if (high <= cursor || low >= radius) continue;
          final right = high.clamp(cursor, radius);
          covered += right - low.clamp(cursor, right);
          cursor = right;
        }
      }
      day = day.add(_day);
    }
    return radius == 0 ? 0 : covered / (2 * radius);
  }
}
