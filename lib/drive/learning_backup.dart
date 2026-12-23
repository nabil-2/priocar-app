part of 'reports.dart';

// Read the complete durable history. SignalLearning._rows is intentionally
// only the short window used at prediction time.
Stream<List<List<Object?>>> _readPages(MethodChannel database) async* {
  var cursor = 0;
  while (true) {
    final page = await database.invokeListMethod<List>('page', cursor);
    if (page == null) throw StateError('Missing learning samples');
    if (page.isEmpty) return;
    final rows = <List<Object?>>[];
    for (final row in page) {
      final id = row.first as int;
      if (id <= cursor) throw StateError('Invalid learning cursor');
      cursor = id;
      rows.add(List<Object?>.of(row.skip(1)));
    }
    yield rows;
  }
}

const _backupType = 'priocar.learning';
const _backupVersion = 1;
const _fileChannel = MethodChannel('priocar/learning-files');
const _fileLimit = 16 * 1024 * 1024;

List<List<Object?>> _decodeBackup((String, int) input) {
  final (text, today) = input;
  if (text.length > _fileLimit || utf8.encode(text).length > _fileLimit) {
    throw const FormatException();
  }
  final data = jsonDecode(text);
  if (data is! Map ||
      data['format'] != _backupType ||
      data['version'] is! int ||
      data['version'] != _backupVersion ||
      data['rows'] is! List) {
    throw const FormatException();
  }
  final rows = <List<Object?>>[];
  for (final row in data['rows'] as List) {
    if (row is! List) throw const FormatException();
    final parsed = SignalLearning._parseRow(row, today);
    if (parsed == null) throw const FormatException();
    final (bucket, sample) = parsed;
    if (bucket.kind == _Kind.stop) {
      if (bucket.lead != 0 ||
          sample.value < 0 ||
          (sample.trial ?? 0) < 0 ||
          sample.cycle != null) {
        throw const FormatException();
      }
    } else if (bucket.kind != _Kind.distance && (sample.trial ?? 0).abs() > 6) {
      throw const FormatException();
    }
    rows.add(List<Object?>.of(row));
  }
  return rows;
}

extension _Backup on SignalLearning {
  Future<int?> _backup({required bool importing}) async {
    if (!_loaded || _backupBusy || _owner._disposed) {
      throw StateError('Learning unavailable');
    }
    _backupBusy = true;
    _notify();
    try {
      if (importing) {
        final file = await _fileChannel.invokeMethod<String>('read');
        if (file == null || _owner._disposed) return null;
        final input = (file, _today());
        final rows = file.length < 65536
            ? _decodeBackup(input)
            : await compute(_decodeBackup, input);
        if (_owner._disposed) return null;
        return await _mergeBackup(rows);
      }
      final snapshot = await _snapshot();
      if (_owner._disposed) return null;
      final written = await _fileChannel.invokeMethod<bool>(
        'write',
        snapshot.$1,
      );
      return written == true ? snapshot.$2 : null;
    } on PlatformException catch (error) {
      if (error.code == 'invalid_utf8') throw const FormatException();
      rethrow;
    } finally {
      _backupBusy = false;
      _notify();
    }
  }

  // Serialise database operations with inserts and deletions. The document
  // picker itself is outside the queue so that driving can continue meanwhile.
  Future<T> _ordered<T>(Future<T> Function() task) {
    final result = _owner._queue.then((_) {
      if (_owner._disposed || _failed || _pending.isNotEmpty) {
        throw StateError('Learning history unavailable');
      }
      return task();
    });
    _owner._queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<(String, int)> _snapshot() => _ordered(() async {
    final out = StringBuffer(
      '{"format":"$_backupType","version":$_backupVersion,"rows":[',
    );
    var count = 0;
    void append(List<List<Object?>> rows) {
      for (final row in rows) {
        if (count++ > 0) out.write(',');
        out.write(jsonEncode(row));
      }
      if (out.length > _fileLimit) throw PlatformException(code: 'too_large');
    }

    final db = _database;
    if (db == null) {
      append(_legacyRows);
    } else {
      await for (final page in _readPages(db)) {
        append(page);
      }
    }
    out.write(']}');
    return (out.toString(), count);
  });

  Future<int> _mergeBackup(List<List<Object?>> rows) => _ordered(() async {
    if (rows.isEmpty) return 0;
    // Build a fresh index privately. No partial totals are visible and no
    // stored settings, routes or location history are imported from a file.
    final db = _database;
    final rebuilt = SignalLearning._(_owner, db);
    final today = _today();
    final buffered = _duringMerge = <(_Bucket, _Sample)>[];
    try {
      final int added;
      if (db != null) {
        final inserted = await db.invokeMethod<int>('merge', rows);
        if (inserted == null) throw StateError('Missing merge count');
        added = inserted;
        // A previous merge may have committed before reading its pages
        // failed. Retrying the same file then inserts zero new rows.
        if (added == 0 && !_needsReload) return 0;
        _needsReload = true;
        await for (final page in _readPages(db)) {
          for (final row in page) {
            rebuilt._restore(row, today);
          }
        }
      } else {
        final unique = <(_Bucket, int), List<Object?>>{};
        for (final row in _legacyRows.followedBy(rows)) {
          final (key, sample) = SignalLearning._parseRow(row, today)!;
          unique.putIfAbsent((key, sample.day), () => row);
        }
        added = unique.length - _legacyRows.length;
        if (added == 0) return 0;
        final ordered = unique.entries.toList()
          ..sort((a, b) => a.key.$2.compareTo(b.key.$2));
        for (final entry in ordered) {
          rebuilt._restore(entry.value, today);
        }
        final saved = await _owner._write(
          SignalLearning._key,
          jsonEncode({'enabled': _on, 'rows': rebuilt._legacyRows}),
        );
        if (!saved) throw StateError('Could not save learning history');
      }
      _revision++;
      _visit = null;
      _rows
        ..clear()
        ..addAll(rebuilt._rows);
      _totals
        ..clear()
        ..addAll(rebuilt._totals);
      _legacyRows
        ..clear()
        ..addAll(rebuilt._legacyRows);
      _needsReload = false;
      return added;
    } finally {
      rebuilt.dispose();
      _duringMerge = null;
      for (final (key, sample) in buffered) {
        _record(key, sample);
      }
    }
  });
}
