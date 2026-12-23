import 'dart:async';

import 'signals.dart';

/// Hamburg publishes changes, but even a connected socket can miss an event.
/// Check only the current approach twice per second, independently of push.
class SignalMonitor {
  SignalMonitor({
    required this.clock,
    required this.load,
    required this.subscribe,
    required this.onChange,
    this.onTick,
  });

  final DateTime Function() clock;
  final Future<History> Function(int) load;
  final Stream<Map<String, dynamic>> Function(int) subscribe;
  final void Function(History?) onChange;
  final void Function()? onTick;

  _Watch? _current;
  bool _disposed = false;

  void watch(int stream) {
    if (_disposed || _current?.stream == stream) return;
    reset();
    if (stream <= 0) return;
    final session = _Watch(this, stream);
    _current = session;
    session.start();
  }

  void reset() {
    final old = _current;
    _current = null;
    old?.close();
  }

  void dispose() {
    _disposed = true;
    reset();
  }
}

class _Watch {
  _Watch(this.owner, this.stream);
  final SignalMonitor owner;
  final int stream;
  late final Timer timer;
  StreamSubscription<Map<String, dynamic>>? _push;
  bool _loading = false;
  int _connectFailures = 0, _loadFailures = 0;
  int _retryAt = 0, _loadAt = 0;
  final _series = SignalSeries();

  bool get active => identical(owner._current, this);

  void start() {
    timer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      owner.onTick?.call();
      if (!active) return;
      if (_push == null && timer.tick >= _retryAt) _connect();
      if (!_loading && timer.tick >= _loadAt) unawaited(_poll());
    });
    unawaited(_poll());
    _connect();
  }

  void close() {
    timer.cancel();
    unawaited(_push?.cancel());
  }

  void _connect() {
    try {
      _push = owner
          .subscribe(stream)
          .listen(
            _receive,
            onDone: _disconnected,
            onError: (Object _) => _disconnected(),
            cancelOnError: true,
          );
    } catch (_) {
      _disconnected();
    }
  }

  void _disconnected() {
    if (!active) return;
    _push = null;
    // Keep serving REST while the WebSocket recovers. No retry loop on
    // networks that block WebSockets or when the broker is unavailable.
    _retryAt = timer.tick + (10 << _connectFailures.clamp(0, 3));
    _connectFailures++;
  }

  void _receive(Map<String, dynamic> row) {
    if (!active || !_series.push(row, owner.clock())) return;
    _connectFailures = 0;
    owner.onChange(_series.current);
  }

  Future<void> _poll() async {
    _loading = true;
    final previous = _series.current;
    try {
      final result = await owner.load(stream);
      if (!active) return;
      _loadFailures = 0;
      _loadAt = 0;
      if (_series.poll(result, previous)) {
        owner.onChange(_series.current);
      } else if (_series.current?.fresh(owner.clock()) == false) {
        _series.clear();
        owner.onChange(null);
      }
    } catch (_) {
      if (!active) return;
      _loadAt = timer.tick + (2 << _loadFailures.clamp(0, 3));
      _loadFailures++;
      // A late HTTP failure cannot invalidate a newer pushed observation.
      if (identical(_series.current, previous)) {
        // Hide the failed reading, but a strictly newer push can still
        // extend the last valid history within its original expiry.
        owner.onChange(null);
      }
    } finally {
      _loading = false;
    }
  }
}
