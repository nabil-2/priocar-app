/// Civil time in Hamburg, independent of the handset's current timezone.
/// The UTC DateTime returned by [berlinWall] carries clock fields only.
DateTime _lastSunday(int year, int month) {
  final end = DateTime.utc(year, month + 1, 0, 1);
  return end.subtract(Duration(days: end.weekday % 7));
}

DateTime berlinWall(DateTime instant) {
  final at = instant.toUtc();
  final summer =
      !at.isBefore(_lastSunday(at.year, 3)) &&
      at.isBefore(_lastSunday(at.year, 10));
  return at.add(Duration(hours: summer ? 2 : 1));
}

DateTime? berlinInstant(DateTime wall) {
  final options = [
    for (final h in [1, 2]) wall.toUtc().subtract(Duration(hours: h)),
  ];
  return options.where((o) => berlinWall(o) == wall).singleOrNull;
}

DateTime easterSunday(int year) {
  final a = year % 19,
      b = year ~/ 100,
      c = year % 100,
      d = b ~/ 4,
      e = b % 4,
      f = (b + 8) ~/ 25;
  final g = (b - f + 1) ~/ 3,
      h = (19 * a + b - d - g + 15) % 30,
      i = c ~/ 4,
      k = c % 4;
  final l = (32 + 2 * e + 2 * i - h - k) % 7, m = (a + 11 * h + 22 * l) ~/ 451;
  final n = h + l - 7 * m + 114;
  return DateTime.utc(year, n ~/ 31, n % 31 + 1);
}

bool hamburgHoliday(DateTime wall) {
  final date = DateTime.utc(wall.year, wall.month, wall.day);
  if (const {
    101,
    501,
    1003,
    1031,
    1225,
    1226,
  }.contains(date.month * 100 + date.day)) {
    return true;
  }
  return const {
    -2,
    1,
    39,
    50,
  }.contains(date.difference(easterSunday(date.year)).inDays);
}

String civilTime(DateTime instant) {
  final t = berlinWall(instant);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}. ${two(t.hour)}:${two(t.minute)}';
}

int? minuteClock(String value) {
  final m = RegExp(r'^(\d{1,2})[:.](\d\d)(?::00)?$').firstMatch(value.trim());
  if (m == null) return null;
  final h = int.parse(m[1]!), min = int.parse(m[2]!);
  if (h > 24 || min > 59 || h == 24 && min != 0) return null;
  return h * 60 + min;
}

class ParkingRate {
  const ParkingRate(
    this.blockMinutes,
    this.cents, {
    this.minimum = 0,
    this.maximum,
  });
  final int blockMinutes, cents, minimum;
  final int? maximum;
  int price(int minutes) {
    if (minutes <= 0) return 0;
    if (blockMinutes <= 0 ||
        cents < 0 ||
        minimum < 0 ||
        maximum != null && maximum! < minimum) {
      throw const FormatException('Tarif prüfen.');
    }
    final payable = ((minutes + blockMinutes - 1) ~/ blockMinutes) * cents;
    final actual = payable < minimum ? minimum : payable;
    return maximum != null && actual > maximum! ? maximum! : actual;
  }
}

/// Only the explicitly recognised short-stay block is computed. A daily
/// cap never spans two calendar days; special offers stay unparsed.
ParkingRate? parseParkingRate(String text) {
  final simple = text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (simple == 'keine gebühren') return const ParkingRate(1, 0);
  final match = RegExp(
    r'^pro (halbe )?stunde:\s*(\d{1,3}),(\d{2})\s*€(?: tagesmaximum:\s*(\d{1,3}),(\d{2})\s*€)?(?: dauerparken:\s*(?:ca\. )?\d{1,4},\d{2}\s*€ / monat)?$',
  ).firstMatch(simple);
  if (match == null) return null;
  int money(int i) => int.parse(match[i]!) * 100 + int.parse(match[i + 1]!);
  final price = money(2), maximum = match[4] == null ? null : money(4);
  if (price == 0 || maximum != null && maximum < price) return null;
  return ParkingRate(match[1] == null ? 60 : 30, price, maximum: maximum);
}

int? garageCost(String price, DateTime entry, int minutes) {
  final rate = parseParkingRate(price);
  if (rate == null || minutes <= 0) return null;
  final a = berlinWall(entry),
      b = berlinWall(
        entry
            .add(Duration(minutes: minutes))
            .subtract(const Duration(microseconds: 1)),
      );
  if (rate.cents != 0 &&
      (a.day != b.day || a.month != b.month || hamburgHoliday(a))) {
    return null;
  }
  return rate.price(minutes);
}

bool? garageOpen(String hours, DateTime when) {
  final value = hours.trim().toLowerCase();
  if (value == 'täglich 24 stunden') return true;
  final m = RegExp(
    r'^mo-(so|sa):? (\d\d?)(?::(\d\d))?-(\d\d?)(?::(\d\d))? uhr$',
  ).firstMatch(value);
  if (m == null) return null;
  final wall = berlinWall(when);
  if (hamburgHoliday(wall)) return null;
  final from = minuteClock('${m[2]}:${m[3] ?? '00'}'),
      until = minuteClock('${m[4]}:${m[5] ?? '00'}');
  if (from == null || until == null || from >= until) return null;
  if (m[1] == 'sa' && wall.weekday == DateTime.sunday) return false;
  final at = wall.hour * 60 + wall.minute;
  return at >= from && at < until;
}

DateTime? garageTime(String raw) {
  final match = RegExp(
    r'^(\d\d?)\.(\d\d?)\.(\d{4}), (\d\d?):(\d\d)$',
  ).firstMatch(raw);
  if (match == null) return null;
  final v = [
    for (final i in [3, 2, 1, 4, 5]) int.parse(match[i]!),
  ];
  final wall = DateTime.utc(v[0], v[1], v[2], v[3], v[4]);
  if (wall.month != v[1] ||
      wall.day != v[2] ||
      wall.hour != v[3] ||
      wall.minute != v[4]) {
    return null;
  }
  return berlinInstant(wall);
}
