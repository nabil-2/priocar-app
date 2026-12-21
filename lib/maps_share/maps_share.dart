import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:priobike/maps_share/resolve.dart';

export 'package:priobike/maps_share/resolve.dart' show MapsDestination;

/// Listen after the routing UI is ready. A null event means there was no
/// reliable destination in a share, so the existing route should be retained.
abstract final class MapsShare {
  static const _channel = EventChannel('priocar/maps_share');

  static final Stream<MapsDestination?> destinations =
      kIsWeb || defaultTargetPlatform != TargetPlatform.android
      ? const Stream<MapsDestination?>.empty()
      : _channel.receiveBroadcastStream().cast<String>().asyncMap(resolve);

  static Future<MapsDestination?> resolve(String text) =>
      resolveMapsShare(text);
}
