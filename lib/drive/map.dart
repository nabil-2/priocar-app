import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:url_launcher/url_launcher.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'aerial_sources.dart';
import 'camera_layer.dart';
import 'drive.dart';
import 'map_layers.dart';
import 'places.dart';
import 'road_scene.dart';
import 'route.dart';
import 'route_overview.dart';
import 'sheets.dart';
import 'signals.dart';

String meters(double m) => m >= 1000
    ? '${(m / 1000).toStringAsFixed(1).replaceFirst('.', ',')} km'
    : '${m.round()} m';

Color phaseColor(BuildContext context, Phase? p) => switch (p) {
  Phase.red => context.signalRed,
  Phase.green => context.signalGreen,
  Phase.amber || Phase.prepare || Phase.flashing => context.gold,
  _ => context.muted,
};

IconData turnIcon(RouteProgress? path) {
  if (path == null || path.offRoute) return Icons.route_rounded;
  if (path.type == 'approach') return Icons.adjust_rounded;
  if (path.atDestination) return Icons.flag_rounded;
  if (path.type == 'notification') return Icons.pin_drop_outlined;
  final action = path.instruction.split(' · ').first.toLowerCase();
  if (action.contains('kreisverkehr')) return Icons.roundabout_right;
  if (action == 'wenden') return Icons.u_turn_left;
  if (action.contains('rechts')) {
    return action.contains('halten') || action.startsWith('leicht')
        ? Icons.turn_slight_right_rounded
        : Icons.turn_right;
  }
  if (action.contains('links')) {
    return action.contains('halten') || action.startsWith('leicht')
        ? Icons.turn_slight_left_rounded
        : Icons.turn_left;
  }
  return Icons.straight;
}

/// Omit the origin so Maps can use live GPS and start turn-by-turn guidance.
/// The user explicitly sends the selected stops, never a camera.
Uri navigationLink(
  LatLng p, [
  RoutePreferences preferences = const RoutePreferences(),
  List<Place> via = const [],
]) => Uri.https('www.google.com', '/maps/dir/', {
  'api': '1',
  'destination': '${p.latitude},${p.longitude}',
  'travelmode': 'driving',
  'dir_action': 'navigate',
  if (via.isNotEmpty)
    'waypoints': via
        .map((p) => '${p.point.latitude},${p.point.longitude}')
        .join('|'),
  if (preferences.avoid.isNotEmpty) 'avoid': preferences.avoid.join(','),
});

/// A selection survives retries and handoff to Maps.
/// A preview or a rejected route request alone is never a visit.
class PhoneDestination {
  PhoneDestination(this.drive, this.goal);

  final Drive drive;
  final Place goal;
  bool tripBeforeMaps = false;
  bool _used = false, _opening = false;
  bool get used {
    final active = drive.destination;
    return _used || active != null && PlaceLibrary.same(active, goal);
  }

  bool get opening => _opening;

  PhoneDestination withArrival(Place target) => PhoneDestination(drive, target)
    .._used = used
    ..tripBeforeMaps = tripBeforeMaps;

  void started() {
    if (used || drive.demo) return;
    _used = true;
    drive.remember(goal);
  }

  Future<bool> _tripReady(bool Function() current) async {
    if (!drive.tripActive && !await drive.startTrip()) return false;
    // startForegroundService returning successfully only enqueues the start.
    // Wait for the service and for any Android permission sheet to close.
    const channel = MethodChannel('priocar/commute');
    for (var n = 0; n < 60; n++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      if (!current() || !drive.tripActive) return false;
      try {
        final status = await channel
            .invokeMethod<String>('tripReady')
            .timeout(const Duration(seconds: 2));
        if (status == 'ready') return true;
        if (status == 'failed' || (status == 'blocked' && n >= 3)) return false;
      } on Exception {
        return false;
      }
    }
    return false;
  }

  Future<void> openMaps(
    BuildContext context, {
    bool Function()? stillCurrent,
  }) async {
    if (_opening) return;
    _opening = true;
    final demo = drive.demo;
    bool current() => context.mounted && (stillCurrent?.call() ?? true);
    final wasActive = drive.tripActive;
    var startedHere = false;
    var handedOff = false;
    try {
      if (tripBeforeMaps && !demo) {
        final ready = await _tripReady(current);
        startedHere = !wasActive && drive.tripActive;
        if (!context.mounted || !current() || !drive.visible) return;
        if (!ready) {
          if (startedHere) {
            drive.stopTrip();
            startedHere = false;
          }
          final proceed = await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
              scrollable: true,
              title: const Text('Fahrtanzeige nicht verfügbar'),
              content: const Text(
                'Bitte GPS, genauen Standort und Benachrichtigungen prüfen. Google Maps trotzdem öffnen?',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Abbrechen'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('Ohne Anzeige fortfahren'),
                ),
              ],
            ),
          );
          if (proceed != true || !drive.visible) return;
        }
      }
      if (!context.mounted || !current()) return;
      handedOff = await openGoogleMaps(context, goal, drive.routePreferences);
      if (handedOff && !demo) {
        started();
        if (drive.tripActive) drive.externalTripStarted();
      }
    } finally {
      if (startedHere && !handedOff && drive.tripActive) drive.stopTrip();
      _opening = false;
    }
  }
}

class TripBeforeMaps extends StatefulWidget {
  const TripBeforeMaps(this.selection, {super.key});
  final PhoneDestination selection;
  @override
  State<TripBeforeMaps> createState() => _TripBeforeMapsState();
}

class _TripBeforeMapsState extends State<TripBeforeMaps> {
  @override
  void initState() {
    super.initState();
    _revealOption();
  }

  void _revealOption() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selection;
    if (selected.drive.demo || selected.drive.tripActive) {
      return const SizedBox.shrink();
    }
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      controlAffinity: ListTileControlAffinity.leading,
      title: const Text('Fahrtanzeige vor Maps starten'),
      subtitle: selected.tripBeforeMaps
          ? const Text(
              'GPS bleibt aktiv. Live-Daten können auf dem Sperrbildschirm erscheinen. Musik läuft weiter.',
            )
          : null,
      value: selected.tripBeforeMaps,
      onChanged: selected.opening
          ? null
          : (v) {
              setState(() => selected.tripBeforeMaps = v == true);
              if (selected.tripBeforeMaps) _revealOption();
            },
    );
  }
}

Future<bool> openGoogleMaps(
  BuildContext context,
  Place goal, [
  RoutePreferences preferences = const RoutePreferences(),
  List<Place> via = const [],
]) async {
  try {
    if (await launchUrl(
      navigationLink(goal.point, preferences, via),
      mode: LaunchMode.externalApplication,
    )) {
      return true;
    }
  } catch (_) {
    // Surface the failure without logging the destination.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Google Maps konnte nicht geöffnet werden.'),
      ),
    );
  }
  return false;
}

class MapPointPicker extends StatefulWidget {
  const MapPointPicker(this.drive, this.seed, {this.validate, super.key});
  final String? Function(LatLng)? validate;
  final Drive drive;
  final Place? seed;
  @override
  State<MapPointPicker> createState() => _MapPointPickerState();
}

class _MapPointPickerState extends State<MapPointPicker> {
  // Freeze the starting location. A later GPS fix must not pull the map
  // out from under the pin while the user is looking for a destination.
  late final origin =
      widget.seed ?? Place('Kartenpunkt', widget.drive.here ?? hamburg);

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: widget.drive,
      builder: (_, _) => RoadMap(
        widget.drive,
        (point) {
          final error = widget.validate?.call(point.point);
          if (error == null) {
            Navigator.pop(context, point);
          } else {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(error)));
          }
        },
        picking: true,
        pending: origin,
        toolbar: Material(
          color: context.surface,
          borderRadius: BorderRadius.circular(26),
          elevation: 3,
          child: const Row(
            children: [
              BackButton(),
              Expanded(
                child: Text(
                  'Karte unter dem Pin verschieben',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              SizedBox(width: 14),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The pointed end, rather than the centre of an icon's padded glyph, is
/// exactly at the middle of the Android map. Touch events go to the map.
class _SelectionPin extends CustomPainter {
  const _SelectionPin();

  @override
  void paint(Canvas canvas, Size size) {
    final tip = size.center(Offset.zero);
    canvas.translate(tip.dx, tip.dy);
    canvas.drawOval(
      const Rect.fromLTWH(-9, -3, 18, 6),
      Paint()..color = const Color(0x49041628),
    );
    final path = Path()
      ..moveTo(0, 0)
      ..cubicTo(-3, -6, -16, -18, -16, -27)
      ..arcToPoint(const Offset(16, -27), radius: const Radius.circular(16))
      ..cubicTo(16, -18, 3, -6, 0, 0)
      ..close();
    canvas.drawShadow(path, const Color(0x8c051d37), 3, false);
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.scale(.84, .89);
    canvas.translate(0, -3);
    canvas.drawPath(path, Paint()..color = const Color(0xffdf3148));
    canvas.drawCircle(const Offset(0, -27), 6, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_SelectionPin oldDelegate) => false;
}

class RoadMap extends StatefulWidget {
  final Place? pending;
  final Drive drive;
  final ValueChanged<Place> choose;
  final Widget? toolbar, badge;
  final bool picking;
  const RoadMap(
    this.drive,
    this.choose, {
    this.pending,
    this.picking = false,
    this.toolbar,
    this.badge,
    super.key,
  });
  @override
  State<RoadMap> createState() => _RoadMapState();
}

class _RoadMapState extends State<RoadMap> {
  Drive get d => widget.drive;
  final scene = RoadScene();
  final _bearing = ValueNotifier<double>(0);
  MethodChannel? _map;
  VisibleCameras? _cameras;
  // Pickers can share Drive with the map behind them, but each surface
  // has an independent camera and therefore a different measurement area.
  final _traffic = ValueNotifier<TrafficStatus?>(null);
  String _aerial = '';
  String? get _credit => d.creditsFor(
    d.routing.active?.source,
    status: _traffic.value,
    aerial: _aerial,
  );
  Timer? _timeout, _slowLoad;
  bool _waitingForTiles = false;
  bool _ready = false;
  bool _failed = false;
  int _revision = 0;
  bool? _night;
  double _status = 0;
  double _left = 0, _right = 0;
  double get _top => _status + (widget.toolbar == null ? 0 : 72);
  double _bottom = 14;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final safe = MediaQuery.paddingOf(context);
    final bottom = safe.bottom + (widget.picking ? 82 : 14);
    if (_status != safe.top ||
        _bottom != bottom ||
        _left != safe.left ||
        _right != safe.right) {
      _status = safe.top;
      _bottom = bottom;
      _left = safe.left;
      _right = safe.right;
      if (scene.docked) _send();
    }
    final night = context.night;
    if (_night == night) return;
    _night = night;
    final map = _map;
    if (map != null) unawaited(_appearance(map, night));
  }

  Future<void> _appearance(MethodChannel map, bool night) async {
    try {
      await map.invokeMethod<void>('appearance', night);
    } on PlatformException {
      _failure(map);
    } on MissingPluginException {
      _failure(map);
    }
  }

  @override
  void initState() {
    super.initState();
    d.addListener(_send);
    FocusManager.instance.addLateKeyEventHandler(_navigationKey);
  }

  // Some radios forward Android's dedicated NAVIGATE_NEXT / IN / OUT
  // (261–263). Give focused controls first refusal and never take over
  // directions, back or media keys from the head unit.
  KeyEventResult _navigationKey(KeyEvent event) {
    if (event is! KeyDownEvent || event.synthesized) {
      return KeyEventResult.ignored;
    }
    final northUp = switch (event.logicalKey) {
      LogicalKeyboardKey.navigateIn => false,
      LogicalKeyboardKey.navigateOut => true,
      _ => null,
    };
    if ((northUp == null &&
            event.logicalKey != LogicalKeyboardKey.navigateNext) ||
        !mounted ||
        !_ready ||
        _failed ||
        widget.pending != null ||
        scene.focused ||
        !d.visible ||
        !d.located ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        HardwareKeyboard.instance.logicalKeysPressed.length != 1 ||
        ModalRoute.isCurrentOf(context) != true ||
        !TickerMode.of(context) ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorStateOfType<EditableTextState>() !=
            null) {
      return KeyEventResult.ignored;
    }
    if (northUp == null) {
      if (d.demo || d.projecting) return KeyEventResult.ignored;
      final phrase = d.maneuverToRepeat;
      if (phrase == null || phrase.isEmpty) return KeyEventResult.ignored;
      unawaited(_repeatManeuver(phrase));
    } else {
      _center(toggle: scene.northUp != northUp);
    }
    return KeyEventResult.handled;
  }

  Future<void> _repeatManeuver(String phrase) async {
    try {
      await const MethodChannel(
        'priocar/device',
      ).invokeMethod<void>('repeatManeuver', phrase);
    } on PlatformException {
      // The local voice is optional. Do not retry an old instruction.
    } on MissingPluginException {
      // No speech bridge on this device.
    }
  }

  @override
  void didUpdateWidget(RoadMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (d != oldWidget.drive) {
      oldWidget.drive.removeListener(_send);
      _cameras?.dispose();
      if (_map != null) {
        _cameras = VisibleCameras(d, _cameraDelta)..available(!_failed);
      }
      d.addListener(_send);
      scene.reset();
    }
    if (widget.pending != oldWidget.pending ||
        (widget.toolbar == null) != (oldWidget.toolbar == null) ||
        d != oldWidget.drive) {
      _send();
    }
  }

  void _detach() {
    _cameras?.dispose();
    _cameras = null;
    _traffic.value = null;
    _aerial = '';
    _timeout?.cancel();
    _slowLoad?.cancel();
    _waitingForTiles = false;
    _ready = false;
    _map?.setMethodCallHandler(null);
    _map = null;
  }

  @override
  void dispose() {
    FocusManager.instance.removeLateKeyEventHandler(_navigationKey);
    d.removeListener(_send);
    _detach();
    _bearing.dispose();
    _traffic.dispose();
    super.dispose();
  }

  void _attach(int id) {
    if (!mounted) return;
    _detach();
    scene.reset();
    _bearing.value = 0;
    final map = MethodChannel('priocar/road/$id');
    _map = map;
    _cameras = VisibleCameras(d, _cameraDelta);
    _timeout = Timer(const Duration(seconds: 18), () => _failure(map));
    _slowLoad = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && _map == map && !_failed) {
        setState(() => _waitingForTiles = true);
      }
    });
    map.setMethodCallHandler((call) async {
      if (!mounted || map != _map) return;
      switch (call.method) {
        case 'aerialCredit':
          final credit = call.arguments;
          if (d.showSatellite && credit is String && credit != _aerial) {
            setState(() => _aerial = credit);
          }
        case 'trafficState':
          if (!d.showTraffic || d.tomTom) return;
          final status = TrafficStatus.decode(call.arguments);
          if (status == null) return;
          setState(() => _traffic.value = status);
          if (ModalRoute.of(context)?.isFirst != false) {
            d.updateTrafficStatus(status);
          }
        case 'bounds':
          _cameras?.bounds(call.arguments);
        case 'bearing':
          final bearing = call.arguments;
          if (bearing is num && bearing.isFinite) {
            _bearing.value = bearing.toDouble();
          }
        case 'zoom':
          final delta = call.arguments;
          if (delta is num && scene.zoom(delta.toDouble())) _send();
        case 'tilt':
          final angle = call.arguments;
          final wasFlat = scene.flat;
          if (angle is num && scene.tilt(angle.toDouble())) _send();
          if (wasFlat != scene.flat) setState(() {});
        case 'gesture':
          if (scene.focused) {
            d.garage.dismiss();
          } else if (scene.follow || scene.overview != null) {
            setState(scene.explore);
          }
        case 'choose':
          if (widget.picking) return;
          if (scene.focused) {
            d.garage.dismiss();
            return;
          }
          final List point = call.arguments;
          widget.choose(Place('Kartenpunkt', LatLng(point[0], point[1])));
        case 'failed':
          _failure(map);
        case 'loaded':
          _timeout?.cancel();
          _slowLoad?.cancel();
          if (_failed) _cameras?.available(true);
          if (!_ready || _failed || _waitingForTiles) {
            setState(() {
              _ready = true;
              _waitingForTiles = false;
              _failed = false;
            });
          }
      }
    });
    // The first camera can be a flat pin or a GPS-free fallback. Update
    // the control as soon as it is known, even if tiles are still loading.
    final wasFlat = scene.flat;
    _send();
    if (wasFlat != scene.flat) setState(() {});
  }

  void _failure(MethodChannel map) {
    if (mounted && _map == map && !_failed) {
      // Keep delivering driving deltas to the visible surface. A delayed
      // tile can still recover on this same channel even after the timeout.
      _timeout?.cancel();
      _slowLoad?.cancel();
      setState(() {
        _waitingForTiles = false;
        _failed = true;
      });
      _cameras?.available(false);
    }
  }

  Future<void> _send() async {
    final map = _map;
    if (map == null || !mounted) return;
    if (!d.showSatellite) _aerial = '';
    if (!d.showTraffic || d.tomTom) _traffic.value = null;
    final change = d.visible
        ? scene.frame(
            d,
            widget.pending,
            phone: true,
            picking: widget.picking,
            focusTop: _top,
            focusBottom: _bottom,
            focusLeft: _left,
            focusRight: _right,
          )
        : scene.suspend();
    if (change != null) await _render(map, change);
  }

  void _cameraDelta(Map<String, Object?> change) {
    final map = _map;
    if (map != null && mounted) unawaited(_render(map, change));
  }

  Future<void> _render(MethodChannel map, Map<String, Object?> change) async {
    try {
      await map.invokeMethod<void>('render', change);
    } on PlatformException {
      _failure(map);
    } on MissingPluginException {
      _failure(map);
    }
  }

  bool _confirming = false;

  Future<void> _confirmPoint() async {
    final map = _map;
    if (map == null || !_ready || _failed || _confirming) return;
    setState(() => _confirming = true);
    try {
      final result = await map
          .invokeMethod<Object?>('pickCentre')
          .timeout(const Duration(seconds: 3));
      if (!mounted ||
          map != _map ||
          _failed ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      if (result case [
        num lat,
        num lon,
      ] when lat >= -90 && lat <= 90 && lon >= -180 && lon <= 180) {
        final point = LatLng(lat.toDouble(), lon.toDouble());
        final seed = widget.pending?.point;
        widget.choose(
          Place(
            'Kartenpunkt',
            seed != null && sameMapPoint(seed, point) ? seed : point,
          ),
        );
        return;
      }
    } on PlatformException {
      // Preserve the explored map so the user can try again.
    } on MissingPluginException {
      _failure(map);
      return;
    } on TimeoutException {
      // The platform may be busy drawing the first tiles.
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
    if (!mounted || _map != map || ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Karte kurz anhalten und den Punkt erneut übernehmen.'),
        ),
      );
  }

  void _center({bool toggle = false}) {
    if (widget.picking) {
      // Reset only this preview. A live drive behind it stays independent.
      setState(scene.reset);
      _send();
      return;
    }
    d.garage.dismiss();
    setState(
      () => scene.recenter(
        toggle: toggle,
        resetZoom: !toggle && scene.overview == null,
      ),
    );
    _send();
  }

  Future<void> _orient({bool north = false}) async {
    final map = _map;
    if (map == null || scene.focused) return;
    if (!north && scene.follow && d.located && !d.garage.approachingStop) {
      _center(toggle: true);
      return;
    }
    final tilt = north ? null : scene.nextExploredPitch;
    final before = widget.pending;
    try {
      final applied = await map.invokeMethod<bool>('orient', {
        'north': north,
        'tilt': ?tilt,
      });
      if (applied != true ||
          !mounted ||
          _map != map ||
          before != widget.pending ||
          scene.focused) {
        return;
      }
      setState(() {
        scene.explore();
        if (tilt != null && scene.nextExploredPitch == tilt) {
          scene.toggleExploredPitch();
        }
      });
      _send();
    } on PlatformException {
      _failure(map);
    } on MissingPluginException {
      _failure(map);
    }
  }

  void _focus() {
    if (scene.focused) {
      d.garage.dismiss();
    } else if (d.garage.canPreview && widget.pending == null) {
      setState(scene.recenter);
      d.garage.show();
    }
  }

  Widget _mapSurface() => AndroidView(
    key: ValueKey(_revision),
    viewType: 'priocar/road',
    creationParamsCodec: const StandardMessageCodec(),
    creationParams: {
      'night': context.night,
      'watchBounds': true,
      if (widget.picking) 'picking': true,
    },
    gestureRecognizers: {
      Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
    },
    onPlatformViewCreated: _attach,
  );

  void _overview(RouteOverview mode) {
    if (!mounted || d.route == null || widget.pending != null) return;
    d.garage.dismiss();
    setState(() => scene.showOverview(mode));
    _send();
  }

  Widget _mapControls({
    required bool sideBySide,
    required double availableHeight,
    required bool separateLayers,
    required int viewRows,
    required bool vehicle,
    required bool overview,
  }) {
    final tools = [
      MapLayers(
        d,
        credits: () => showMapCredits(context),
        cameraStatus: _cameras?.status,
        trafficStatus: _traffic,
        cameras: (value) => toggleCameras(context, d, value),
      ),
      if (!scene.focused)
        IconButton(
          tooltip: 'Nach Norden ausrichten',
          onPressed: () => _orient(north: true),
          icon: ValueListenableBuilder<double>(
            valueListenable: _bearing,
            builder: (_, angle, needle) =>
                Transform.rotate(angle: -angle * math.pi / 180, child: needle),
            child: CustomPaint(
              size: const Size.square(26),
              painter: _CompassNeedle(context.muted),
            ),
          ),
        ),
      if (overview)
        for (final mode in RouteOverview.values)
          Semantics(
            selected: scene.overview == mode,
            child: IconButton(
              tooltip: mode == RouteOverview.full
                  ? 'Gesamte Route'
                  : 'Restliche Route',
              onPressed: () => _overview(mode),
              icon: Icon(
                mode == RouteOverview.full
                    ? Icons.route_outlined
                    : Icons.assistant_direction_outlined,
                color: scene.overview == mode
                    ? context.accent
                    : context.primaryText,
              ),
            ),
          ),
    ];
    final view = [
      if (vehicle)
        IconButton(
          tooltip: scene.focused ? 'Zurück zur Karte' : 'Fahrzeug ansehen',
          onPressed: _focus,
          icon: Icon(
            scene.focused ? Icons.close_rounded : Icons.threesixty_rounded,
            color: context.accent,
          ),
        ),
      if (scene.overview == null)
        IconButton(
          tooltip: scene.flat
              ? 'Karte in 3D neigen'
              : scene.follow
              ? 'Nordansicht'
              : 'Karte von oben',
          onPressed: scene.focused ? () => _center(toggle: true) : _orient,
          icon: Text(
            scene.flat ? '3D' : '2D',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: context.primaryText,
            ),
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.25),
          ),
        ),
      IconButton(
        tooltip: scene.overview == null
            ? 'Zentrieren'
            : 'Zurück zur Navigation',
        onPressed: _center,
        icon: Icon(
          scene.follow || scene.overview != null
              ? Icons.navigation_rounded
              : Icons.my_location,
          color: scene.follow || scene.overview != null
              ? context.accent
              : context.primaryText,
        ),
      ),
    ];
    Widget group(List<Widget> buttons) => Material(
      color: context.surface,
      shadowColor: const Color(0x70051d37),
      elevation: 4,
      borderRadius: BorderRadius.circular(26),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: availableHeight),
        // A very shallow map can have less than three touch targets of
        // height. Keep the order and touch sizes, scroll only that column.
        child: SingleChildScrollView(
          primary: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final button in buttons)
                SizedBox.square(dimension: 48, child: button),
            ],
          ),
        ),
      ),
    );
    if (!sideBySide) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [group(tools), const SizedBox(height: 8), group(view)],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 8,
      children: [
        for (int i = 0; i < view.length; i += viewRows)
          group(view.sublist(i, math.min(view.length, i + viewRows))),
        if (separateLayers) ...[
          group([tools.first]),
          group(tools.sublist(1)),
        ] else
          group(tools),
      ],
    );
  }

  Widget _failureActions() => SingleChildScrollView(
    primary: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FilledButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Karte neu laden'),
          onPressed: () => setState(() {
            _detach();
            _failed = false;
            _revision++;
          }),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final status = _status;
      final floating = widget.toolbar != null;
      // Keep the map and the tip centred on the physical view. Only the
      // controls need to clear a landscape cutout or a navigation bar.
      final insets = MediaQuery.paddingOf(context);
      final safeWidth = bounds.maxWidth - insets.horizontal;
      final top = _top;
      final bottom = _bottom;
      final space = bounds.maxHeight - top - bottom;
      final overviewButton =
          widget.pending == null && (d.route?.points.length ?? 0) > 1;
      final vehicle =
          widget.pending == null &&
          scene.overview == null &&
          d.garage.canPreview;
      final toolCount = (scene.focused ? 1 : 2) + (overviewButton ? 2 : 0);
      // Base the layout on the largest set of tools, including those
      // temporarily hidden by route overview or the vehicle camera.
      final hasVehicle = widget.pending == null && d.garage.canPreview;
      final tallest =
          (2 + (overviewButton ? 2 : 0) + (hasVehicle ? 3 : 2)) * 48.0 + 8;
      // RoadAvatar.light docks the centre .61 heights below the top.
      // Keep the entire lens, plus a small gap, clear of the controls.
      final lampHeight = math.min(
        math.min(96.0, space * .35),
        (space - 48) * .85,
      );
      final forLamp = scene.docked && lampHeight >= 22
          ? lampHeight * 1.11 + 4
          : 0.0;
      final usable = space - forLamp;
      final sideBySide = space < tallest + (hasVehicle ? 96 : 6);
      final separateLayers =
          sideBySide &&
          toolCount > 1 &&
          toolCount * 48 > usable - (safeWidth < 430 ? 16 : 0);
      final viewRows = ((usable - 16) / 48).floor().clamp(1, 3);
      final viewColumns = ((hasVehicle ? 3 : 2) / viewRows).ceil();
      final columns = sideBySide ? viewColumns + (separateLayers ? 2 : 1) : 1;
      final width = columns * 56.0 - 8;
      final limit = scene.overview == null && widget.pending == null
          ? d.roadLimitKmh
          : null;
      final currentSpeed = d.currentSpeedKmh;
      final pair = limit != null && currentSpeed != null;
      final stackLimit = pair && space >= 121 && safeWidth < width + 152;
      final speedFits = space >= 60 && safeWidth >= width + 98;
      final bothFit = stackLimit || safeWidth >= width + 152;
      final left = speedFits
          ? (pair && !stackLimit && bothFit ? 138.0 : 80.0)
          : 6.0;
      final right = space >= 48 ? width + 20 : 6.0;
      final crowded = safeWidth - left - right < 180;
      final above =
          crowded && space >= 82 && safeWidth - right >= 150 && !stackLimit;
      final below = !above && space >= 48 && safeWidth - left - right < 150;
      final availableHeight = math.max(0.0, usable - (below ? 16 : 0));
      final lowerBand = columns > 2 || space < 96;
      if (scene.viewport(
        bounds.maxWidth,
        bounds.maxHeight,
        top + 8,
        bottom + (lowerBand ? math.min(usable * .45, 80) : 26),
        insets.right + (lowerBand ? 66 : width + 18),
        left: insets.left + 10,
      )) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _send();
        });
      }
      return Stack(
        fit: StackFit.expand,
        children: [
          _mapSurface(),
          if (widget.picking && !_failed) ...[
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  key: ValueKey('map-selection-pin'),
                  painter: _SelectionPin(),
                ),
              ),
            ),
            Positioned(
              left: insets.left + 16,
              right: insets.right + 16,
              bottom: MediaQuery.paddingOf(context).bottom + 14,
              child: Center(
                child: FilledButton.icon(
                  onPressed: _ready && !_confirming ? _confirmPoint : null,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Punkt übernehmen'),
                ),
              ),
            ),
          ],
          if (floating || status > 0)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: status + (floating ? 42 : 10),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        context.ink.withValues(alpha: .95),
                        context.ink.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (floating)
            Positioned(
              top: status + 9,
              left: insets.left + 14,
              right: insets.right + 14,
              height: 54,
              child: widget.toolbar!,
            ),
          if (_waitingForTiles && !_failed && space >= 110)
            Positioned(
              top: top,
              bottom: bottom,
              left: insets.left + 18,
              right: insets.right + 68,
              child: IgnorePointer(
                child: Center(
                  child: Material(
                    color: context.surface,
                    shape: const StadiumBorder(),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text(
                        'Karte wird geladen …',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          if (widget.badge != null)
            Positioned(
              top: top + (floating ? 1 : 10),
              left: insets.left + 14,
              child: widget.badge!,
            ),
          if (_failed)
            Positioned(
              top: top + (widget.badge == null ? 0 : 56),
              bottom: bottom,
              left: insets.left + 12,
              right: insets.right + 12,
              child: Center(child: _failureActions()),
            )
          else if (space >= 48) ...[
            Positioned(
              right: insets.right + 14,
              bottom: below ? bottom + 16 : bottom,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: availableHeight,
                  maxWidth: math.max(0, safeWidth - 28),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _mapControls(
                    sideBySide: sideBySide,
                    availableHeight: availableHeight,
                    separateLayers: separateLayers,
                    viewRows: viewRows,
                    vehicle: vehicle,
                    overview: overviewButton,
                  ),
                ),
              ),
            ),
            if (!widget.picking &&
                speedFits &&
                d.located &&
                d.estimatedPosition == null &&
                !d.reversing)
              Positioned(
                left: insets.left + 14,
                bottom: bottom,
                child: Flex(
                  mainAxisSize: MainAxisSize.min,
                  direction: stackLimit ? Axis.vertical : Axis.horizontal,
                  children: [
                    if (limit != null) _LimitSign(limit),
                    if (pair && bothFit) const SizedBox(width: 6, height: 6),
                    if ((limit == null || bothFit) && currentSpeed != null)
                      _Speed(currentSpeed.round()),
                  ],
                ),
              ),
          ],
          if (_ready)
            Positioned(
              key: ValueKey(_map),
              left: insets.left + (above || below ? 6 : left),
              right: insets.right + (below ? 6 : right),
              bottom:
                  bottom -
                  14 +
                  (above
                      ? 78
                      : below
                      ? 2
                      : 5),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: below ? 26 : double.infinity,
                  ),
                  child: MapAttribution(
                    key: ValueKey(_credit),
                    label: _credit,
                    persistent:
                        d.showSatellite ||
                        d.showTraffic && d.tomTom ||
                        d.routing.active != null,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

const _terrainData =
    '''* ArcticDEM terrain data DEM(s) were created from DigitalGlobe, Inc., imagery and funded under National Science Foundation awards 1043681, 1559691, and 1542736;
* Australia terrain data © Commonwealth of Australia (Geoscience Australia) 2017;
* Austria terrain data © offene Daten Österreichs – Digitales Geländemodell (DGM) Österreich;
* Canada terrain data contains information licensed under the Open Government Licence – Canada;
* Europe terrain data produced using Copernicus data and information funded by the European Union - EU-DEM layers;
* Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration
* Mexico terrain data source: INEGI, Continental relief, 2016;
* New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information New Zealand and the New Zealand Government (All rights reserved);
* Norway terrain data © Kartverket;
* United Kingdom terrain data © Environment Agency copyright and/or database right 2015. All rights reserved;
* United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data courtesy of the U.S. Geological Survey.''';

const _openMapTiles = 'https://openmaptiles.org/';
const _mapLicense = 'https://creativecommons.org/licenses/by/4.0/';
const _openFreeMap = 'https://openfreemap.org/';

/// Permanent access to the attribution and license links in route options.
void showMapCredits(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Kartendaten und Lizenzen',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  tooltip: 'Schließen',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final (label, description, url) in [
              ('© OpenMapTiles', 'Kartenschema', _openMapTiles),
              ('CC BY 4.0', 'Kartenschema und ausgewählte Luftbilder', _mapLicense),
              (credits, 'Kartendaten und Nutzungsbedingungen', copyrightUrl),
              ('OpenFreeMap', 'Kartenkacheln', _openFreeMap),
              (
                'Hamburg in 3D · LoD3.0-HH',
                'Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung · DL-DE/BY 2.0 · Geometrien und Farben bearbeitet, Fassaden ergänzt',
                'https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17',
              ),
              (
                'Gebäudeauswahl Hamburg',
                '© OpenStreetMap-Mitwirkende · Auszug von Geofabrik · ODbL 1.0',
                'https://github.com/nabil-2/priocar-app/tree/dev/tools/landmarks/region',
              ),
              (
                'Datenlizenz Deutschland',
                'Namensnennung 2.0',
                'https://www.govdata.de/dl-de/by-2-0',
              ),
              (
                'Verkehrslage Hamburg',
                'Freie und Hansestadt Hamburg, Behörde für Verkehr und Mobilitätswende · DL-DE/BY 2.0 · Darstellung angepasst',
                'https://suche.transparenz.hamburg.de/dataset/verkehrslage-hamburg17',
              ),
              (
                'Verkehrsaufkommen Köln',
                'Amt für Verkehrsmanagement Stadt Köln · DL-DE/Zero 2.0',
                'https://ckan.open.nrw.de/dataset/verkehrsaufkommen-stadt-koln-k',
              ),
              (
                'Bordeaux Métropole',
                'État du trafic · Licence Ouverte · Darstellung angepasst',
                'https://datahub.bordeaux-metropole.fr/explore/dataset/ci_trafi_l/',
              ),
              (
                'Nantes Métropole',
                'Fluidité des axes routiers · ODbL · Darstellung angepasst',
                'https://data.nantesmetropole.fr/explore/dataset/244400404_fluidite-axes-routiers-nantes-metropole/',
              ),
              (
                'Ajuntament de Barcelona',
                'Verkehr und Straßenabschnitte · CC BY 4.0 · Darstellung angepasst',
                'https://opendata-ajuntament.barcelona.cat/data/en/dataset/trams',
              ),
              (
                '© TomTom',
                'Optionale Traffic API · Verkehrsfluss im Vergleich zur freien Fahrt',
                'https://www.tomtom.com/legal/copyright/',
              ),
              (
                'NASA Earth Observatory · Blue Marble',
                'Topografie und Meerestiefen, August 2004',
                'https://science.nasa.gov/earth/earth-observatory/blue-marble-next-generation/base-topography-bathymetry/',
              ),
              (
                'NASA Earth Observatory · Black Marble',
                'Nachtlichter der Erde, VIIRS 2016',
                'https://science.nasa.gov/earth/earth-observatory/earth-at-night/maps/',
              ),
              (
                'Höhenmodell · Mapzen Terrain Tiles (AWS)',
                _terrainData,
                'https://registry.opendata.aws/terrain-tiles/',
              ),
              (
                'EOxCloudless · cloudless.eox.at',
                'EOxCloudless https://cloudless.eox.at by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2025) · CC BY-NC-SA 4.0',
                'https://cloudless.eox.at/license-non-commercial',
              ),
              ...aerialSources(DateTime.now().year),
              (
                'Datenlizenz Deutschland',
                'Namensnennung 2.0 · Luftbilder, Grenzen und Verkehrslage Hamburg',
                'https://www.govdata.de/dl-de/by-2-0',
              ),
            ])
              Semantics(
                link: true,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  title: Text(label),
                  subtitle: Text(description),
                  trailing: const Icon(Icons.open_in_new_rounded),
                  onTap: () => openLink(url),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class MapAttribution extends StatefulWidget {
  const MapAttribution({
    this.label,
    this.persistent = false,
    this.keepInfoButton = false,
    super.key,
  });
  final String? label;
  final bool persistent;
  final bool keepInfoButton;

  @override
  State<MapAttribution> createState() => _MapAttributionState();
}

class _MapAttributionState extends State<MapAttribution> {
  Timer? _timer;
  bool _fading = false;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    if (widget.persistent) return;
    _timer = Timer(
      const Duration(seconds: 5),
      () => setState(() => _fading = true),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) {
      if (!widget.keepInfoButton) return const SizedBox.shrink();
      return IconButton(
        tooltip: 'Kartendaten und Lizenzen',
        icon: const Icon(Icons.info_outline, size: 19),
        style: IconButton.styleFrom(
          backgroundColor: context.panel.withValues(alpha: .93),
        ),
        onPressed: () => showMapCredits(context),
      );
    }
    return IgnorePointer(
      ignoring: _fading,
      child: AnimatedOpacity(
        opacity: _fading ? 0 : 1,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOut,
        onEnd: () => setState(() => _hidden = true),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Material(
            color: context.panel.withValues(alpha: .93),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: DefaultTextStyle(
              style: TextStyle(fontSize: 11.5, color: context.primaryText),
              child: widget.label != null
                  ? InkWell(
                      onTap: () => showMapCredits(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        child: Text(widget.label!),
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (name, url) in const [
                          ('© OpenMapTiles', _openMapTiles),
                          ('© OpenStreetMap', copyrightUrl),
                        ]) ...[
                          if (url == copyrightUrl) const Text('·'),
                          Semantics(
                            link: true,
                            child: InkWell(
                              onTap: () => openLink(url),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 6,
                                ),
                                child: Text(name),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompassNeedle extends CustomPainter {
  const _CompassNeedle(this.south);
  final Color south;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2;
    canvas.translate(size.width / 2, size.height / 2);
    final paint = Paint()..color = south;
    void half(double y) => canvas.drawPath(
      Path()
        ..moveTo(-radius * .36, 0)
        ..lineTo(0, y)
        ..lineTo(radius * .36, 0)
        ..close(),
      paint,
    );
    half(radius);
    paint.color = const Color(0xffec4248);
    half(-radius);
    canvas.drawCircle(Offset.zero, 1.5, paint..color = Colors.white);
  }

  @override
  bool shouldRepaint(_CompassNeedle oldDelegate) => south != oldDelegate.south;
}

class _LimitSign extends StatelessWidget {
  const _LimitSign(this.value);
  final int value;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Kartenlimit $value km/h',
    excludeSemantics: true,
    child: Container(
      width: 52,
      height: 52,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xffd91f35), width: 5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x44041425),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '$value',
          style: const TextStyle(
            color: Colors.black,
            fontSize: 23,
            fontWeight: FontWeight.w800,
            height: 1,
          ),
        ),
      ),
    ),
  );
}

class _Speed extends StatelessWidget {
  const _Speed(this.kmh);
  final int kmh;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Aktuelles Tempo $kmh km/h',
    excludeSemantics: true,
    child: Material(
      color: context.surface,
      elevation: 4,
      shadowColor: const Color(0x70051d37),
      shape: const CircleBorder(),
      child: SizedBox.square(
        dimension: 60,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$kmh',
                    style: TextStyle(
                      color: context.primaryText,
                      fontWeight: FontWeight.w700,
                      fontSize: 26,
                      height: 1.05,
                      letterSpacing: -.65,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    'km/h',
                    style: TextStyle(
                      color: context.muted,
                      fontSize: 11,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
