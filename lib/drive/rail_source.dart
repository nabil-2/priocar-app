import 'dart:typed_data';

import 'catalog_data.dart' show CatalogData;
import 'regional_trains.dart';
import 'roadwork_time.dart';

/// Both the crossing and the connections index use exactly the same static
/// ZIP. This interface deliberately has no entry point for realtime data.
class RailStore {
  const RailStore();

  Future<Uint8List?> read() => CatalogData.read('rail');
  Future<DateTime?> checked() => CatalogData.checked('rail');
}

typedef RailDecode<T> = Future<(T, DateTime?)> Function(Uint8List, DateTime);

class RailPlan<T> {
  const RailPlan(this.data, this.edition, this.checked, {required this.local});
  final T data;
  final DateTime? edition, checked;
  final bool local;

  bool stale(DateTime now) {
    final check = checked, day = edition;
    final here = hamburgClock(now);
    final today = DateTime.utc(here.year, here.month, here.day);
    return check == null ||
        now.isBefore(check) ||
        now.difference(check) >= const Duration(days: 1) ||
        day == null ||
        today.difference(day).inDays > 1 ||
        today.isBefore(day);
  }

  String label(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    String date(DateTime t) => '${two(t.day)}.${two(t.month)}.${t.year}';
    final last = checked == null ? null : hamburgClock(checked!);
    return [
      local ? 'Offline-Fahrplan' : 'Online-Fahrplan',
      if (edition != null) 'Ausgabe ${date(edition!)}',
      if (last == null)
        'Prüfzeit unbekannt'
      else if (checked!.isAfter(now))
        'Prüfzeit liegt in der Zukunft'
      else
        'geprüft ${date(last)} ${two(last.hour)}:${two(last.minute)} Uhr',
      if (stale(now)) 'Stand veraltet oder ungeklärt',
    ].join(' · ');
  }
}

/// Try a checked local issue first. A stale copy can still supply an explicit
/// timetable when offline or after a network error, but not a missing day.
/// A manual online query also works without any downloaded package.
Future<RailPlan<T>> loadRailPlan<T>({
  required DateTime now,
  required bool Function() online,
  required Future<Uint8List> Function() download,
  required RailDecode<T> decode,
  RailStore store = const RailStore(),
  RailPlan<T>? recent,
}) async {
  Future<RailPlan<T>> parse(
    Uint8List bytes,
    DateTime? checked,
    bool local,
  ) async {
    if (bytes.isEmpty || bytes.length > 16 << 20) {
      throw const FormatException('GTFS size');
    }
    final (data, day) = await decode(bytes, now);
    return RailPlan(data, day, checked, local: local);
  }

  RailPlan<T>? fallback;
  var missingDay = false, unreadable = false;
  try {
    // Read the check time on both sides. A swap must not attach a newer
    // timestamp to bytes from a previous successful download.
    final before = await store.checked();
    final bytes = await store.read();
    if (bytes != null) {
      final after = await store.checked();
      final plan = await parse(bytes, before == after ? before : null, true);
      if (!plan.stale(now) || !online()) return plan;
      fallback = plan;
    }
  } on RailDayMissing {
    missingDay = true;
  } catch (_) {
    unreadable = true;
  }

  if (online()) {
    // Never use an in-memory online result to simulate an offline package.
    final checked = recent?.checked;
    if (recent != null &&
        !recent.local &&
        checked != null &&
        !now.isBefore(checked) &&
        now.difference(checked) < const Duration(hours: 4) &&
        railDay(now) == railDay(checked)) {
      return recent;
    }
    try {
      final bytes = await download();
      if (online()) {
        final plan = await parse(bytes, now, false);
        if (online()) return plan;
      }
    } on RailDayMissing {
      missingDay = true;
    } catch (_) {
      if (fallback == null && !missingDay) {
        throw const FormatException(
          'Regionalfahrplan konnte nicht geladen werden.',
        );
      }
    }
  }
  if (fallback != null) return fallback;
  if (missingDay) throw const RailDayMissing();
  throw FormatException(
    unreadable
        ? 'Offline-Fahrplan nicht lesbar. Paket erneut laden.'
        : 'Kein Offline-Fahrplan gespeichert.',
  );
}
