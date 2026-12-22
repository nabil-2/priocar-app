import 'dart:async';

import 'package:flutter/services.dart';

import 'approach_motion.dart';
import 'lanes.dart';
import 'signals.dart';

/// One detector per Drive, never one per displayed screen. Neither a timer
/// prediction nor observing an already green signal can trigger a reminder.
class GreenChime {
  static const _device = MethodChannel('priocar/device');
  static const _maxGap = Duration(seconds: 6);
  static const _maxAge = Duration(seconds: 3);

  ({Lane lane, DateTime stop, DateTime red, DateTime armedAt})? _armed;
  DateTime? _lastPoll, _consumedStop, _lastGreen;

  void _cancel() {
    _armed = null;
    _lastPoll = null;
  }

  void update({
    required bool enabled,
    required ApproachState motion,
    required History? history,
    required DateTime now,
  }) {
    final lane = motion.lane;
    final stop = motion.stoppedSince;
    final fix = motion.fix;
    final range = motion.meters;
    if (!enabled ||
        motion.queued ||
        lane == null ||
        stop == null ||
        fix == null ||
        range == null ||
        !range.isFinite ||
        range < 1 ||
        range > 60 ||
        now.isBefore(fix) ||
        now.difference(fix) > const Duration(milliseconds: 1500) ||
        fix.difference(stop) < const Duration(seconds: 2) ||
        history == null ||
        !history.fresh(now) ||
        now.difference(history.checked) > _maxGap ||
        _consumedStop == stop) {
      _cancel();
      return;
    }
    final lastPoll = _lastPoll;
    if (lastPoll != null &&
        (history.checked.isBefore(lastPoll) ||
            history.checked.difference(lastPoll) > _maxGap)) {
      _cancel();
    }
    _lastPoll = history.checked;
    final event = history.last;
    if (event.phase == Phase.red) {
      if (_armed?.lane != lane ||
          _armed?.stop != stop ||
          _armed?.red != event.when) {
        _armed = (lane: lane, stop: stop, red: event.when, armedAt: now);
      }
      return;
    }

    final arm = _armed;
    if (arm == null ||
        arm.stop != stop ||
        arm.lane != lane ||
        !_followsRed(history.events, arm.red)) {
      _cancel();
      return;
    }
    if (event.phase == Phase.prepare) return;
    final onset = event.when;
    if (event.phase != Phase.green ||
        !onset.isAfter(arm.armedAt) ||
        now.difference(onset) >= _maxAge ||
        onset.isAfter(history.checked) ||
        (_lastGreen != null && !onset.isAfter(_lastGreen!))) {
      _cancel();
      return;
    }
    // A red-phase GPS reading is not evidence that the car is still stopped.
    // Wait for a new stationary reading, still within the event's time limit.
    if (fix.isBefore(onset)) return;
    _consumedStop = stop;
    _lastGreen = onset;
    _cancel();
    final deadline = onset.add(_maxAge);
    final short = now.add(const Duration(milliseconds: 500));
    unawaited(
      _play(
        (deadline.isBefore(short) ? deadline : short).millisecondsSinceEpoch,
      ),
    );
  }

  /// Require the very red event that armed this approach, with an optional
  /// red-amber event in between. Do not bridge gaps or join separate cycles.
  static bool _followsRed(List<SignalEvent> events, DateTime red) {
    var i = events.length - 1;
    if (events[i].phase == Phase.green &&
        i > 0 &&
        events[i - 1].phase == Phase.prepare) {
      final length = events[i].when.difference(events[i - 1].when);
      if (length <= Duration.zero || length > const Duration(seconds: 3)) {
        return false;
      }
      i--;
    }
    return i > 0 &&
        events[i - 1].phase == Phase.red &&
        events[i - 1].when == red &&
        events[i].when.difference(red) >= const Duration(seconds: 3);
  }

  static Future<void> _play(int deadline) async {
    try {
      await _device.invokeMethod<void>('greenChime', deadline);
    } on PlatformException {
      // Playback is optional. A failed or delayed reminder must never be retried.
    } on MissingPluginException {
      // The app also runs on hosts without this audio output.
    }
  }
}
