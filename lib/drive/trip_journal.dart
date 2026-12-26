part of 'reports.dart';

TrafficLoad? _loadAt(int index) => index < 0 ? null : TrafficLoad.values[index];

_Journey? _sampleFrom(int id, Object? row) {
  if (row case [
    String route,
    int day,
    int slot,
    bool live,
    int traffic,
    int elapsed,
    final baseline,
  ]) {
    if (route.isEmpty ||
        route.length > 16 ||
        !RegExp(r'^[0-9a-f]+$').hasMatch(route) ||
        day.abs() > 99000000 ||
        slot < 0 ||
        slot > 23 ||
        traffic < -1 ||
        traffic >= TrafficLoad.values.length ||
        elapsed <= 0 ||
        elapsed > 86400) {
      return null;
    }
    return (
      id: id,
      route: route,
      day: day,
      slot: slot,
      live: live,
      traffic: traffic,
      elapsed: elapsed,
      baseline: baseline is num && _validDuration(baseline.toDouble())
          ? baseline.toDouble()
          : null,
    );
  }
  return null;
}

/// History contains numeric measurements, clock readings, an optional name
/// and a coarse route identifier. No GPS data, signal names or Google ETA.
extension _Record on TripReport {
  int get day => _dayAtStart ?? _day(departure!);
  int get slot => _slotAtStart ?? _slot(departure!);

  List<Object?> get _summary => [
    routeKey,
    day,
    slot,
    live,
    _matchingTraffic,
    elapsed,
    baseline,
  ];

  Map<String, String> _row({DateTime? checkpoint}) {
    final partial = checkpoint != null;
    final result = <String, Object?>{
      'start': departure!.millisecondsSinceEpoch,
      'end': (checkpoint ?? ended!).millisecondsSinceEpoch,
      'route': routeKey,
      if (title != null) 'title': title,
      'meters': plannedMeters,
      'slot': slot,
      'day': day,
      'live': live,
      'free': free,
      'changed': changedMode,
      'detour': detour,
      'pause': extraStop,
      'interrupted': partial || interrupted,
      'arrived': !partial && arrived,
      'recovered': partial,
      'legacy': legacy,
      'traffic': traffic?.index ?? -1,
      'source': trafficSource?.name,
      'baseline': baseline,
      'motion': motion._encode(),
      'stats': stats._encode(),
    };
    return {
      'report': jsonEncode(result),
      if (!partial && sample) 'sample': jsonEncode(_summary),
    };
  }
}

TripReport _legacyTrip(_Journey j) {
  // Old rows only have a civil date and a two-hour window. Never display
  // a reconstructed minute as an actual time of departure.
  final civil = DateTime.fromMillisecondsSinceEpoch(
    j.day * Duration.millisecondsPerDay,
    isUtc: true,
  );
  final start = DateTime(civil.year, civil.month, civil.day, (j.slot % 12) * 2);
  return TripReport._(
      start,
      j.live,
      null,
      j.baseline,
      null,
      null,
      true,
      false,
      false,
    )
    ..routeKey = j.route
    .._dayAtStart = j.day
    .._slotAtStart = j.slot
    .._automatic = _loadAt(j.traffic)
    .._source = TrafficSource.legacy
    ..departure = start
    ..ended = start.add(Duration(seconds: j.elapsed))
    ..arrived = true
    ..legacy = true;
}

TripReport _restoreTrip(int id, String json) {
  final m = jsonDecode(json) as Map<String, dynamic>;
  final start = DateTime.fromMillisecondsSinceEpoch(
    m['start'] as int,
    isUtc: true,
  );
  final source = m['source'] as String?;
  return TripReport._(
      start,
      m['live'] as bool,
      null,
      (m['baseline'] as num?)?.toDouble(),
      null,
      null,
      true,
      false,
      m['free'] as bool,
    )
    ..id = id
    ..departure = start
    ..ended = DateTime.fromMillisecondsSinceEpoch(m['end'] as int, isUtc: true)
    ..routeKey = m['route'] as String?
    ..title = m['title'] as String?
    ..plannedMeters = (m['meters'] as num?)?.toDouble()
    .._dayAtStart = m['day'] as int
    .._slotAtStart = m['slot'] as int
    ..changedMode = m['changed'] as bool
    ..detour = m['detour'] as bool
    ..extraStop = m['pause'] as bool
    ..interrupted = m['interrupted'] as bool
    ..arrived = m['arrived'] as bool
    ..recovered = m['recovered'] as bool
    ..legacy = m['legacy'] as bool
    .._automatic = _loadAt(m['traffic'] as int)
    .._source = source == null ? null : TrafficSource.values.byName(source)
    ..motion = TripMotion._read(m['motion'] as Map<String, dynamic>)
    .._stats = ForecastStats._read(m['stats'] as Map<String, dynamic>);
}

/// Android stores one row per trip. Only compact timing samples are indexed
/// at startup. The visible list reads report pages using a stable id cursor.
class _TripJournal {
  _TripJournal(this.owner, this.channel);
  final TripReports owner;
  final MethodChannel? channel;
  static const _legacy = 'tripComparisons.v1';
  static const _fallback = 'tripJournal.v2';
  final _local = SplayTreeMap<int, String>();
  String? _pending;
  bool enabled = true, opened = false;
  int count = 0, _sequence = 0;

  Future<void> open() async {
    final native = channel;
    final cache = native == null ? await owner._read(_fallback) : null;
    final old = cache == null ? await owner._read(_legacy) : null;
    final rows = <Map<String, String>>[];
    if (old != null) {
      final data = jsonDecode(old);
      if (data case {'enabled': bool selected, 'rows': List values}) {
        enabled = selected;
        for (final row in values) {
          final j = _sampleFrom(0, row);
          if (j != null) rows.add(_legacyTrip(j)._row());
        }
      } else {
        throw const FormatException('Ungültige Einstellungen');
      }
    }
    if (native != null) {
      final info = await native.invokeMapMethod<String, dynamic>('open', {
        'enabled': enabled,
        'rows': rows,
      });
      enabled = info!['enabled'] as bool;
      count = info['count'] as int;
      opened = true;
      if (old != null &&
          !await owner._write(
            _legacy,
            jsonEncode({'enabled': enabled, 'rows': const []}),
          )) {
        owner._failed = true;
      }
      int after = 0;
      while (!owner._cleared && !owner._disposed) {
        final page = (await native.invokeListMethod<List>('samples', after))!;
        if (page.isEmpty) break;
        for (final row in page) {
          final id = row.first as int;
          if (id <= after) throw const FormatException('Ungültige Reihenfolge');
          after = id;
          final j = _sampleFrom(id, jsonDecode(row.last as String));
          if (j != null) owner._index(j);
        }
      }
    } else {
      if (cache != null) {
        final map = jsonDecode(cache) as Map<String, dynamic>;
        enabled = map['enabled'] as bool;
        for (final pair in map['rows'] as List) {
          _sequence = pair[0] as int;
          _local[_sequence] = pair[1] as String;
        }
        if (enabled && map['pending'] != null) {
          _local[++_sequence] = map['pending'] as String;
          await _persist();
        }
      } else if (old != null) {
        for (final row in rows) {
          _local[++_sequence] = row['report']!;
        }
        await _persist();
        if (!await owner._write(
          _legacy,
          jsonEncode({'enabled': enabled, 'rows': const []}),
        )) {
          owner._failed = true;
        }
      }
      count = _local.length;
      for (final item in _local.entries) {
        final trip = _restoreTrip(item.key, item.value);
        if (trip.sample) owner._index(_sampleFrom(item.key, trip._summary)!);
      }
      opened = true;
    }
  }

  /// In-process backend for Dart tests and platforms without an Android engine.
  Future<void> _persist() async {
    if (!await owner._write(
      _fallback,
      jsonEncode({
        'enabled': enabled,
        'rows': [
          for (final row in _local.entries) [row.key, row.value],
        ],
        'pending': _pending,
      }),
    )) {
      throw StateError('Speichern fehlgeschlagen');
    }
  }

  Future<void> _command(String name, [Object? data]) async {
    if (!opened) throw StateError('Fahrten nicht verfügbar');
    if (channel == null) return _persist();
    if (await channel!.invokeMethod<bool>(name, data) != true) {
      throw StateError('Fahrt nicht gespeichert');
    }
  }

  Future<void> select(bool value) async {
    if (!value) _pending = null;
    final previous = enabled;
    enabled = value;
    try {
      await _command('enabled', value);
    } catch (_) {
      enabled = previous;
      rethrow;
    }
  }

  Future<void> checkpoint(String data) async {
    if (!enabled) return;
    final before = _pending;
    if (channel == null) _pending = data;
    try {
      await _command('checkpoint', data);
    } catch (_) {
      _pending = before;
      rethrow;
    }
  }

  Future<void> discard(String pending) async {
    final before = _pending;
    if (before == pending) _pending = null;
    try {
      await _command('discard', pending);
    } catch (_) {
      _pending = before;
      rethrow;
    }
  }

  Future<int> append(TripReport trip) async {
    if (!opened || !enabled) throw StateError('Speichern nicht aktiv');
    final row = trip._row();
    final int id;
    if (channel != null) {
      id = (await channel!.invokeMethod<int>('append', row))!;
    } else {
      final before = _pending;
      _pending = null;
      id = ++_sequence;
      _local[id] = row['report']!;
      try {
        await _persist();
      } catch (_) {
        _local.remove(id);
        _pending = before;
        rethrow;
      }
    }
    count++;
    return id;
  }

  Future<List<TripReport>> page(int? before) async {
    if (!opened) throw StateError('Fahrten nicht verfügbar');
    if (channel != null) {
      final data = (await channel!.invokeListMethod<List>('page', before))!;
      return [
        for (final pair in data)
          _restoreTrip(pair[0] as int, pair[1] as String),
      ];
    }
    final result = <TripReport>[];
    int? key = before == null ? _local.lastKey() : _local.lastKeyBefore(before);
    while (key != null && result.length < 40) {
      result.add(_restoreTrip(key, _local[key]!));
      key = _local.lastKeyBefore(key);
    }
    return result;
  }

  Future<void> rename(TripReport trip, String? title) async {
    final id = trip.id!;
    final data = jsonDecode(trip._row()['report']!) as Map<String, dynamic>;
    data['title'] = title;
    final report = jsonEncode(data);
    final before = _local[id];
    if (before != null) _local[id] = report;
    try {
      await _command('rename', {'id': id, 'report': report});
    } catch (_) {
      if (before != null) _local[id] = before;
      rethrow;
    }
  }

  Future<void> remove(int id) async {
    final before = _local.remove(id);
    try {
      await _command('remove', id);
    } catch (_) {
      if (before != null) _local[id] = before;
      rethrow;
    }
    count--;
  }

  Future<void> clear() async {
    _local.clear();
    _pending = null;
    await _command('clear');
    count = 0;
  }
}
