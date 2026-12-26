import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dwd_weather.dart';

typedef CurrentDwdLoader = Future<DwdField> Function(http.Client, DwdField?);

/// One refresh for both screens. The existing drive heartbeat supplies
/// the clock. There is no independent timer or background service.
class LiveWeather {
  LiveWeather({
    required this.clock,
    required this.allowed,
    required this.changed,
    required this.publish,
    this.load = loadCurrentDwd,
  });

  final DateTime Function() clock;
  final bool Function() allowed;
  final void Function() changed;
  final void Function(DwdField?) publish;
  final CurrentDwdLoader load;
  bool _enabled = true, _automatic = false, _reduced = false;
  bool get enabled => _enabled;
  bool get automatic => _automatic;
  bool get reduced => _reduced;
  bool _disposed = false;
  bool get loading => _client != null;
  bool failed = false;
  DwdField? _cached;
  DwdField? get cached => _cached;
  static const _nextKey = 'atmosphere.nextRequest';
  static const _gap = Duration(minutes: 5);
  int _next = 0;
  http.Client? _client;
  SharedPreferences? _prefs;
  final _edited = <String>{};

  void restore(SharedPreferences prefs) {
    _prefs = prefs;
    final deadline = prefs.get(_nextKey);
    if (deadline is int && deadline > _next) _next = deadline;
    bool read(String name, bool fallback) {
      final key = 'atmosphere.$name';
      if (_edited.contains(name)) {
        prefs.setBool(key, fallback);
        return fallback;
      }
      return prefs.get(key) is bool ? prefs.getBool(key)! : fallback;
    }

    _enabled = read('enabled', _enabled);
    _automatic = read('automatic', _automatic) && _enabled;
    _reduced = read('reduced', _reduced);
  }

  void _save(String name, bool value) {
    _edited.add(name);
    _prefs?.setBool('atmosphere.$name', value);
  }

  void setEnabled(bool value) {
    if (_disposed) return;
    _save('enabled', _enabled = value);
    if (!value) {
      setAutomatic(false);
    } else {
      changed();
    }
  }

  void setAutomatic(bool value) {
    if (_disposed || value && !enabled) return;
    _save('automatic', _automatic = value);
    if (!value) {
      clear();
      publish(null);
    }
    changed();
  }

  void setReduced(bool value) {
    if (_disposed) return;
    _save('reduced', _reduced = value);
    changed();
  }

  void _cancel() {
    final running = _client;
    _client = null;
    running?.close();
  }

  void clear() {
    _cancel();
    _cached = null;
    failed = false;
  }

  void dispose() {
    _disposed = true;
    clear();
  }

  void accept(DwdField field) {
    if (_disposed) return;
    _cancel();
    failed = false;
    _cached = field;
    publish(field);
  }

  void tick() {
    if (_disposed) return;
    final now = clock();
    final age = _cached == null ? null : now.difference(_cached!.received);
    if (age != null && (age.isNegative || age >= const Duration(minutes: 90))) {
      _cached = null;
      publish(null);
    }
    if (!enabled || !automatic || !allowed()) {
      _cancel();
      return;
    }
    // One deadline across restarts and screen changes, no request history.
    final wait = _next - now.millisecondsSinceEpoch;
    if (loading ||
        wait > 0 && wait <= _gap.inMilliseconds ||
        _cached != null && age != null && age < _gap) {
      return;
    }
    _next = now.add(_gap).millisecondsSinceEpoch;
    _prefs?.setInt(_nextKey, _next);
    final client = _client = http.Client();
    unawaited(_refresh(client));
  }

  Future<void> _refresh(http.Client client) async {
    bool active() =>
        !_disposed &&
        identical(_client, client) &&
        automatic &&
        enabled &&
        allowed();
    try {
      final field = await load(
        client,
        _cached,
      ).timeout(const Duration(seconds: 50));
      if (active()) accept(field);
    } catch (_) {
      if (active()) failed = true;
    } finally {
      client.close();
      if (identical(_client, client)) {
        _client = null;
        if (!_disposed) changed();
      }
    }
  }
}
