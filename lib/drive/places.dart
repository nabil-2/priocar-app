import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;
import 'package:shared_preferences/shared_preferences.dart';

import 'route.dart';

part 'journey_memory.dart';

enum PlaceTag { normal, home, work }

enum CommuteMode { standard, maps, mapsWithTrip }

typedef Entrance = ({LatLng point, bool preferred});

/// Ignore projection noise when comparing a new selection with the address
/// or another pin. Keep exact identities for persisted records and history.
bool sameMapPoint(LatLng a, LatLng b) =>
    const DistanceHaversine(roundResult: false)(a, b) < 0.1;

bool validEntrance(Place original, LatLng point) =>
    point.latitude.abs() <= 90 &&
    point.longitude.abs() <= 180 &&
    point != const LatLng(0, 0) &&
    point != (original.addressPoint ?? original.point);

String _clean(String text, int limit) => String.fromCharCodes(
  text.replaceAll(RegExp(r'[\s\x00-\x1f\x7f]+'), ' ').trim().runes.take(limit),
);

String _fold(String value) => value
    .toLowerCase()
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp('[äàáâãå]'), 'a')
    .replaceAll(RegExp('[öòóôõ]'), 'o')
    .replaceAll(RegExp('[üùúû]'), 'u')
    .replaceAll(RegExp('[èéëê]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll('ç', 'c')
    .replaceAll('ñ', 'n')
    .replaceAll(RegExp(r'[\s,./:;_()–-]+'), ' ')
    .trim();

String _transliterated(String name) => _fold(
  name
      .toLowerCase()
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue'),
);

/// A saved address and the history of trips to that address are independent.
/// Clearing one must never delete the other.
@immutable
class PlaceEntry {
  const PlaceEntry._(
    this.original, {
    this.saved = false,
    this.label,
    this.tag = PlaceTag.normal,
    this.commute,
    this.entrance,
    this.visits = 0,
    this.lastUsed,
    double score = 0,
  }) : _score = score;

  final Place original;
  final String? label;
  final PlaceTag tag;
  final CommuteMode? commute;
  final Entrance? entrance;
  final bool saved;
  final int visits;
  final DateTime? lastUsed;
  final double _score;

  bool get frequent => visits >= 2;

  Place get place => Place(
    label ??
        switch (tag) {
          PlaceTag.home => 'Zuhause',
          PlaceTag.work => 'Arbeit',
          PlaceTag.normal => original.name,
        },
    original.point,
    originalName: original.name,
  );

  Place get atEntrance => entrance == null
      ? place
      : Place(
          place.name,
          entrance!.point,
          originalName: original.name,
          addressPoint: original.point,
        );

  Place get defaultTarget => entrance?.preferred == true ? atEntrance : place;

  String get _keywords => switch (tag) {
    PlaceTag.home => 'Zuhause zu Hause daheim home',
    PlaceTag.work => 'Arbeit Büro work',
    PlaceTag.normal => '',
  };

  // Rank exact names ahead of word prefixes and address fragments. Search
  // both common spellings, e.g. Müller, Mueller and Muller, in any word order.
  int _match(String query, List<String> words) {
    final title = _fold(place.name);
    final address = _fold(original.name);
    if (title == query || address == query) return 0;
    if (title.startsWith(query) || address.startsWith(query)) return 1;
    final p = original.point;
    final text = '${place.name} ${original.name} $_keywords';
    final haystack =
        ' ${_fold(text)} ${_transliterated(text)} ${_fold('${p.latitude} ${p.longitude}')}';
    if (words.every((word) => haystack.contains(' $word'))) return 2;
    return words.every(haystack.contains) ? 3 : -1;
  }

  // A visit made 30 days ago counts half as much as a visit today. No trip
  // log is needed: store the running weight at the last start, plus the count.
  double _weight(DateTime now) {
    if (lastUsed == null) return 0;
    final days =
        math.max(0, now.difference(lastUsed!).inSeconds) /
        Duration.secondsPerDay;
    return _score * math.pow(0.5, days / 30);
  }

  PlaceEntry _visit(DateTime now) => PlaceEntry._(
    original,
    saved: saved,
    label: label,
    tag: tag,
    commute: commute,
    entrance: entrance,
    visits: visits + 1,
    lastUsed: now,
    score: _weight(now) + 1,
  );

  PlaceEntry _bookmark({
    required bool save,
    String? name,
    PlaceTag kind = PlaceTag.normal,
    CommuteMode? mode,
    Entrance? arrival,
    bool clearEntrance = false,
  }) {
    final next = save && !clearEntrance ? arrival ?? entrance : null;
    final sameTarget =
        defaultTarget.point ==
        (next?.preferred == true ? next!.point : original.point);
    return PlaceEntry._(
      original,
      saved: save,
      label: name,
      tag: kind,
      entrance: next,
      // A provider confirmation belongs to this particular address and tag.
      commute: save && sameTarget && kind == tag && kind != PlaceTag.normal
          ? mode ?? commute
          : null,
      visits: visits,
      lastUsed: lastUsed,
      score: _score,
    );
  }

  PlaceEntry _withoutHistory() => PlaceEntry._(
    original,
    saved: saved,
    label: label,
    tag: tag,
    commute: commute,
    entrance: entrance,
  );

  Map<String, Object> _json() => {
    'name': original.name,
    'lat': original.point.latitude,
    'lon': original.point.longitude,
    if (saved) 'saved': true,
    if (commute != null) 'commute': commute!.name,
    if (entrance case final pin?)
      'entrance': {
        'lat': pin.point.latitude,
        'lon': pin.point.longitude,
        'preferred': pin.preferred,
      },
    if (label != null) 'label': label!,
    if (tag != PlaceTag.normal) 'tag': tag.name,
    if (lastUsed != null) ...{
      'count': visits,
      'time': lastUsed!.millisecondsSinceEpoch,
      'weight': _score,
    },
  };

  static PlaceEntry? _parse(Object? row) {
    if (row case {'name': String name, 'lat': num lat, 'lon': num lon}) {
      final original = Place(
        _clean(name, 512),
        LatLng(lat.toDouble(), lon.toDouble()),
      );
      if (!PlaceLibrary._valid(original)) return null;
      final saved = row['saved'] == true;
      final label = saved && row['label'] is String
          ? _clean(row['label'] as String, 100)
          : '';
      final tag = saved
          ? switch (row['tag']) {
              'home' => PlaceTag.home,
              'work' => PlaceTag.work,
              _ => PlaceTag.normal,
            }
          : PlaceTag.normal;
      Entrance? entrance;
      if (row['entrance'] case {
        'lat': num a,
        'lon': num b,
        'preferred': bool preferred,
      }) {
        final point = LatLng(a.toDouble(), b.toDouble());
        if (saved && validEntrance(original, point)) {
          entrance = (point: point, preferred: preferred);
        }
      }
      final mode =
          tag == PlaceTag.normal ||
              (row.containsKey('entrance') && entrance == null)
          ? null
          : CommuteMode.values
                .where((v) => v.name == row['commute'])
                .firstOrNull;
      final count = row['count'];
      final time = row['time'];
      final score = row['weight'];
      if (count is int &&
          count > 0 &&
          count < 0x7fffffff &&
          time is int &&
          time >= 0 &&
          time <= 8640000000000000) {
        return PlaceEntry._(
          original,
          saved: saved,
          label: label.isEmpty ? null : label,
          tag: tag,
          commute: mode,
          entrance: entrance,
          visits: count,
          lastUsed: DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
          score: score is num && score > 0 && score <= count
              ? score.toDouble()
              : count.toDouble(),
        );
      }
      if (saved) {
        return PlaceEntry._(
          original,
          saved: true,
          label: label.isEmpty ? null : label,
          tag: tag,
          commute: mode,
          entrance: entrance,
        );
      }
    }
    return null;
  }
}

/// One library per Drive, shared by the phone and Android Auto. Only explicit
/// saves and accepted destinations go here, never queries, origins or tracks.
class PlaceLibrary extends ChangeNotifier {
  PlaceLibrary({
    DateTime Function()? clock,
    Future<String?> Function()? read,
    Future<bool> Function(String)? write,
  }) : _clock = clock ?? DateTime.now,
       _write = write ?? _persist {
    ready = _load(read ?? _read);
    _tail = ready;
  }

  PlaceLibrary.memory({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _write = _inMemory {
    _loaded = true;
    ready = Future.value();
    _tail = ready;
  }

  static const _key = 'destinations.v1';
  static const _distance = DistanceHaversine(roundResult: false);
  final DateTime Function() _clock;
  final Future<bool> Function(String) _write;
  late final Future<void> ready;
  late Future<void> _tail;
  bool _disposed = false, _loaded = false, _failed = false;
  bool _enabled = true;
  _Journey _journey = const _Journey();
  List<PlaceEntry> _entries = const [];

  bool get historyEnabled => _enabled;
  Future<void> get pendingWrites => _tail;
  bool get loaded => _loaded;
  bool get failed => _failed;

  static Future<String?> _read() async =>
      (await SharedPreferences.getInstance()).getString(_key);
  static Future<bool> _persist(String json) async =>
      (await SharedPreferences.getInstance()).setString(_key, json);
  static Future<bool> _inMemory(String _) async => true;

  static bool _valid(Place p) =>
      p.name.trim().isNotEmpty &&
      p.point.latitude.abs() <= 90 &&
      p.point.longitude.abs() <= 180;

  static bool same(Place a, Place b) {
    final first = a.addressPoint ?? a.point;
    final second = b.addressPoint ?? b.point;
    return first == second || _distance(first, second) <= 8;
  }

  PlaceEntry? find(Place p) =>
      _entries.where((e) => same(e.original, p)).firstOrNull;

  String displayName(Place place) {
    final entry = find(place);
    return entry?.saved == true
        ? entry!.place.name
        : place.originalName ?? place.name;
  }

  PlaceEntry? tagged(PlaceTag tag) => tag == PlaceTag.normal
      ? null
      : _entries.where((e) => e.tag == tag).firstOrNull;

  List<PlaceEntry> get saved => _entries.where((e) => e.saved).toList();
  List<PlaceEntry> get recent => _entries.where((e) => e.visits != 0).toList();

  List<PlaceEntry> get frequent {
    final now = _clock().toUtc();
    final list = _entries.where((e) => e.frequent).toList();
    list.sort((a, b) {
      final rank = b._weight(now).compareTo(a._weight(now));
      if (rank != 0) return rank;
      return b.lastUsed!.compareTo(a.lastUsed!);
    });
    return list;
  }

  /// Phone shortcuts already show home and work. A recent visit has
  /// more weight, with the original list order breaking exact ties.
  ({List<PlaceEntry> saved, List<PlaceEntry> recent}) get searchHighlights {
    final now = _clock().toUtc();
    final ranked =
        [
          for (final (i, entry) in _entries.indexed)
            if (entry.saved && entry.tag == PlaceTag.normal)
              (entry: entry, weight: entry._weight(now), order: i),
        ]..sort((a, b) {
          final score = b.weight.compareTo(a.weight);
          return score != 0 ? score : a.order.compareTo(b.order);
        });
    final top = [for (final item in ranked.take(3)) item.entry];
    return (
      saved: top,
      recent: recent
          .where((e) => e.tag == PlaceTag.normal && !top.contains(e))
          .take(3)
          .toList(),
    );
  }

  List<PlaceEntry> suggestions(String query) {
    // Even on a five-row car screen, leave space for every category.
    final ranked = <PlaceEntry>{?tagged(PlaceTag.home), ?tagged(PlaceTag.work)};
    final lists = [frequent, recent, saved]
      ..forEach((list) => list.removeWhere(ranked.contains));
    final maxLength = lists.map((list) => list.length).reduce(math.max);
    for (var index = 0; index < maxLength; index++) {
      for (final list in lists) {
        if (index < list.length) ranked.add(list[index]);
      }
    }
    final needle = _fold(query);
    if (needle.isEmpty) return ranked.toList();
    final words = needle.split(' ');
    final groups = List.generate(4, (_) => <PlaceEntry>[]);
    for (final entry in ranked) {
      final rank = entry._match(needle, words);
      if (rank >= 0) groups[rank].add(entry);
    }
    return groups.expand((list) => list).toList();
  }

  Future<void> _load(Future<String?> Function() read) async {
    try {
      final json = await read();
      if (json != null) {
        final root = jsonDecode(json);
        if (root case {'enabled': bool enabled, 'items': List rows}) {
          final seen = <LatLng>{};
          final tags = <PlaceTag>{};
          final entries = <PlaceEntry>[];
          for (final row in rows) {
            var entry = PlaceEntry._parse(row);
            if (entry == null || !seen.add(entry.original.point)) continue;
            if (entry.tag != PlaceTag.normal && !tags.add(entry.tag)) {
              entry = entry._bookmark(save: true, name: entry.label);
            }
            entries.add(entry);
          }
          _enabled = enabled;
          if (enabled) {
            // Reject invalid timestamps on import. An old destination is
            // still useful, even if the driver has been away for months.
            final now = _clock();
            _journey = _Journey(
              unfinished: _JourneyPoint.parse(root['unfinished'], now),
              parking: _JourneyPoint.parse(root['parking'], now),
              label: DeckLabel.parse(root['deckLabel']),
            );
          }
          _entries = entries;
        } else {
          throw const FormatException();
        }
      }
      _loaded = true;
    } catch (_) {
      // Avoid overwriting a library we could not read with an empty list.
      _failed = true;
    }
    if (!_disposed) notifyListeners();
  }

  // Enqueue the mutation itself, not just a snapshot. A clear/delete requested
  // during a pending load or write must take effect after that operation.
  Future<bool> _edit(
    void Function(List<PlaceEntry>) change, {
    bool? enabled,
    bool visit = false,
    _Journey Function(_Journey)? journey,
  }) {
    if (_disposed) return Future.value(false);
    final result = _tail.then((_) async {
      if (!_loaded) return false;
      if (visit && !_enabled) return true;
      try {
        final next = _entries.toList();
        change(next);
        final state = enabled ?? _enabled;
        final nextJourney = state
            ? journey?.call(_journey) ?? _journey
            : const _Journey();
        final json = jsonEncode({
          if (nextJourney.unfinished case final goal?)
            'unfinished': goal.json(),
          if (nextJourney.parking case final park?) 'parking': park.json(),
          if (nextJourney.label case final label?) 'deckLabel': label.json(),
          'enabled': state,
          'items': next.map((e) => e._json()).toList(),
        });
        if (!await _write(json)) throw StateError('Write failed');
        _entries = next;
        _journey = nextJourney;
        _enabled = state;
        _failed = false;
      } catch (_) {
        _failed = true;
      }
      if (!_disposed) notifyListeners();
      return !_failed;
    });
    _tail = result.then<void>((_) {});
    return result;
  }

  Future<bool> save(
    Place place, {
    String? label,
    PlaceTag tag = PlaceTag.normal,
    Entrance? entrance,
    bool clearEntrance = false,
  }) {
    if (!_valid(place) ||
        entrance != null && !validEntrance(place, entrance.point)) {
      return Future.value(false);
    }
    final title = _clean(label ?? '', 100);
    return _edit((list) {
      final old = find(place);
      if (tag != PlaceTag.normal) {
        final previous = tagged(tag);
        if (previous != null && previous != old) {
          list[list.indexOf(previous)] = previous._bookmark(
            save: true,
            name: previous.label,
            clearEntrance: true,
          );
        }
      }
      final entry =
          old ??
          PlaceEntry._(
            Place(
              _clean(place.originalName ?? place.name, 512),
              place.addressPoint ?? place.point,
            ),
          );
      final next = entry._bookmark(
        save: true,
        name: title.isEmpty ? null : title,
        kind: tag,
        arrival: entrance,
        clearEntrance: clearEntrance,
      );
      if (old == null) {
        list.insert(0, next);
      } else {
        list[list.indexOf(old)] = next;
      }
    });
  }

  Future<bool> record(Place place) {
    if (!_valid(place)) return Future.value(false);
    final now = _clock().toUtc();
    return _edit((list) {
      final old = find(place);
      if (old != null) list.remove(old);
      final entry =
          old ??
          PlaceEntry._(
            Place(
              _clean(place.originalName ?? place.name, 512),
              place.addressPoint ?? place.point,
            ),
          );
      list.insert(0, entry._visit(now));
    }, visit: true);
  }

  Future<bool> configureCommute(PlaceEntry expected, CommuteMode mode) async {
    if (expected.tag == PlaceTag.normal) return false;
    var changed = false;
    final ok = await _edit((list) {
      final entry = tagged(expected.tag);
      if (entry == null ||
          entry.original.point != expected.original.point ||
          entry.defaultTarget.point != expected.defaultTarget.point) {
        return;
      }
      list[list.indexOf(entry)] = entry._bookmark(
        save: true,
        name: entry.label,
        kind: entry.tag,
        mode: mode,
      );
      changed = true;
    });
    return ok && changed;
  }

  Future<bool> unsave(Place place) => _edit((list) {
    final e = find(place);
    if (e == null) return;
    if (e.visits == 0) {
      list.remove(e);
    } else {
      list[list.indexOf(e)] = e._bookmark(save: false);
    }
  });

  Future<bool> forget(Place place) => _edit(
    (list) {
      final e = find(place);
      if (e == null) return;
      if (e.saved) {
        list[list.indexOf(e)] = e._withoutHistory();
      } else {
        list.remove(e);
      }
    },
    journey: (state) {
      final pending = state.unfinished;
      final removal = find(place);
      return pending != null &&
              [pending.goal, ...pending.via].any(
                (p) => same(place, p) || removal?.entrance?.point == p.point,
              )
          ? state.noRoute()
          : state;
    },
  );

  Future<bool> clearHistory() => _edit((list) {
    list.removeWhere((e) => !e.saved);
    for (var i = 0; i < list.length; i++) {
      list[i] = list[i]._withoutHistory();
    }
  }, journey: (_) => const _Journey());

  Future<bool> setHistoryEnabled(bool enabled) =>
      _edit((_) {}, enabled: enabled);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
