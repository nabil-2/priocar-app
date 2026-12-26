import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'drive.dart';

typedef CarFacts = ({String make, String model, int? year});
const noFacts = (make: '', model: '', year: null);
CarFacts carFacts(Map input) {
  String field(String key) {
    final v = input[key];
    return v is String &&
            v.length <= 60 &&
            !RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]').hasMatch(v)
        ? v.trim()
        : '';
  }

  final year = input['year'];
  return (
    make: field('make'),
    model: field('model'),
    year: year is int && year >= 1886 && year <= DateTime.now().year + 2
        ? year
        : null,
  );
}

String _canonical(String s) =>
    s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

enum CarPower {
  electric('Elektro'),
  petrol('Benzin'),
  diesel('Diesel'),
  hybrid('Hybrid'),
  other('Sonstiger');

  const CarPower(this.label);
  final String label;
}

class CarProfile {
  const CarProfile({
    required this.alias,
    required this.facts,
    required this.height,
    required this.power,
    required this.reserve,
    required this.slow,
    required this.fast,
    required this.plug,
    required this.body,
  });
  final String alias, plug;
  final CarFacts facts;
  final CarPower power;
  final Vehicle body;
  final double height, reserve, slow, fast;
  String get unit => power == CarPower.electric ? 'kWh' : 'l';
  double typical(double kmh) =>
      slow + (fast - slow) * ((kmh - 50) / 70).clamp(0, 1);
  bool get valid =>
      alias.isNotEmpty &&
      alias.length <= 40 &&
      plug.length <= 60 &&
      height >= 1 &&
      height <= 6 &&
      reserve >= 0 &&
      reserve <= 2000 &&
      slow > 0 &&
      slow <= 500 &&
      fast > 0 &&
      fast <= 500;
  Map<String, Object?> get json => {
    'alias': alias,
    'plug': plug,
    'make': facts.make,
    'model': facts.model,
    'year': facts.year,
    'height': height,
    'power': power.name,
    'reserve': reserve,
    'slow': slow,
    'fast': fast,
    'body': body.name,
  };
  static CarProfile? parse(Object? raw) {
    if (raw case {
      'alias': final String alias,
      'plug': final String plug,
      'power': final String power,
      'body': final String body,
      'height': final num h,
      'reserve': final num r,
      'slow': final num s,
      'fast': final num f,
    }) {
      final kind = CarPower.values.where((e) => e.name == power).firstOrNull;
      final model = Vehicle.values.where((e) => e.name == body).firstOrNull;
      if (kind == null || model == null) return null;
      final item = CarProfile(
        alias: alias.trim(),
        facts: carFacts(raw as Map),
        height: h.toDouble(),
        power: kind,
        reserve: r.toDouble(),
        slow: s.toDouble(),
        fast: f.toDouble(),
        plug: plug,
        body: model,
      );
      return item.valid ? item : null;
    }
    return null;
  }
}

/// Missing observations cannot increase the score. Manufacturer and model
/// are a single family of evidence. A contradictory field rules it out.
int matchCar(CarFacts source, CarFacts saved) {
  bool differs(String a, String b) =>
      a.isNotEmpty && b.isNotEmpty && _canonical(a) != _canonical(b);
  if (differs(source.make, saved.make) ||
      differs(source.model, saved.model) ||
      source.year != null && saved.year != null && source.year != saved.year) {
    return -1;
  }
  final model = source.model.isNotEmpty && saved.model.isNotEmpty;
  final make = source.make.isNotEmpty && saved.make.isNotEmpty;
  final year = source.year != null && saved.year != null;
  return (model
          ? make
                ? 4
                : 3
          : make
          ? 1
          : 0) +
      (year ? 1 : 0);
}

List<CarProfile> profileMatches(CarFacts source, List<CarProfile> all) {
  final max = all.fold(0, (best, p) {
    final s = matchCar(source, p.facts);
    return best > s ? best : s;
  });
  return max == 0
      ? []
      : all.where((p) => matchCar(source, p.facts) == max).toList();
}

class ProfileBook {
  ProfileBook(this.cars, this.active);
  final List<CarProfile> cars;
  final String? active;
  CarProfile? get chosen => cars.where((p) => p.alias == active).singleOrNull;
  static const key = 'drive.car.profiles.v1';
  static Future<ProfileBook> load() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.get(key);
    if (data is String && data.length <= 64000) {
      try {
        if (jsonDecode(data) case {
          'cars': final List rows,
          'active': final Object? id,
        }) {
          final unique = <String, CarProfile>{};
          for (final item
              in rows.take(24).map(CarProfile.parse).whereType<CarProfile>()) {
            unique[_canonical(item.alias)] = item;
          }
          return ProfileBook(unique.values.toList(), id is String ? id : null);
        }
      } on FormatException {
        return ProfileBook([], null);
      }
    }
    return ProfileBook([], null);
  }

  Future<bool> save() async {
    if (cars.length > 24 ||
        cars.any((p) => !p.valid) ||
        cars.map((p) => _canonical(p.alias)).toSet().length != cars.length) {
      return false;
    }
    final prefs = await SharedPreferences.getInstance();
    if (cars.isEmpty) return prefs.remove(key);
    return prefs.setString(
      key,
      jsonEncode({
        'active': chosen?.alias,
        'cars': cars.map((p) => p.json).toList(),
      }),
    );
  }
}
