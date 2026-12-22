import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'drive.dart';
import 'google_messages.dart';
import 'maneuver.dart';
import 'map.dart';
import 'road_scene.dart';
import 'route.dart';
import 'sheets.dart';

enum GuidanceResult { done, standard }

/// Each platform view owns one route. Only an explicit start can incur a
/// destination request. Widget rebuilds, GPS and pin changes never start one.
class GoogleSession {
  GoogleSession(this.channel, this.onGuiding, this.onEnded, {this.onPath});

  final MethodChannel channel;
  final VoidCallback onGuiding;
  double? departureSeconds;
  final ValueChanged<Float64List?>? onPath;
  final ValueChanged<String> onEnded;
  bool _requested = false, _guiding = false;
  bool _ended = false;
  bool _disposed = false;

  void _end(String reason) {
    if (_ended || _disposed) return;
    _ended = true;
    onEnded(reason);
  }

  Future<void> start(Place goal) async {
    if (_disposed || _requested) return;
    _requested = true;
    channel.setMethodCallHandler((call) async {
      if (_disposed || _ended) return;
      if (call.method == 'guiding' && !_guiding) {
        _guiding = true;
        final duration = call.arguments;
        if (duration is num &&
            duration.isFinite &&
            duration > 0 &&
            duration <= 86400) {
          departureSeconds = duration.toDouble();
        }
        onGuiding();
      }
      if (call.method == 'path') onPath?.call(call.arguments as Float64List?);
      if (call.method == 'ended') {
        _end(
          call.arguments is String ? call.arguments as String : 'unavailable',
        );
      }
    });
    try {
      final accepted = await channel.invokeMethod<bool>('start', {
        'lat': goal.point.latitude,
        'lon': goal.point.longitude,
        'title': goal.originalName ?? goal.name,
      });
      if (accepted != true) _end('unavailable');
    } on Exception {
      _end('unavailable');
    }
  }

  Future<void> pins(Object? updates) async {
    if (_disposed || _ended || updates == null) return;
    try {
      await channel.invokeMethod<void>('pins', updates);
    } on Exception {
      // The platform view may already be detached.
    }
  }

  Future<void> close() async {
    if (_disposed) return;
    _disposed = true;
    channel.setMethodCallHandler(null);
    if (_ended || !_requested) return;
    try {
      await channel.invokeMethod<void>('stop');
    } on Exception {
      // Native dispose performs the same cleanup if the page has popped.
    }
  }
}

class GoogleGuidance extends StatefulWidget {
  GoogleGuidance(Drive drive, Place goal, {super.key})
    : selection = PhoneDestination(drive, goal);
  const GoogleGuidance.preview(this.selection, {super.key});
  final PhoneDestination selection;
  Drive get drive => selection.drive;
  Place get goal => selection.goal;

  @override
  State<GoogleGuidance> createState() => _GoogleGuidanceState();
}

class _GoogleGuidanceState extends State<GoogleGuidance> {
  final _scene = RoadScene();
  GoogleSession? _session;
  bool _guiding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.drive.addListener(_pins);
  }

  void _attach(int id) {
    if (!mounted || _session != null) return;
    final session = GoogleSession(
      MethodChannel('priocar/guide/$id'),
      () {
        if (!mounted ||
            _error != null ||
            ModalRoute.isCurrentOf(context) != true) {
          return;
        }
        widget.selection.started();
        widget.drive.sdkStarted(_session?.departureSeconds);
        setState(() => _guiding = true);
      },
      (reason) {
        if (!mounted) return;
        widget.drive.sdkEnded(arrived: reason == 'arrived');
        widget.drive.guidancePath(null);
        if (reason == 'closed' || reason == 'arrived') {
          if (ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context, GuidanceResult.done);
          }
        } else {
          setState(() => _error = googleMessage(reason));
        }
      },
      onPath: widget.drive.guidancePath,
    );
    _session = session;
    unawaited(session.start(widget.goal));
    _pins();
  }

  void _pins() {
    final session = _session;
    if (session == null || _error != null) return;
    // The SDK handles position, camera and the route. Only local overlays
    // are sent through this channel. No second route is requested from OSRM.
    final frame = _scene.frame(widget.drive, null);
    if (frame != null) unawaited(session.pins(frame['pins']));
  }

  @override
  void dispose() {
    widget.drive.removeListener(_pins);
    unawaited(_session?.close());
    super.dispose();
  }

  Widget _failure(String message) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.route_outlined, size: 44, color: gold),
          const SizedBox(height: 12),
          const Text(
            'Google-Navigation',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 21),
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: () {
              if (!widget.selection.opening) {
                Navigator.pop(context, GuidanceResult.standard);
              }
            },
            icon: const Icon(Icons.directions),
            label: const Text('Standardroute berechnen'),
          ),
          const Text(
            'Start und Ziel gehen an OSRM / FOSSGIS.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          TextButton(
            onPressed: () => widget.selection.openMaps(context),
            child: const Text('In Google Maps starten'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Zurück'),
          ),
        ],
      ),
    ),
  );

  Widget _footer() {
    final d = widget.drive;
    final a = d.approach;
    final warning = d.warning;
    final phase = d.current?.last.phase;
    final estimate = d.phoneEstimate;
    return Material(
      color: surface,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Navigation beenden',
            onPressed: () => Navigator.pop(context, GuidanceResult.done),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(2, 8, 12, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!_guiding)
                    const Text('Google berechnet die Route …')
                  else if (a != null) ...[
                    Row(
                      children: [
                        Icon(Icons.traffic, size: 18, color: phaseColor(phase)),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${meters(a.meters)} · ${phaseLabel(d, phase)}',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: phaseColor(phase),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              estimate.displayedSpeed ?? '',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: estimate.speedColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    estimate.detailText,
                  ] else if (warning == null)
                    Text(
                      widget.goal.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (warning != null)
                    Text(
                      '${meters(warning.meters)} · ${warning.camera.label} · ${d.street}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: gold),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: _error != null
          ? _failure(_error!)
          : Column(
              children: [
                Expanded(
                  child: GoogleSurface(
                    type: 'priocar/guidance',
                    ready: _attach,
                    failed: () =>
                        setState(() => _error = googleMessage('unavailable')),
                  ),
                ),
                if (!_guiding) const LinearProgressIndicator(),
                ListenableBuilder(
                  listenable: widget.drive,
                  builder: (_, _) => _footer(),
                ),
              ],
            ),
    ),
  );
}
