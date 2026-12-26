import 'dart:math' as math;
import 'package:latlong2/latlong.dart' show LatLng, DistanceHaversine;
import 'package:flutter/services.dart';

class ParkingSensors {
  static const _sensor = MethodChannel('priocar/parking_sensors');
  Future<bool> start() async {
    try {
      return await _sensor.invokeMethod<bool>('start') == true;
    } catch (_) {
      return false;
    }
  }

  Future<Map?> read() async {
    try {
      return await _sensor.invokeMapMethod('read');
    } catch (_) {
      return null;
    }
  }

  Future<void> stop() async {
    try {
      await _sensor.invokeMethod<void>('stop');
    } catch (_) {}
  }
}

typedef ParkingDirection = ({int meters, int degrees});
ParkingDirection parkingDirection(LatLng here, LatLng target) {
  final delta = (target.longitude - here.longitude) * math.pi / 180;
  final a = here.latitudeInRad, b = target.latitudeInRad;
  final x =
      math.cos(a) * math.sin(b) - math.sin(a) * math.cos(b) * math.cos(delta);
  final y = math.sin(delta) * math.cos(b);
  return (
    meters: const DistanceHaversine(roundResult: false)(here, target).round(),
    degrees: (math.atan2(y, x) * 180 / math.pi).round() % 360,
  );
}

List<double> deckHeights(String input) {
  final text = input.trim();
  if (text.isEmpty) return const [];
  final values = text
      .split(RegExp(r'\s+'))
      .map((s) => double.tryParse(s.replaceAll(',', '.')) ?? double.nan)
      .toList();
  if (values.length > 20 ||
      values.any((x) => !x.isFinite || x < 1.2 || x > 6)) {
    throw const FormatException('1 bis 20 Höhen zwischen 1,2 und 6 m angeben.');
  }
  return values;
}

/// Relative levels along one direction from the entrance. The unknown
/// pressure offset is treated as an extra uncertainty in the height.
class DeckSurvey {
  DeckSurvey(this.heights);
  final List<double> heights;
  int _last = 0, _zero = 0, _flat = 0;
  double _pressure = 0,
      _pitch = 0,
      _end = 0,
      _yaw = 0,
      _rise = 0,
      _distance = 0,
      _turn = 0;
  bool _broken = false, _moved = false;
  int _ramps = 0;
  bool get baseline => _zero == 5;
  bool get finished => _broken || _flat >= 6 || _last >= 180000;
  double get meters => _distance;
  double get turn => _turn;
  double? get height =>
      baseline && _end > 0 ? 8434 * math.log(_pressure / _end) : null;

  void sample(Map row, double? kmh) {
    if (finished) return;
    final ms = row['ms'],
        p = row['pressure'],
        angle = row['pitch'],
        yaw = row['yaw'];
    if (ms is! int ||
        ms <= _last ||
        ms > 180000 ||
        (_last > 0 && ms - _last > 2200) ||
        p is! num ||
        !(p >= 700 && p <= 1100) ||
        angle is! num ||
        !(angle.abs() < 40) ||
        yaw is! num ||
        !yaw.isFinite ||
        yaw < 0 ||
        kmh == null ||
        !(kmh >= 0 && kmh <= 28)) {
      _broken = true;
      return;
    }
    final seconds = (ms - _last) / 1000;
    _last = ms;
    if (!baseline) {
      if (kmh > 1 ||
          _zero != 0 &&
              ((p - _pressure).abs() > .08 || (angle - _pitch).abs() > 1.5)) {
        _broken = true;
        return;
      }
      _zero++;
      _pressure += (p - _pressure) / _zero;
      _pitch += (angle - _pitch) / _zero;
      _end = _pressure;
      _yaw = yaw.toDouble();
      return;
    }
    if ((p - _end).abs() > .45 || yaw < _yaw || yaw - _yaw > 85 * seconds) {
      _broken = true;
      return;
    }
    _end += .45 * (p - _end);
    final lean = angle - _pitch;
    if (kmh >= 3) {
      final length = kmh / 3.6 * seconds;
      _moved = true;
      _flat = 0;
      _distance += length;
      _turn += yaw - _yaw;
      if (lean.abs() >= 2.5 && lean.abs() <= 18) {
        _rise += length * math.sin(lean * math.pi / 180);
        _ramps++;
      } else if (lean.abs() > 18) {
        _broken = true;
      }
    } else if (_moved && kmh <= 1) {
      _flat++;
    } else {
      _flat = 0;
    }
    _yaw = yaw.toDouble();
  }

  List<int> get possible {
    final h = height;
    if (_broken ||
        h == null ||
        _flat < 4 ||
        _ramps < 3 ||
        _distance < 8 ||
        _turn < 15 ||
        heights.isEmpty ||
        h.abs() < 1 ||
        _rise * h <= 0 ||
        (_rise - h).abs() > math.max(.9, .35 * h.abs())) {
      return [];
    }
    final sigma = math.sqrt(.45 * .45 + math.pow(.3 + _last / 240000, 2));
    final levels = <({double score, int level})>[];
    double total = 0;
    for (var i = 1; i <= (heights.length == 1 ? 20 : heights.length); i++) {
      total += heights.length == 1 ? heights.first : heights[i - 1];
      final delta = (total - h.abs()).abs();
      if (delta > 2 * sigma) continue;
      final motion = (total - _rise.abs()).abs();
      final score = math.exp(
        -.5 * math.pow(delta / sigma, 2) -
            .5 * math.pow(motion / math.max(.9, _rise.abs() * .35), 2),
      );
      levels.add((score: score, level: h < 0 ? -i : i));
    }
    levels.sort((a, b) => b.score.compareTo(a.score));
    if (levels.isEmpty || levels.first.score < .2) return [];
    return levels
        .where((v) => v.score >= levels.first.score * .2)
        .take(2)
        .map((v) => v.level)
        .toList();
  }

  String get result {
    final levels = possible;
    if (levels.isEmpty) {
      return 'Keine belastbare Ebene. Beschilderung und Notiz verwenden.';
    }
    return 'Möglich ab Einfahrt · ${levels.map((n) => n > 0 ? '+$n' : '$n').join(' oder ')} Ebenen. Beschilderung prüfen.';
  }
}
