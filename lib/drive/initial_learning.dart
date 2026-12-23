import 'forecast.dart';
import 'lanes.dart';
import 'queue_delay.dart';
import 'signals.dart';
import 'timing_model.dart';

// These are aggregate parameters. No simulated journey is added to SQLite.
// The Hamburg model is shared across approaches within its training region.
bool _hamburg(Lane lane) =>
    lane.stream > 0 &&
    lane.stop.latitude >= 53.38 &&
    lane.stop.latitude <= 53.76 &&
    lane.stop.longitude >= 9.65 &&
    lane.stop.longitude <= 10.36;

const hamburgQueue = (intercept: 1.46, perMeter: 0.217, brake: 0.388);
QueuePrior? queuePrior(Lane lane, DateTime when) =>
    _hamburg(lane) ? hamburgQueue : null;

Duration? initialTiming(Lane lane, History h, Forecast? base) {
  if (!_hamburg(lane)) return null;
  if (base == null || base.transition == null) return null;
  final shift = hamburgSeconds(timingFeatures(h, base));
  if (shift <= 0 || shift > 3) return null;
  return Duration(
    milliseconds: ((h.last.phase == Phase.red ? shift : -shift) * 1000).round(),
  );
}
