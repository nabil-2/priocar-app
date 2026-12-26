import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Record exactly what is sent over the production Android map channel.
class PreviewPlatform {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channels = <MethodChannel>[];
  final frames = <Map>[];
  final night = <bool>[];
  List<double>? centre;
  int picks = 0;

  Future<void> send(String event, [Object? value]) async {
    final channel = channels.last;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(MethodCall(event, value)),
      (data) => channel.codec.decodeEnvelope(data!),
    );
  }

  void install() {
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      final args = call.arguments;
      if (call.method == 'resize') {
        return {'width': args['width'], 'height': args['height']};
      }
      if (call.method != 'create') return null;
      expect(args['viewType'], 'priocar/road');
      final channel = MethodChannel("priocar/road/${args['id']}");
      channels.add(channel);
      messenger.setMockMethodCallHandler(channel, (event) async {
        if (event.method == 'pickCentre') {
          picks++;
          return centre;
        }
        if (event.method == 'render') frames.add(event.arguments as Map);
        if (event.method == 'appearance') night.add(event.arguments as bool);
        return null;
      });
      return 1;
    });
  }

  void remove() {
    for (final channel in [SystemChannels.platform_views, ...channels]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    channels.clear();
    centre = null;
    picks = 0;
    frames.clear();
    night.clear();
  }
}
