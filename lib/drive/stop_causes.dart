import 'dart:math' as math;

import 'signals.dart';

/// One mutually exclusive allocation per observed stopped interval. These
/// are interpretable, uncalibrated evidence weights, never a diagnosis.
enum StopCause { red, queue, blocked, other }

typedef StopEvidence = ({
  int? stream,
  double? meters,
  Phase? phase,
  bool stopGo,
  bool congested,
  bool downstream,
  double? referenceKmh,
});

class StopLedger {
  final _weights = List<double>.filled(StopCause.values.length, 0);
  double _rolling = 0;
  StopEvidence? _previous;
  int _greenStarts = 0, _greenMs = 0;
  double get rollingMs => _rolling;
  double operator [](StopCause cause) => _weights[cause.index];
  double get total => _weights.fold(0, (a, b) => a + b);

  void reset() {
    _previous = null;
    _greenStarts = _greenMs = 0;
  }

  /// Called from the very same integration interval as TripMotion. Slow
  /// rolling is separate from standstill and never part of its denominator.
  void record(int ms, double kmh, StopEvidence? evidence) {
    final prior = _previous;
    _previous = evidence;
    final matched =
        evidence?.stream != null && evidence!.stream == prior?.stream;
    if (!matched || kmh >= 15) {
      _greenStarts = _greenMs = 0;
    }
    if (ms <= 0) return;
    if (kmh >= 2) {
      final ref = prior?.referenceKmh;
      if (kmh < 15 &&
          ref != null &&
          ref.isFinite &&
          ref > kmh &&
          ref <= 130 &&
          evidence?.referenceKmh != null &&
          (ref - evidence!.referenceKmh!).abs() <= 5) {
        _rolling += ms * (1 - kmh / ref);
      }
      return;
    }
    final meters = evidence?.meters;
    final atSignal = matched && meters != null && meters >= 0 && meters <= 90;
    final green = atSignal && evidence.phase == Phase.green;
    if (green && prior?.phase == Phase.red) _greenStarts++;
    if (green && prior?.phase == Phase.green) {
      _greenMs += ms;
    } else {
      _greenMs = 0;
    }
    final red =
        atSignal && evidence.phase == Phase.red && prior?.phase == Phase.red;
    final waiting = evidence?.stopGo == true || evidence?.congested == true;
    final held = green && (_greenMs >= 6000 || _greenStarts >= 2);
    final scores = <double>[
      red ? (meters <= 25 ? 9 : 3) : 0,
      (waiting ? 6 : 0) + (held ? 5 : 0) + (atSignal && meters > 25 ? 1.0 : 0),
      held && evidence.downstream && meters <= 25 ? 10 : 0,
      1,
    ];
    final sum = scores.reduce((a, b) => a + b);
    for (final i in StopCause.values) {
      _weights[i.index] += ms * scores[i.index] / sum;
    }
  }

  List<double> encode() => [..._weights, _rolling];

  /// Older reports have no split. Never reconstruct it from speed bins.
  void restore(Object? raw, int stoppedMs, int movingMs) {
    if (raw is! List ||
        raw.length != _weights.length + 1 ||
        raw.any((v) => v is! num || !v.isFinite || v < 0)) {
      return;
    }
    final values = raw.cast<num>().map((n) => n.toDouble()).toList();
    final rolling = values.removeLast();
    if ((values.reduce((a, b) => a + b) - stoppedMs).abs() > .01 ||
        rolling > movingMs) {
      return;
    }
    _weights.setAll(0, values);
    _rolling = math.min(movingMs.toDouble(), rolling);
  }
}
