part of 'drive.dart';

enum QuickDisplay { status, capsule, off }

enum QuickValue { camera, signal }

/// The two surfaces share the existing phone location service. No background
/// permission and no request for a fix just to populate an idle display.
class DrivingDisplays {
  DrivingDisplays._(this._drive);
  final Drive _drive;
  bool picture = true;
  QuickDisplay indicator = QuickDisplay.status;
  QuickValue value = QuickValue.camera;
  bool _ready = false;
  bool _attached = false;
  bool _pictureEdited = false;
  bool _indicatorEdited = false;
  bool _valueEdited = false;
  bool _attempted = false;
  bool _started = false;
  bool _paused = false;

  bool get enabled => picture || indicator != QuickDisplay.off;
  bool get paused => _paused;
  bool get automatic => _started;
  int _config = 0;
  bool get _eligible =>
      enabled &&
      _ready &&
      _attached &&
      !_paused &&
      !_drive._disposed &&
      _drive.visible &&
      !_drive.demo &&
      _drive.located &&
      _drive._freshFix(_drive.now);

  void _restore(SharedPreferences prefs) {
    if (!_pictureEdited) {
      picture = prefs.get('mini.picture') != false;
    }
    if (!_indicatorEdited) {
      indicator =
          QuickDisplay.values
              .where((e) => e.name == prefs.get('mini.indicator'))
              .firstOrNull ??
          QuickDisplay.status;
    }
    if (!_valueEdited) {
      value = prefs.get('mini.value') == 'signal'
          ? QuickValue.signal
          : QuickValue.camera;
    }
    if (_pictureEdited || _indicatorEdited || _valueEdited) _store(prefs);
    _ready = true;
    _onFix();
  }

  void _store(SharedPreferences prefs) {
    prefs.setBool('mini.picture', picture);
    prefs.setString('mini.indicator', indicator.name);
    prefs.setString('mini.value', value.name);
  }

  void set({bool? picture, QuickDisplay? indicator, QuickValue? value}) {
    _config++;
    this.picture = picture ?? this.picture;
    this.indicator = indicator ?? this.indicator;
    this.value = value ?? this.value;
    if (picture != null) _pictureEdited = true;
    if (indicator != null) _indicatorEdited = true;
    if (value != null) _valueEdited = true;
    if (_drive._prefs case final prefs?) _store(prefs);
    if (!enabled) {
      if (_started) _drive.stopTrip();
    } else if (picture == true ||
        (indicator != null && indicator != QuickDisplay.off)) {
      _paused = _attempted = false;
      _onFix();
    }
    _drive._emit();
    unawaited(_drive._publish());
  }

  void _onFix() {
    if (_attempted || !_eligible || _drive.tripActive || _drive._startingTrip) {
      return;
    }
    _attempted = true;
    unawaited(_drive._startTrip(automatic: true));
  }

  void _onStart(bool auto) {
    _started = auto;
    _paused = false;
  }

  void _unavailable() {
    _drive.stopTrip();
    _attempted = true;
    _paused = false;
  }

  void permissionsChanged() {
    if (!_drive.visible || _drive._disposed) return;
    _config++;
    _attempted = false;
    _onFix();
    unawaited(_drive._publish());
  }

  void _onStop() {
    _started = false;
    // Do not immediately relaunch a service stopped via Android's notification.
    _paused = true;
  }

  Map<String, Object> get _frame {
    final d = _drive;
    final path = d.progress;
    final live = !d.demo && !d.reversing && d.located && d._freshFix(d.now);
    return {
      'picture': picture,
      'indicator': indicator.name,
      'value': value.name,
      'fix': live,
      if (live && d.route != null && path != null)
        'turnInfo': {
          'offRoute': path.offRoute,
          'turn': path.turnMeters,
          'remaining': path.meters,
          'cue': path.atDestination ? 'Ziel erreicht' : path.instruction,
          'type': path.type,
          'modifier': path.modifier,
          if (!path.offRoute && !path.atDestination)
            if (path.guidance case final guide?) ...{
              'laneMeters': guide.meters,
              'lanes': [for (final lane in guide.lanes) lane.wire],
            },
        },
    };
  }
}
