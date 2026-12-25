import 'dart:async';

import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'camera_feed.dart';
import 'cameras.dart';
import 'design.dart';
import 'drive.dart';
import 'map.dart' show MapAttribution, showMapCredits;

/// A bounded selection prevents tens of thousands of animated symbols at
/// regional zooms. Show every site as soon as the viewport is small enough.
({int total, List<Camera> sites}) cameraSites(
  Iterable<Camera> rows,
  List<double> bounds,
) {
  final points = <LatLng, Camera>{};
  for (final item in rows) {
    if (item.mobile || !points.containsKey(item.point)) {
      points[item.point] = item;
    }
  }
  if (points.length <= 240) {
    return (total: points.length, sites: points.values.toList());
  }
  final [south, west, north, east] = bounds;
  final width = (east - west).abs() >= 360 ? 360.0 : (east - west) % 360;
  final cells = <int, Camera>{};
  for (final camera in points.values) {
    final p = camera.point;
    final x = width == 0
        ? 0
        : (((p.longitude - west) % 360) * 15 / width).floor().clamp(0, 14);
    final y = north == south
        ? 0
        : ((p.latitude - south) * 16 / (north - south)).floor().clamp(0, 15);
    cells.putIfAbsent(15 * y + x, () => camera);
  }
  return (total: points.length, sites: cells.values.toList());
}

/// A separate, non-following map. It never starts navigation or changes the
/// car markers and alerts on the driving display.
class CameraMapPage extends StatefulWidget {
  const CameraMapPage(this.drive, {super.key});
  final Drive drive;
  @override
  State<CameraMapPage> createState() => _CameraMapPageState();
}

class _CameraMapPageState extends State<CameraMapPage> {
  Drive get drive => widget.drive;
  bool get direct => drive.cameraMode == CameraMode.direct;
  String? get pause => !drive.canBrowseCameraMap
      ? 'Nur im Stand verfügbar'
      : direct
      ? drive.directCameraPause
      : null;
  MethodChannel? _map;
  bool? _night;
  Future<CameraIndex>? _catalog;
  Timer? _timeout, _refresh, _expiry;
  String? _paused;
  DateTime? _mobile;
  ({int total, List<Camera> sites})? _fixed;
  bool _ready = false, _failed = false;
  int _revision = 0, _request = 0;
  List<double>? _bounds;
  String _status = 'Standorte werden geladen …';
  late bool _visible, _direct;

  @override
  void initState() {
    super.initState();
    _direct = direct;
    _paused = pause;
    _visible = drive.visible;
    drive.addListener(_changes);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final night = context.night;
    if (night == _night) return;
    _night = night;
    if (_map != null) unawaited(_send('appearance', night));
  }

  void _changes() {
    final paused = pause;
    if (_direct == direct && _visible == drive.visible && _paused == paused) {
      if (_mobile != null && !RouteCameraData.fresh(_mobile, drive.now)) {
        _expire();
      }
      return;
    }
    _forgetMobile();
    _paused = paused;
    _direct = direct;
    _visible = drive.visible;
    _refresh?.cancel();
    _request++;
    if (!_visible || _direct) _catalog = null;
    _render({'pins': const []});
    if (_visible) _select();
  }

  @override
  void dispose() {
    drive.removeListener(_changes);
    _forgetMobile();
    _timeout?.cancel();
    _refresh?.cancel();
    _map?.setMethodCallHandler(null);
    super.dispose();
  }

  void _attach(int id) {
    if (!mounted) return;
    final map = MethodChannel('priocar/road/$id');
    _map?.setMethodCallHandler(null);
    _map = map;
    _timeout?.cancel();
    _timeout = Timer(const Duration(seconds: 18), () => _failure(map));
    map.setMethodCallHandler((call) async {
      if (!mounted || map != _map) return;
      if (call.method == 'loaded') {
        _timeout?.cancel();
        setState(() {
          _ready = true;
          _failed = false;
        });
      } else if (call.method == 'failed') {
        _failure(map);
      } else if (call.method == 'bounds') {
        final args = call.arguments;
        if (args is! List ||
            args.length != 5 ||
            args.any((x) => x is! num || !x.isFinite)) {
          return;
        }
        _bounds = [for (final value in args.cast<num>()) value.toDouble()];
        _select();
      }
    });
    _center(false);
  }

  void _center(bool animate) {
    final origin = drive.here ?? hamburg;
    _render({
      'camera': [
        origin.latitude,
        origin.longitude,
        12.5,
        0.0,
        0.0,
        false,
        animate,
      ],
      'buildings3d': false,
      'performanceMode': drive.performanceMode,
    });
  }

  void _failure(MethodChannel map) {
    if (!mounted || map != _map) return;
    _timeout?.cancel();
    _refresh?.cancel();
    map.setMethodCallHandler(null);
    _map = null;
    _bounds = null;
    _request++;
    _forgetMobile();
    setState(() {
      _ready = false;
      _failed = true;
      _status = 'Karte nicht verfügbar';
    });
  }

  Future<void> _render(Map<String, Object> frame) => _send('render', frame);

  Future<void> _send(String method, Object value) async {
    final map = _map;
    if (map == null) return;
    try {
      await map.invokeMethod<void>(method, value);
    } on PlatformException {
      _failure(map);
    } on MissingPluginException {
      _failure(map);
    }
  }

  void _forgetMobile() {
    _expiry?.cancel();
    _mobile = null;
    _fixed = null;
  }

  void _expire() {
    final fixed = _fixed;
    _forgetMobile();
    if (mounted && fixed != null) _display(fixed);
  }

  void _display(({int total, List<Camera> sites}) selection) {
    final count = selection.total;
    final label = count == 1 ? '1 Standort' : '$count Standorte';
    _show(
      selection.sites.length < count ? '$label · Für Details zoomen' : label,
      selection.sites,
    );
  }

  void _show(String status, [List<Camera> sites = const []]) {
    setState(() => _status = status);
    _render({
      'pins': [
        for (final c in sites)
          [
            'cam${c.point.latitude},${c.point.longitude}',
            c.point.latitude,
            c.point.longitude,
            c.mobile ? 'mobile' : 'camera',
            1,
            0.0,
          ],
      ],
    });
  }

  Future<void> _select() async {
    final region = _bounds;
    if (!_visible || _failed || region == null) return;
    _refresh?.cancel();
    final request = ++_request;
    final [south, west, north, east, zoom] = region;
    final bounds = region.sublist(0, 4);
    if (_paused case final reason?) {
      _forgetMobile();
      _show(reason);
      return;
    }
    if (zoom < (direct ? 9 : 6)) {
      _forgetMobile();
      _show('Für Standorte näher heranzoomen');
      return;
    }
    try {
      Iterable<Camera> rows;
      if (direct) {
        // Use the already-authorized local cache. No synthetic GPS fixes
        // or remote requests for a location being browsed.
        double wrap(double x) => (x + 180) % 360 - 180;
        final local = await drive.routeCameraLookup([
          south,
          wrap(west),
          north,
          wrap(east),
        ], refresh: false);
        if (!mounted || request != _request) return;
        _forgetMobile();
        if (pause case final reason?) {
          _show(reason);
          return;
        }
        _refresh = Timer(const Duration(seconds: 30), _select);
        if (local == null) {
          _show(drive.sourceStatus);
          return;
        }
        final now = drive.now;
        final fixed = local.rows.where((c) => !c.mobile);
        if (RouteCameraData.fresh(local.mobile, now) &&
            local.rows.any((c) => c.mobile)) {
          // A report may expire between polls, even while a refresh is
          // awaiting the device. Restore any fixed marker at the same site.
          _mobile = local.mobile;
          _fixed = cameraSites(fixed, bounds);
          _expiry = Timer(local.expires!.difference(now), _expire);
          rows = local.rows;
        } else {
          rows = fixed;
        }
      } else {
        final index = await (_catalog ??= drive.fixedCameraCatalog());
        if (!mounted || request != _request) return;
        rows = index.inBounds(south, west, north, east);
      }
      _display(cameraSites(rows, bounds));
    } on Exception {
      if (!mounted || request != _request) return;
      _catalog = null;
      _forgetMobile();
      _show('Standorte nicht verfügbar');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Blitzer auf Karte'),
      actions: [
        IconButton(
          tooltip: 'Zentrieren',
          onPressed: _failed ? null : () => _center(true),
          icon: const Icon(Icons.my_location),
        ),
        IconButton(
          tooltip: 'Kartendaten und Lizenzen',
          onPressed: () => showMapCredits(context),
          icon: const Icon(Icons.info_outline),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!_failed)
                  AndroidView(
                    key: ValueKey(_revision),
                    viewType: 'priocar/road',
                    creationParamsCodec: const StandardMessageCodec(),
                    creationParams: {
                      'night': context.night,
                      'watchBounds': true,
                    },
                    gestureRecognizers: {
                      Factory<EagerGestureRecognizer>(
                        EagerGestureRecognizer.new,
                      ),
                    },
                    onPlatformViewCreated: _attach,
                  ),
                if (_ready)
                  const Positioned(
                    bottom: 8,
                    right: 8,
                    left: 8,
                    child: Center(child: MapAttribution()),
                  ),
                if (_failed)
                  Center(
                    child: FilledButton(
                      onPressed: () => setState(() {
                        _failed = false;
                        _status = 'Standorte werden geladen …';
                        _revision++;
                      }),
                      child: const Text('Karte neu laden'),
                    ),
                  )
                else if (!_ready)
                  const Center(child: CircularProgressIndicator()),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              "${direct ? 'Blitzer.de' : 'OpenStreetMap'} · $_status",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    ),
  );
}
