import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/signal_push.dart';

// Exercise the real MQTT client and its cancellation paths against a local
// WebSocket. The adapter has no test-only host or credentials in production.
class _Loopback implements HttpClient {
  _Loopback(this.port);
  final int port;
  final client = HttpClient();
  Uri? endpoint;

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    endpoint = url;
    return client.openUrl(method, Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _topic = 'v1.1/Datastreams(2421)/Observations';
const _observation = {
  'resultTime': '2026-12-22T05:29:04Z',
  'phenomenonTime': '2026-12-22T05:29:03Z',
  'result': 3,
};

List<int> _publish(
  String json, {
  String topic = _topic,
  bool retained = false,
}) {
  final data = [0, topic.length, ...ascii.encode(topic), ...utf8.encode(json)];
  return [
    retained ? 0x31 : 0x30,
    if (data.length < 128)
      data.length
    else ...[
      128 + data.length % 128,
      data.length ~/ 128,
    ],
    ...data,
  ];
}

void main() {
  late WebSocket socket;
  late StreamIterator<List<int>> packets;
  late StreamSubscription<Map<String, dynamic>> subscription;
  final changes = <Map<String, dynamic>>[];
  late Completer<void> ended;
  late Completer<void> received;
  setUp(() async {
    changes.clear();
    ended = Completer<void>();
    received = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final loopback = _Loopback(server.port);
    addTearDown(() async {
      await subscription.cancel();
      await socket.close();
      await server.close(force: true);
      loopback.client.close(force: true);
    });
    subscription = HttpOverrides.runZoned(
      () => hamburgSignalChanges(2421).listen((row) {
        changes.add(row);
        if (row.isNotEmpty && !received.isCompleted) received.complete();
      }, onDone: ended.complete),
      createHttpClient: (_) => loopback,
    );
    socket = await WebSocketTransformer.upgrade(
      await server.first,
      protocolSelector: (protocols) => protocols.single,
    );
    expect(socket.protocol, 'mqtt');
    expect(loopback.endpoint?.scheme, 'https');
    expect(loopback.endpoint?.host, 'tld.iot.hamburg.de');
    expect(loopback.endpoint?.port, 443);
    expect(loopback.endpoint?.path, '/mqtt');
    packets = StreamIterator(socket.cast<List<int>>());
    expect(await packets.moveNext(), isTrue);
    final connect = packets.current;
    expect(connect.first, 0x10);
    expect(connect.sublist(4, 9), [...ascii.encode('MQTT'), 4]);
    expect(connect[9] & 2, 2); // Clean session.
    expect(ascii.decode(connect.sublist(14)), isNotEmpty);
  });

  Future<void> subscribe({bool reject = false}) async {
    socket.add([0x20, 2, 0, 0]); // CONNACK
    expect(await packets.moveNext(), isTrue);
    final sub = packets.current;
    expect(sub.first, 0x82);
    expect(ascii.decode(sub.sublist(6, sub.length - 1)), _topic);
    socket.add([0x90, 3, sub[2], sub[3], reject ? 0x80 : 0]); // SUBACK
  }

  test(
    'one acknowledgement, then only valid changes on the chosen lane',
    () async {
      await subscribe();
      final payload = jsonEncode(_observation);
      socket.add(_publish(payload, topic: _topic.replaceFirst('2421', '2422')));
      socket.add(_publish(payload, retained: true));
      socket.add(_publish('{'));
      socket.add(_publish('{}'));
      socket.add(_publish(payload));
      await received.future;
      await socket.close();
      await ended.future;
      expect(changes, [<String, dynamic>{}, _observation]);
    },
  );

  test('cancel before CONNACK never subscribes to an abandoned lane', () async {
    await subscription.cancel();
    socket.add([0x20, 2, 0, 0]);
    expect(await packets.moveNext(), isTrue);
    expect(packets.current, [0xe0, 0]); // DISCONNECT
    expect(changes, isEmpty);
  });

  test('a rejected lane ends the stream without a ready marker', () async {
    await subscribe(reject: true);
    await ended.future;
    expect(changes, isEmpty);
  });
}
