import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class SurfaceLoad {
  const SurfaceLoad({
    this.p95,
    this.peak,
    this.zoom = 0,
    this.night = false,
    this.satellite = false,
  });
  final double? p95, peak;
  final double zoom;
  final bool night, satellite;
  factory SurfaceLoad.read(Object? raw) {
    if (raw is! Map || raw['times'] is! List) return const SurfaceLoad();
    final times =
        (raw['times'] as List)
            .take(256)
            .whereType<double>()
            .where((ms) => ms.isFinite && ms > 0)
            .toList()
          ..sort();
    final peak = raw['peak'];
    final zoom = raw['zoom'];
    return SurfaceLoad(
      p95: times.length < 20 ? null : times[(times.length * 95 - 1) ~/ 100],
      peak: peak is double && peak.isFinite && peak > 0
          ? peak
          : times.lastOrNull,
      night: raw['night'] == true,
      satellite: raw['satellite'] == true,
      zoom: zoom is double && zoom.isFinite ? zoom : 0,
    );
  }
}

/// Allocation concerns additional refreshes only. Even at mask zero every
/// layer remains active at its base cadence with its original assets.
int decorationMask(SurfaceLoad s, int level) {
  if (level == 0) return 7;
  final work = level == 1 ? 4 : 2;
  final ram = level == 1 ? 4 : 2;
  // Scores reflect whether a layer can be seen at the last camera zoom.
  // Bits must agree with ThermalProbe.GLOW, ROOFS and FLAGS.
  final groups = [
    (work: 2, ram: 1, benefit: s.night && s.zoom >= 15.5 ? 6 : 0),
    (work: 3, ram: 3, benefit: s.satellite && s.zoom >= 15 ? 4 : 0),
    (work: 1, ram: 1, benefit: s.zoom >= 13 ? 2 : 0),
  ];
  int mask = 0, best = 0;
  for (var option = 1; option < 8; option++) {
    int c = 0, m = 0, u = 0;
    for (final (i, group) in groups.indexed) {
      if ((option & (1 << i)) == 0) continue;
      c += group.work;
      m += group.ram;
      u += group.benefit;
    }
    if (c <= work && m <= ram && u > best) {
      best = u;
      mask = option;
    }
  }
  return mask;
}

class HeatReading {
  const HeatReading({
    this.phone = const SurfaceLoad(),
    this.car = const SurfaceLoad(),
    this.status,
    this.used,
    this.available,
    this.charging,
    this.low,
    this.microamps,
  });
  final SurfaceLoad phone, car;
  final int? status, available, microamps;
  final double? used;
  final bool? charging, low;
  factory HeatReading.read(Map data) {
    final status = data['status'], used = data['used'];
    return HeatReading(
      phone: SurfaceLoad.read(data['phone']),
      car: SurfaceLoad.read(data['car']),
      status: status is int && status >= 0 && status <= 6 ? status : null,
      used: used is double && used.isFinite && used > 0 ? used : null,
      available: data['available'] as int?,
      microamps: data['microamps'] as int?,
      low: data['low'] as bool?,
      charging: data['charging'] as bool?,
    );
  }
}

class DisplayBudget {
  int _level = 0, _slow = 0;
  bool _thermalSeen = false;
  Duration? _cool, _last;
  int get level => _level;
  void pause() {
    _cool = _last = null;
    _slow = 0;
  }

  void observe(HeatReading reading, Duration at) {
    if (_last != null &&
        (at <= _last! || at - _last! > const Duration(seconds: 26))) {
      pause();
    }
    _last = at;
    final status = reading.status ?? 0, used = reading.used ?? 0;
    _thermalSeen =
        _thermalSeen || reading.status != null || reading.used != null;
    final p95 = [reading.phone.p95, reading.car.p95].whereType<double>();
    final high = status >= 3 || used >= .98 || reading.low == true;
    final slow = p95.any((v) => v >= 32);
    final warm = status >= 2 || used >= .82;
    _slow = slow || warm ? _slow + 1 : 0;
    final demand = high || _slow >= 4 && p95.any((v) => v >= 50)
        ? 2
        : _slow >= 2
        ? 1
        : 0;
    if (demand >= _level) {
      _level = demand;
      _cool = null;
      return;
    }
    // Missing thermal readings and idle surfaces cannot demonstrate recovery.
    if (warm ||
        slow ||
        status > 1 ||
        used >= .7 ||
        p95.isEmpty ||
        p95.any((v) => v >= 25) ||
        reading.low != false ||
        (_thermalSeen && reading.status == null && reading.used == null)) {
      _cool = null;
      return;
    }
    _cool ??= at;
    if (at - _cool! >= const Duration(minutes: 1)) {
      _level--;
      _cool = null;
    }
  }
}

class ThermalBudget extends ChangeNotifier {
  static const _channel = MethodChannel('priocar/thermal');
  final _control = DisplayBudget();
  final _time = Stopwatch()..start();
  Timer? _timer;
  bool _busy = false, _closed = false;
  int _epoch = 0;
  HeatReading? _reading;
  HeatReading? get reading => _reading;
  int get level => _control.level;

  void activate(bool value) {
    if (_closed || value == (_timer != null)) return;
    _epoch++;
    _control.pause();
    _timer?.cancel();
    _timer = null;
    if (!value) return;
    _timer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(_poll()),
    );
    unawaited(_poll());
  }

  Future<void> _poll() async {
    if (_busy || _closed) return;
    _busy = true;
    final epoch = _epoch;
    try {
      final start = _time.elapsed;
      final raw = await _channel.invokeMapMethod('read');
      if (epoch != _epoch || _closed || raw == null) return;
      if (_time.elapsed - start >= const Duration(seconds: 3)) {
        _control.pause();
        _reading = null;
        notifyListeners();
        return;
      }
      final data = HeatReading.read(raw);
      _control.observe(data, _time.elapsed);
      _reading = data;
      notifyListeners();
      if (epoch != _epoch || _closed) return;
      await _channel.invokeMethod<void>('apply', {
        'level': level,
        'phone': decorationMask(data.phone, level),
        'car': decorationMask(data.car, level),
      });
    } on MissingPluginException {
      if (!_closed && epoch == _epoch) activate(false);
    } catch (_) {
      if (!_closed && epoch == _epoch) {
        _reading = null;
        _control.pause();
        notifyListeners();
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    activate(false);
    _closed = true;
    super.dispose();
  }
}
