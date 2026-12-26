import 'dart:async';

import 'package:flutter/foundation.dart';

import 'camera_feed.dart';
import 'camera_viewport.dart';
import 'cameras.dart';
import 'drive.dart';

/// Local catalogue for the main map. Camera movement, navigation and
/// destination markers belong to RoadScene. Only send overlay deltas here.
class VisibleCameras {
  VisibleCameras(this.drive, this._render) {
    _enabled = drive.showCameraSites;
    _direct = direct;
    drive.addListener(_changes);
  }

  final Drive drive;
  final void Function(Map<String, Object?>) _render;
  final status = ValueNotifier<String?>(null);
  bool get direct => drive.browseMobile;
  bool mounted = true;
  Future<CameraIndex?>? _catalog;
  Timer? _refresh, _expiry;
  DateTime? _mobile;
  CameraLayer? _fixed;
  String _source = '';
  bool _selecting = false;
  bool _again = false;
  int _request = 0;
  List<double>? _bounds;
  late bool _enabled, _direct;
  bool _globe = false;
  static const _zoomHint = 'Für Standorte in die Karte zoomen';

  void bounds(Object? args) {
    if (!mounted) return;
    if (args == null) {
      // The native globe covers the flat map. Invalidate in-flight reads
      // before removing its count and any expiring mobile reports.
      _globe = true;
      _bounds = null;
      _request++;
      _forgetMobile();
      _refresh?.cancel();
      if (_enabled) _paint(_zoomHint, null);
      return;
    }
    if (args is! List ||
        args.length != 5 ||
        args.any((x) => x is! num || !x.isFinite)) {
      return;
    }
    final region = [for (final value in args.cast<num>()) value.toDouble()];
    if (region[0] < -90 ||
        region[2] > 90 ||
        region[0] > region[2] ||
        region[4] < 0 ||
        region[4] > 30) {
      return;
    }
    _globe = false;
    _bounds = region;
    if (_enabled) unawaited(_select());
  }

  bool _available = true;

  void available(bool value) {
    if (_available == value) return;
    _available = value;
    _changes();
  }

  void _changes() {
    final enabled = _available && drive.showCameraSites;
    if (_direct == direct && _enabled == enabled) {
      if (_mobile != null && !RouteCameraData.fresh(_mobile, drive.now)) {
        _expire();
      }
      return;
    }
    _enabled = enabled;
    _direct = direct;
    _forgetMobile();
    _refresh?.cancel();
    _request++;
    if (!_enabled) _catalog = null;
    _paint(_globe && _enabled ? _zoomHint : null, null);
    if (_enabled) unawaited(_select());
  }

  void dispose() {
    if (!mounted) return;
    mounted = false;
    _request++;
    drive.removeListener(_changes);
    _forgetMobile();
    _refresh?.cancel();
    status.dispose();
  }

  void _paint(String? message, CameraLayer? layer) {
    status.value = message;
    _render({'cameraPins': layer?.pins ?? const [], 'cameraDots': layer?.dots});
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
    _paint('$_source · $label$mobile', layer);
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
    if (!mounted || !_enabled || region == null) return;
    _refresh?.cancel();
    final request = ++_request;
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
        _paint('Standorte nicht verfügbar', null);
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
      _paint('Standorte nicht verfügbar', null);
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
}
