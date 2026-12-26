part of 'reports.dart';

/// The stored figures contain no individual fixes, addresses or timestamps of
/// signal switches. The speed profile also accounts for time without a fix.
class TripMotion {
  TripMotion();
  final causes = StopLedger();
  final comfort = ComfortTotals();

  int fixes = 0, gaps = 0, stops = 0;
  double meters = 0, peak = 0, accuracySum = 0;
  int longestStopMs = 0;
  final milliseconds = List<int>.filled(5, 0);
  DateTime? _time;
  double _speed = 0;
  int _stopped = 0;

  int get observedMs => milliseconds.fold(0, (a, b) => a + b);
  int get stoppedMs => milliseconds.first;
  int get movingMs => observedMs - stoppedMs;
  double? get meanAccuracy => fixes == 0 ? null : accuracySum / fixes;
  double? get meanKmh => observedMs == 0 ? null : meters * 3600 / observedMs;
  double? get movingKmh => movingMs == 0 ? null : meters * 3600 / movingMs;

  void breakSeries() {
    _time = null;
    causes.reset();
    _stopped = 0;
  }

  /// Trapezoidal integration of GPS speed avoids counting position drift
  /// while stationary. Never extrapolate across a gap or count a fix twice.
  void _observe(
    DateTime time,
    double speed,
    double accuracy,
    StopEvidence evidence,
  ) {
    final prior = _time;
    if (prior != null && !time.isAfter(prior)) return;
    if (prior != null) {
      final ms = time.difference(prior).inMilliseconds;
      if (ms > 10000) {
        breakSeries();
        gaps++;
      } else {
        final mean = (_speed + speed) / 2;
        final bin = switch (mean) {
          < 2 => 0,
          < 15 => 1,
          < 30 => 2,
          < 50 => 3,
          _ => 4,
        };
        milliseconds[bin] += ms;
        causes.record(ms, mean, evidence);
        if (bin == 0) {
          if (_stopped < 3000 && _stopped + ms >= 3000) stops++;
          _stopped += ms;
          longestStopMs = math.max(longestStopMs, _stopped);
        } else {
          _stopped = 0;
          meters += mean * ms / 3600;
        }
      }
    }
    if (_time == null) causes.record(0, speed, evidence);
    _time = time;
    _speed = speed;
    peak = math.max(peak, speed);
    accuracySum += accuracy;
    fixes++;
  }

  Map<String, Object> _encode() => {
    'fixes': fixes,
    'gaps': gaps,
    'stops': stops,
    'meters': meters,
    'peak': peak,
    'accuracy': accuracySum,
    'longest': longestStopMs,
    'speeds': [...milliseconds],
    'causes': causes.encode(),
    if (comfort.attempted) 'comfort': comfort.encode(),
  };

  TripMotion._read(Map<String, dynamic> data) {
    fixes = data['fixes'] as int;
    gaps = data['gaps'] as int;
    stops = data['stops'] as int;
    meters = (data['meters'] as num).toDouble();
    peak = (data['peak'] as num).toDouble();
    accuracySum = (data['accuracy'] as num).toDouble();
    longestStopMs = data['longest'] as int;
    milliseconds.setAll(0, (data['speeds'] as List).cast<int>());
    causes.restore(data['causes'], stoppedMs, movingMs);
    comfort.restore(data['comfort']);
  }
}

/// One compact aggregate per signal phase. The most recent report can also
/// name the largest error while it is still in memory.
class ForecastStats {
  ForecastStats();
  final counts = <Phase, int>{}, hits = <Phase, int>{};
  double totalError = 0, worstError = 0;
  int missing = 0, noForecast = 0;
  int green = 0, outside = 0, unknown = 0;
  int get paired => counts.values.fold(0, (a, b) => a + b);
  int get correct => hits.values.fold(0, (a, b) => a + b);
  bool get available =>
      paired + missing + noForecast + green + outside + unknown > 0;

  ForecastStats._of(TripReport trip) {
    green = trip.greenHits;
    outside = trip.outsideGreen;
    unknown = trip.unknownArrival;
    for (final check in trip.checks) {
      if (check.actual == null) {
        missing++;
      } else if (check.error case final delta?) {
        final phase = check.target;
        counts[phase] = (counts[phase] ?? 0) + 1;
        if (delta.abs() <= 4) hits[phase] = (hits[phase] ?? 0) + 1;
        totalError += delta.abs();
        if (delta.abs() > worstError.abs()) worstError = delta;
      } else {
        noForecast++;
      }
    }
  }

  Map<String, Object> _encode() => {
    'counts': {for (final p in counts.keys) p.name: counts[p]},
    'hits': {for (final p in hits.keys) p.name: hits[p]},
    'errors': totalError,
    'worst': worstError,
    'missing': missing,
    'noForecast': noForecast,
    'green': green,
    'outside': outside,
    'unknown': unknown,
  };

  ForecastStats._read(Map<String, dynamic> data) {
    for (final p in Phase.values) {
      if (data['counts'][p.name] case final int n) counts[p] = n;
      if (data['hits'][p.name] case final int n) hits[p] = n;
    }
    totalError = (data['errors'] as num).toDouble();
    worstError = (data['worst'] as num).toDouble();
    missing = data['missing'] as int;
    noForecast = data['noForecast'] as int;
    green = data['green'] as int;
    outside = data['outside'] as int;
    unknown = data['unknown'] as int;
  }
}
