import 'dart:async';

import 'package:flutter/foundation.dart' show Factory, compute;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera_feed.dart';
import 'camera_viewport.dart';
import 'cameras.dart';
import 'design.dart';
import 'drive.dart';
import 'map.dart' show MapAttribution, showMapCredits;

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
  bool get direct => drive.browseMobile;
  String? get pause =>
      drive.canBrowseCameraMap ? null : 'Nur im Stand verfügbar';
  MethodChannel? _map;
  bool? _night;
  Future<CameraIndex?>? _catalog;
  Timer? _timeout, _refresh, _expiry;
  String? _paused;
  DateTime? _mobile;
  CameraLayer? _fixed;
  String _source = '';
  bool _selecting = false;
  bool _again = false;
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
    if (!_visible) _catalog = null;
    _render({'pins': const [], 'cameraDots': null});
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

  Future<void> _render(Map<String, Object?> frame) => _send('render', frame);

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

  void _display(CameraLayer layer) {
    final count = layer.total;
    final label = count == 1 ? '1 Standort' : '$count Standorte';
    final mobile = layer.mobile > 0
        ? ' · ${layer.mobile} mobil'
        : direct
        ? ' · nur fest'
        : '';
    _show('$_source · $label$mobile', layer);
  }

  void _show(String status, [CameraLayer? layer]) {
    setState(() => _status = status);
    _render({'pins': layer?.pins ?? const [], 'cameraDots': layer?.dots});
  }

  Future<CameraIndex?> _readOsm() async {
    try {
      return await drive.fixedCameraCatalog();
    } catch (_) {
      // Flutter asset lookup and JSON schema errors can both be Errors.
      // Recover at the source so a failed read cannot poison the other one.
      return null;
    }
  }

  Future<CameraMapData?> _readLocal(List<double> bounds) async {
    if (!drive.supportsDirect) return null;
    try {
      return await drive.cameraMapLookup(bounds);
    } catch (_) {
      return null;
    }
  }

  // At most one expensive overview is built at a time. While the map is
  // moving, discard superseded results and retain only the last viewport.
  Future<void> _select() async {
    final region = _bounds;
    if (!_visible || _failed || region == null) return;
    _refresh?.cancel();
    final request = ++_request;
    if (_paused case final reason?) {
      _forgetMobile();
      _show(reason);
      return;
    }
    if (_selecting) {
      _again = true;
      return;
    }
    _selecting = true;
    var poll = true;
    try {
      final (index, local) = await (
        _catalog ??= _readOsm(),
        _readLocal(region.sublist(0, 4)),
      ).wait;
      if (!mounted || request != _request) return;
      if (index == null) _catalog = null;
      // Static catalogues never change on their own. Avoid reloading an
      // entire country every 30 seconds when there are no live updates.
      poll = direct || index == null || (drive.supportsDirect && local == null);
      if (index == null && local == null) {
        _forgetMobile();
        _show('Standorte nicht verfügbar');
        return;
      }
      final input = (
        osm: cameraCoordinates(index, region),
        local: local,
        region: region,
      );
      final size =
          input.osm.length +
          (local?.fixed.length ?? 0) +
          (local?.reports?.length ?? 0);
      final view = size > 2000
          ? await compute(cameraSites, input)
          : cameraSites(input);
      if (!mounted || request != _request) return;
      _forgetMobile();
      _source = [
        if (index != null) 'OpenStreetMap',
        if (local != null) 'Blitzer.de',
      ].join(' + ');
      if (drive.supportsDirect && local == null) {
        _source += ' · Blitzer.de nicht verfügbar';
      }
      if (index == null) _source += ' · OpenStreetMap nicht verfügbar';
      final now = drive.now;
      if (direct &&
          view.all.mobile > 0 &&
          RouteCameraData.fresh(local?.mobile, now)) {
        _mobile = local!.mobile;
        _fixed = view.fixed;
        _expiry = Timer(local.expires!.difference(now), _expire);
        _display(view.all);
      } else {
        _display(view.fixed);
      }
    } on Exception {
      if (!mounted || request != _request) return;
      _catalog = null;
      _forgetMobile();
      _show('Standorte nicht verfügbar');
    } finally {
      _selecting = false;
      if (mounted && _again) {
        _again = false;
        unawaited(_select());
      } else if (mounted && request == _request && (poll || _catalog == null)) {
        _refresh = Timer(const Duration(seconds: 30), _select);
      }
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
              _status,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    ),
  );
}
