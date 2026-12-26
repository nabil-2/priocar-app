import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/charge_ports.dart';
import 'package:priobike/drive/charge_register.dart';
import 'package:priobike/drive/route.dart';

const center = LatLng(53.55, 9.99);
const socket = RegisterSocket(
  1,
  'Typ 2 · Steckdose',
  22,
  evse: 'DE*ABC*E100*1',
);
RegisterSite example({
  bool maintenance = false,
  RegisterSocket item = socket,
}) => RegisterSite(
  stationId: '1234567',
  address: 'Beispielstraße',
  point: center,
  stationKw: 18,
  maintenance: maintenance,
  ports: 2,
  sockets: [item, const RegisterSocket(2, 'CCS Combo 2', 11)],
  meters: 150,
);
final now = DateTime.utc(2026, 12, 26, 10);
HamburgReading reading({
  String? evse,
  int id = 7,
  String connector = 'S_TYPE_2',
  String state = 'AVAILABLE',
  LatLng location = center,
  int age = 60,
}) => (
  evse: evse ?? socket.evse!,
  port: ChargePort(
    id,
    Place('Beispiel', location),
    connector,
    state,
    now.subtract(Duration(seconds: age)),
    0,
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'real bundled German index reads only nearby cells including across a boundary',
    () async {
      final index = await ChargeRegister.load();
      expect(index.stationCount, 120105);
      expect(index.portCount, 216454);
      for (final point in [
        const LatLng(53.55, 10),
        const LatLng(52.52, 13.4),
        const LatLng(48.137, 11.575),
      ]) {
        final sites = await index.nearby(point, radiusMeters: 2000);
        expect(sites.length, greaterThan(2));
        expect(
          sites.every(
            (s) =>
                s.meters <= 2000 &&
                s.stationKw > 0 &&
                s.sockets.length >= s.ports,
          ),
          isTrue,
        );
        expect(sites.map((s) => s.stationId).toSet().length, sites.length);
        expect(
          sites.map((s) => s.meters),
          orderedEquals(sites.map((s) => s.meters).toList()..sort()),
        );
        if (point == const LatLng(53.55, 10)) {
          expect(sites.any((s) => s.point.longitude < 10), isTrue);
          expect(sites.any((s) => s.point.longitude > 10), isTrue);
          expect(
            sites.any((s) => s.sockets.any((p) => p.evse != null)),
            isTrue,
          );
        } else {
          expect(
            sites.every((s) => s.sockets.every((p) => p.evse == null)),
            isTrue,
          );
        }
      }
      expect(await index.nearby(const LatLng(0, 0)), isEmpty);
      expect(
        () => index.nearby(center, radiusMeters: 5001),
        throwsFormatException,
      );
      expect(
        () => index.nearby(center, radiusMeters: 0),
        throwsFormatException,
      );
    },
  );

  test(
    'reject malformed or truncated directory and corrupt local data',
    () async {
      expect(
        () => ChargeRegister.fromBytes(ByteData(4)),
        throwsFormatException,
      );
      final raw = await rootBundle.load(ChargeRegister.asset);
      final bytes = ByteData.sublistView(
        Uint8List.fromList(Uint8List.sublistView(raw)),
      );
      final first = bytes.getUint32(24, Endian.little);
      bytes.setUint32(24, 0, Endian.little);
      expect(() => ChargeRegister.fromBytes(bytes), throwsFormatException);
      bytes.setUint32(24, first, Endian.little);
      for (var i = first; i < bytes.lengthInBytes; i += 1) {
        bytes.setUint8(i, 0);
      }
      await expectLater(
        ChargeRegister.fromBytes(bytes).nearby(center),
        throwsFormatException,
      );
    },
  );

  test(
    'match a unique, current Hamburg datastream only by exact EVSE, type and position',
    () {
      final station = example(), live = reading(age: 300);
      expect(hamburgEvse('Ladepunkt DE*ABC*E100*1'), socket.evse);
      expect(hamburgEvse('E-Ladestation DE*ABC*E100'), isNull);
      expect(hamburgEvse('Ladepunkt DE*ABC*E100*1; DE*ABC*E1'), isNull);
      expect(hamburgEvse(7), isNull);
      expect(station.match(socket, [live], now), same(live.port));
      expect(station.choose(socket, 12, [live], now).hamburg, same(live.port));
      for (final readings in <List<HamburgReading>>[
        [],
        [live, reading(id: 8)],
        [live, reading(evse: 'DEABCE1001', id: 10)],
        [live, reading(evse: 'DE*BBB*E1')],
        [reading(evse: 'DEABCE1001')],
        [reading(age: 301)],
        [reading(age: -1)],
        [reading(location: const LatLng(53.551, 9.99))],
        [reading(connector: 'C_CCS_2')],
        [reading(connector: 'S_TYPE_2_CEE_7_7')],
        [reading(state: 'UNKNOWN')],
        [reading(state: 'OTHER')],
      ]) {
        expect(station.match(socket, readings, now), isNull);
      }
    },
  );

  test('allocation must be explicit, positive and within both ratings', () {
    final g = example();
    final selected = g.choose(socket, 12.5, [], now);
    expect(selected.hamburg, isNull);
    expect(selected.portKw, 22);
    expect(selected.stationKw, 18);
    expect(selected.assumedKw, 12.5);
    expect(selected.portNumber, 1);
    expect(selected.stationId, g.stationId);
    for (final v in [double.nan, double.infinity, -1.0, 0.0, 19.0]) {
      expect(() => g.choose(socket, v, [], now), throwsFormatException);
    }
    expect(() => g.choose(g.sockets.last, 12, [], now), throwsFormatException);
    expect(
      () => g.choose(socket, 8, [reading(state: 'CHARGING')], now),
      throwsFormatException,
    );
    expect(
      () => example(maintenance: true).choose(socket, 8, [], now),
      throwsFormatException,
    );
    const unknown = RegisterSocket(1, 'Schuko', null);
    expect(
      () => example(item: unknown).choose(unknown, 2, [], now),
      throwsFormatException,
    );
  });
}
