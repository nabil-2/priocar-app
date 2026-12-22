import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:priobike/maps_share/resolve.dart';

export 'package:priobike/maps_share/resolve.dart' show MapsDestination;

/// Deliver raw shares immediately. The screen owns cancellation when the user
/// picks a different destination while a short link is still resolving.
abstract final class MapsShare {
  static const _channel = EventChannel('priocar/maps_share');

  static final Stream<String> incoming =
      kIsWeb || defaultTargetPlatform != TargetPlatform.android
      ? const Stream<String>.empty()
      : _channel.receiveBroadcastStream().cast<String>();

  static Future<MapsDestination?> resolve(String text) =>
      resolveMapsShare(text);
}
