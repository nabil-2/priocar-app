import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// One Hamburg primary-signal subscription. An empty map once at SUBACK
/// means the lane is subscribed but no change has arrived yet. It is not
/// an observation and must never extend the lifetime of a previous phase.
/// The caller checks timestamps and handles reconnection on stream end.
Stream<Map<String, dynamic>> hamburgSignalChanges(int stream) {
  if (stream <= 0) return const Stream.empty();
  final topic = 'v1.1/Datastreams($stream)/Observations';
  final stopped = Completer<void>();
  void stop() {
    if (!stopped.isCompleted) stopped.complete();
  }

  late final StreamController<Map<String, dynamic>> output;
  Future<void> listen() async {
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    final client =
        MqttServerClient.withPort(
            'wss://tld.iot.hamburg.de/mqtt',
            'prio$id',
            443,
            maxConnectionAttempts: 1,
          )
          ..useWebSocket = true
          ..websocketProtocols = ['mqtt']
          ..setProtocolV311()
          ..connectionTimeout = 4000
          ..connectTimeoutPeriod = 3000
          ..keepAlivePeriod = 25
          ..disconnectOnNoResponsePeriod = 8
          ..onDisconnected = stop
          ..onSubscribeFail = (_) => stop();
    StreamSubscription? updates;
    Timer? deadline;
    var announced = false;
    try {
      // Allow the bounded WebSocket and MQTT handshakes to settle before
      // disposing the client. A cancelled lane must never subscribe late.
      final status = await client.connect();
      if (stopped.isCompleted ||
          status?.state != MqttConnectionState.connected) {
        return;
      }
      client.onSubscribed = (name) {
        if (stopped.isCompleted || name != topic) return;
        deadline?.cancel();
        if (!announced) output.add(const {});
        announced = true;
      };
      updates = client.updates!.listen(
        (batch) {
          for (final event in batch) {
            if (stopped.isCompleted) return;
            final message = event.payload;
            if (event.topic != topic ||
                message is! MqttPublishMessage ||
                message.header?.retain != false) {
              continue;
            }
            final observation = _observation(message.payload.message);
            if (observation == null) continue;
            announced = true;
            output.add(observation);
          }
        },
        onError: (Object _) => stop(),
        onDone: stop,
      );
      deadline = Timer(const Duration(seconds: 3), stop);
      if (client.subscribe(topic, MqttQos.atMostOnce) == null) return;
      await stopped.future;
    } on Exception {
      // The subscription owner falls back to REST and applies backoff.
    } finally {
      stop();
      deadline?.cancel();
      await updates?.cancel();
      client.disconnect();
      await output.close();
    }
  }

  output = StreamController(
    onListen: () {
      // A refused HTTP upgrade can also fail asynchronously while Dart
      // detaches the rejected socket, outside the connect() future.
      runZonedGuarded(() => unawaited(listen()), (_, _) {
        stop();
        if (!output.isClosed) unawaited(output.close());
      });
    },
    onCancel: stop,
  );
  return output.stream;
}

Map<String, dynamic>? _observation(List<int> bytes) {
  if (bytes.isEmpty || bytes.length > 65536) return null;
  try {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> ||
        data['phenomenonTime'] is! String ||
        data['resultTime'] is! String ||
        data['result'] is! int) {
      return null;
    }
    return data;
  } on FormatException {
    return null;
  }
}
