import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:url_launcher/url_launcher.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive.dart';
import 'places.dart';
import 'road_scene.dart';
import 'route.dart';
import 'sheets.dart';
import 'signals.dart';

String meters(double m) => m >= 1000
    ? '${(m / 1000).toStringAsFixed(1).replaceFirst('.', ',')} km'
    : '${m.round()} m';

Color phaseColor(Phase? p) => switch (p) {
  Phase.red => const Color(0xffff7774),
  Phase.green => mint,
  Phase.amber || Phase.prepare || Phase.flashing => gold,
  _ => muted,
};

IconData turnIcon(RouteProgress? path) {
  if (path == null || path.offRoute) return Icons.route_rounded;
  if (path.meters < 20) return Icons.flag_rounded;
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
/// The user explicitly sends only the selected destination, never a camera.
Uri navigationLink(LatLng p) => Uri.https('www.google.com', '/maps/dir/', {
  'api': '1',
  'destination': '${p.latitude},${p.longitude}',
  'travelmode': 'driving',
  'dir_action': 'navigate',
});

/// A selection survives SDK retries and switching to another route provider.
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
      handedOff = await openGoogleMaps(context, goal);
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
          : (v) => setState(() => selected.tripBeforeMaps = v == true),
    );
  }
}

Future<bool> openGoogleMaps(BuildContext context, Place goal) async {
  try {
    if (await launchUrl(
      navigationLink(goal.point),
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

/// The SDK can insert a SurfaceView asynchronously, after Flutter chooses a
/// composition mode. Keep Google's views in Android's native view hierarchy.
class GoogleSurface extends StatelessWidget {
  const GoogleSurface({
    super.key,
    required this.type,
    required this.ready,
    required this.failed,
  });
  final String type;
  final ValueChanged<int> ready;
  final VoidCallback failed;

  @override
  Widget build(BuildContext context) => PlatformViewLink(
    viewType: type,
    surfaceFactory: (_, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      gestureRecognizers: {
        Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
      },
      hitTestBehavior: PlatformViewHitTestBehavior.opaque,
    ),
    onCreatePlatformView: (params) {
      final controller = PlatformViewsService.initExpensiveAndroidView(
        id: params.id,
        viewType: type,
        layoutDirection: Directionality.of(context),
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: const {'google': true},
        onFocus: () => params.onFocusChanged(true),
      );
      controller.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
      controller.addOnPlatformViewCreatedListener(ready);
      unawaited(
        controller.create().catchError((Object _) {
          if (context.mounted) failed();
        }),
      );
      return controller;
    },
  );
}

class RoadMap extends StatefulWidget {
  final Place? pending;
  final Drive drive;
  final ValueChanged<Place> choose;
  const RoadMap(this.drive, this.choose, {this.pending, super.key});
  @override
  State<RoadMap> createState() => _RoadMapState();
}

class _RoadMapState extends State<RoadMap> {
  Drive get d => widget.drive;
  final scene = RoadScene();
  MethodChannel? _map;
  Timer? _timeout;
  bool _failed = false;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    d.addListener(_send);
  }

  @override
  void didUpdateWidget(RoadMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (d != oldWidget.drive) {
      oldWidget.drive.removeListener(_send);
      d.addListener(_send);
      scene.reset();
    }
    if (widget.pending != oldWidget.pending || d != oldWidget.drive) _send();
  }

  void _detach() {
    _timeout?.cancel();
    _map?.setMethodCallHandler(null);
    _map = null;
  }

  @override
  void dispose() {
    d.removeListener(_send);
    _detach();
    super.dispose();
  }

  void _attach(int id) {
    if (!mounted) return;
    _detach();
    scene.reset();
    final map = MethodChannel('priocar/road/$id');
    _map = map;
    _timeout = Timer(const Duration(seconds: 18), () => _failure(map));
    map.setMethodCallHandler((call) async {
      if (!mounted || map != _map) return;
      switch (call.method) {
        case 'gesture':
          if (scene.follow) setState(scene.explore);
        case 'choose':
          final List point = call.arguments;
          widget.choose(Place('Kartenpunkt', LatLng(point[0], point[1])));
        case 'failed':
          _failure(map);
        case 'loaded':
          _timeout?.cancel();
          if (_failed) setState(() => _failed = false);
      }
    });
    _send();
  }

  void _failure(MethodChannel map) {
    if (mounted && _map == map && !_failed) setState(() => _failed = true);
  }

  Future<void> _send() async {
    final map = _map;
    if (map == null || !mounted || !d.visible) return;
    final change = scene.frame(d, widget.pending);
    if (change == null) return;
    try {
      await map.invokeMethod<void>('render', change);
    } on PlatformException {
      _failure(map);
    } on MissingPluginException {
      _failure(map);
    }
  }

  void _center({bool toggle = false}) {
    setState(() => scene.recenter(toggle: toggle));
    _send();
  }

  Widget _button({
    required String label,
    required Widget child,
    required VoidCallback tap,
  }) => Material(
    color: Colors.white,
    elevation: 3,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: label,
      onPressed: tap,
      color: ink,
      iconSize: 24,
      icon: child,
    ),
  );

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (d.googleMap)
        GoogleSurface(
          key: ValueKey(_revision),
          type: 'priocar/road',
          ready: _attach,
          failed: () => setState(() => _failed = true),
        )
      else
        AndroidView(
          key: ValueKey(_revision),
          viewType: 'priocar/road',
          gestureRecognizers: {
            Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
          },
          onPlatformViewCreated: _attach,
        ),
      if (!d.googleMap)
        Positioned(
          left: 0,
          bottom: 0,
          right: 0,
          child: ColoredBox(
            color: Colors.white.withValues(alpha: .90),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (name, url) in const [
                  ('OpenFreeMap', 'https://openfreemap.org/'),
                  ('© OpenMapTiles', 'https://openmaptiles.org/'),
                  ('© OpenStreetMap', copyrightUrl),
                ])
                  Flexible(
                    child: InkWell(
                      onTap: () => openLink(url),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            name,
                            style: const TextStyle(fontSize: 11, color: ink),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      if (_failed)
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (d.googleMap)
                FilledButton.icon(
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Standardkarte verwenden'),
                  onPressed: () => d.configureGoogle('disable'),
                ),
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
        ),
      Positioned(
        top: 12,
        right: 12,
        child: _button(
          label: scene.northUp ? 'In Fahrtrichtung neigen' : 'Nordansicht',
          child: Text(
            scene.northUp ? '3D' : '2D',
            style: const TextStyle(fontWeight: FontWeight.w800, color: ink),
          ),
          tap: () => _center(toggle: true),
        ),
      ),
      Positioned(
        right: 12,
        bottom: 32,
        child: _button(
          label: 'Zentrieren',
          child: Icon(
            scene.follow ? Icons.navigation_rounded : Icons.my_location,
            color: scene.follow ? const Color(0xff1261df) : ink,
          ),
          tap: _center,
        ),
      ),
      if (d.located)
        Positioned(
          top: 12,
          left: 12,
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 3,
            child: SizedBox.square(
              dimension: 62,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  children: [
                    Text(
                      d.kmh.round().toString(),
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 27,
                        height: 1,
                      ),
                    ),
                    const Text(
                      'km/h',
                      style: TextStyle(color: Color(0xff43576a), fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
