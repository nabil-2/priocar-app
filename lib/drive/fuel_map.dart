import 'dart:async';

import 'package:flutter/foundation.dart' show Factory, mapEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'design.dart';
import 'map.dart' show MapAttribution;

typedef StationPin = ({LatLng point, String label});

/// Independent viewport for an explicit area search. IDs outlive changes
/// of grade and selection, but never refer to a station in a new response.
class FuelMap extends StatefulWidget {
  const FuelMap({
    super.key,
    required this.center,
    required this.pins,
    required this.selected,
    required this.onSelect,
    required this.onCenter,
    required this.onMoving,
  });

  final LatLng center;
  final Map<int, StationPin> pins;
  final int? selected;
  final ValueChanged<int> onSelect;
  final ValueChanged<LatLng> onCenter;
  final VoidCallback onMoving;

  @override
  State<FuelMap> createState() => FuelMapState();
}

class FuelMapState extends State<FuelMap> {
  MethodChannel? _map;
  bool _failed = false;
  int _revision = 0;
  // Night mode rebuilds the native view. Restore the last settled viewport.
  double _zoom = 10.4;
  Timer? _timeout;

  Map<String, Object> _position(LatLng p, double zoom) => {
    'lat': p.latitude,
    'lon': p.longitude,
    'zoom': zoom,
  };

  LatLng? _point(Object? raw) {
    if (raw case [
      double lat,
      double lon,
    ] when lat.abs() <= 85.1 && lon.abs() <= 180) {
      return LatLng(lat, lon);
    }
    return null;
  }

  /// A tap during a drag must never send an older, unseen centre.
  Future<LatLng?> center() async {
    if (_failed) return widget.center;
    return _point(await _send('center', null));
  }

  void move(LatLng point, {double zoom = 13}) =>
      unawaited(_send('move', _position(point, zoom)));

  void _detach() {
    _timeout?.cancel();
    _map?.setMethodCallHandler(null);
    _map = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  void _fail(MethodChannel map) {
    if (!mounted || !identical(map, _map)) return;
    _detach();
    setState(() => _failed = true);
  }

  Future<Object?> _send(String method, Object? args) async {
    final map = _map;
    if (map == null) return null;
    try {
      final result = await map.invokeMethod<Object>(method, args);
      if (identical(map, _map)) return result;
    } on Exception {
      _fail(map);
    }
    return null;
  }

  void _attach(int id) {
    if (!mounted) return;
    _detach();
    final map = _map = MethodChannel('priocar/fuel-map/$id');
    _timeout = Timer(const Duration(seconds: 18), () => _fail(map));
    map.setMethodCallHandler((call) async {
      if (!mounted || !identical(map, _map)) return;
      final data = call.arguments;
      switch (call.method) {
        case 'failed':
          _fail(map);
        case 'moving':
          widget.onMoving();
        case 'idle':
          if (data case [
            double lat,
            double lon,
            double zoom,
          ] when lat.abs() <= 85.1 && lon.abs() <= 180 && zoom.isFinite) {
            _timeout?.cancel();
            _zoom = zoom.clamp(2.0, 19.0);
            widget.onCenter(LatLng(lat, lon));
          }
        case 'select':
          if (data is int && widget.pins.containsKey(data)) {
            widget.onSelect(data);
          }
      }
    });
    _render();
  }

  @override
  void didUpdateWidget(FuelMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected ||
        !mapEquals(widget.pins, oldWidget.pins)) {
      _render();
    }
  }

  void _render() {
    unawaited(
      _send('pins', [
        for (final entry in widget.pins.entries)
          [
            entry.key,
            entry.value.point.latitude,
            entry.value.point.longitude,
            entry.value.label,
            entry.key == widget.selected,
          ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => _failed
      ? Center(
          child: TextButton.icon(
            onPressed: () => setState(() {
              _failed = false;
              _revision++;
            }),
            icon: const Icon(Icons.refresh),
            label: const Text('Karte neu laden'),
          ),
        )
      : Stack(
          fit: StackFit.expand,
          children: [
            AndroidView(
              key: ValueKey((_revision, context.night)),
              viewType: 'priocar/fuel-map',
              creationParamsCodec: const StandardMessageCodec(),
              creationParams: {
                ..._position(widget.center, _zoom),
                'night': context.night,
              },
              gestureRecognizers: {
                Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
              },
              onPlatformViewCreated: _attach,
            ),
            const Positioned(
              bottom: 4,
              left: 6,
              right: 6,
              child: Align(
                alignment: Alignment.centerLeft,
                child: MapAttribution(persistent: true),
              ),
            ),
          ],
        );
}
