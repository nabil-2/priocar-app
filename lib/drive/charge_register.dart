import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:latlong2/latlong.dart' show LatLng;

import 'charge_ports.dart';
import 'municipal_data.dart';

/// Datastream names refer to a physical EVSE. The numeric SensorThings ID
/// is unrelated to the nationwide register ID.
typedef HamburgReading = ({String evse, ChargePort port});
final _evse = RegExp(r'^DE\*?[A-Z0-9]{3}\*?E[A-Z0-9]+(?:\*[A-Z0-9]+)*$');

String? hamburgEvse(Object? name) {
  const prefix = 'Ladepunkt ';
  if (name is! String || !name.startsWith(prefix)) return null;
  final id = name.substring(prefix.length).trim();
  return id.length <= 36 && _evse.hasMatch(id) ? id : null;
}

class RegisterSocket {
  const RegisterSocket(
    this.portNumber,
    this.connector,
    this.portKw, {
    this.evse,
  });
  final int portNumber;
  final String connector;
  final double? portKw;
  final String? evse;
}

class RegisterSite {
  const RegisterSite({
    required this.stationId,
    required this.address,
    required this.point,
    required this.stationKw,
    required this.maintenance,
    required this.ports,
    required this.sockets,
    required this.meters,
  });
  final String stationId, address;
  final LatLng point;
  final double stationKw, meters;
  final bool maintenance;
  final int ports;
  // Several entries can share one physical port. Never count them as bays.
  final List<RegisterSocket> sockets;

  ChargePort? match(
    RegisterSocket socket,
    List<HamburgReading> readings,
    DateTime now,
  ) {
    final id = socket.evse;
    if (maintenance || id == null || !sockets.contains(socket)) return null;
    final key = id.replaceAll('*', '');
    HamburgReading? match;
    for (final r in readings) {
      if (r.evse.replaceAll('*', '') != key) continue;
      if (match != null || r.evse != id) return null;
      match = r;
    }
    if (match == null) return null;
    final port = match.port;
    final type = switch (port.connector) {
      'S_TYPE_2' => _connectors[0],
      'C_CCS_2' => _connectors[2],
      _ => null,
    };
    if (socket.connector != type ||
        readings.where((r) => r.port.id == port.id).length != 1 ||
        !(nearbyDistance(port.place.point, point) <= 25) ||
        !freshReport(port.observed, now, 5) ||
        !const {
          'AVAILABLE',
          'OCCUPIED',
          'RESERVED',
          'UNAVAILABLE',
          'FAULTED',
          'PREPARING',
          'CHARGING',
          'SUSPENDEDEV',
          'SUSPENDEDEVSE',
          'FINISHING',
        }.contains(port.status)) {
      return null;
    }
    return port;
  }

  RegisterChoice choose(
    RegisterSocket socket,
    double assumedKw,
    List<HamburgReading> readings,
    DateTime now,
  ) {
    final live = match(socket, readings, now);
    final power = socket.portKw;
    if (maintenance ||
        !sockets.contains(socket) ||
        live?.blocked == true ||
        power == null ||
        !(assumedKw > 0 && assumedKw <= power && assumedKw <= stationKw)) {
      throw const FormatException('Zuteilung und Ladepunkt prüfen.');
    }
    return RegisterChoice._(this, socket, assumedKw, live);
  }
}

/// Explicit local assumption. No tariff or live availability is inferred.
class RegisterChoice {
  const RegisterChoice._(
    this._site,
    this._socket,
    this.assumedKw,
    this.hamburg,
  );
  final RegisterSite _site;
  final RegisterSocket _socket;
  final double assumedKw;
  final ChargePort? hamburg;
  LatLng get point => _site.point;
  String get address => _site.address;
  String get stationId => _site.stationId;
  double get stationKw => _site.stationKw;
  String get connector => _socket.connector;
  int get portNumber => _socket.portNumber;
  double get portKw => _socket.portKw!;
}

const _connectors = [
  'Typ 2 · Steckdose',
  'Typ 2 · Kabel',
  'CCS Combo 2',
  'CHAdeMO',
  'Schuko',
  'MCS',
  'Typ 1 · Steckdose',
  'CEE 5-polig',
  'CEE 3-polig',
  'Tesla DC Typ 2',
];
const _invalid = FormatException('Laderegister beschädigt oder veraltet.');
const _header = 20, _entry = 12, _maxBlock = 1024 * 1024;
int _word(ByteData bytes, int i) => bytes.getUint32(i, Endian.little);

/// Local asset only. Directory of 0.1° cells, each independently compressed.
/// Inflate just the relevant cells off the UI isolate on Android.
class ChargeRegister {
  static const asset = 'assets/drive/charging.pcr';
  static const version = '08.12.2026';
  static Future<ChargeRegister> load() async =>
      ChargeRegister.fromBytes(await rootBundle.load(asset));
  ChargeRegister.fromBytes(this._data) {
    final n = _data.lengthInBytes;
    if (n < _header ||
        n > 5000000 ||
        _data.getUint32(0) != 0x50435231 ||
        _word(_data, 4) != 20261208 ||
        stationCount == 0 ||
        portCount < stationCount ||
        portCount > stationCount * 6 ||
        _cells == 0 ||
        _cells > 10000 ||
        _header + _cells * _entry >= n) {
      throw _invalid;
    }
    var lastKey = 0, lastOffset = 0;
    for (var i = 0; i < _cells; i++) {
      final at = _header + i * _entry;
      final key = _word(_data, at),
          offset = _word(_data, at + 4),
          raw = _word(_data, at + 8);
      if (key <= lastKey ||
          offset <= lastOffset ||
          offset >= n ||
          (i == 0 && offset != _header + _cells * _entry) ||
          raw < 20 ||
          raw > _maxBlock) {
        throw _invalid;
      }
      lastKey = key;
      lastOffset = offset;
    }
  }
  final ByteData _data;
  int get stationCount => _word(_data, 8);
  int get portCount => _word(_data, 12);
  int get _cells => _word(_data, 16);

  Future<List<RegisterSite>> nearby(LatLng center, {int radiusMeters = 1000}) {
    if (radiusMeters < 1 ||
        radiusMeters > 5000 ||
        !center.latitude.isFinite ||
        !center.longitude.isFinite ||
        center.latitude.abs() > 90 ||
        center.longitude.abs() > 180) {
      throw const FormatException('Suchgebiet prüfen.');
    }
    return compute(_query, (index: this, center: center, radius: radiusMeters));
  }

  static List<RegisterSite> _query(
    ({ChargeRegister index, LatLng center, int radius}) q,
  ) {
    final point = q.center, index = q.index, radius = q.radius;
    final y = point.latitude, x = point.longitude;
    // At German latitudes a degree spans >109 km N/S and >60 km E/W.
    final results = <RegisterSite>[];
    for (
      var lat = ((y - radius / 109000) * 10).floor();
      lat <= ((y + radius / 109000) * 10).floor();
      lat++
    ) {
      for (
        var lon = ((x - radius / 60000) * 10).floor();
        lon <= ((x + radius / 60000) * 10).floor();
        lon++
      ) {
        if (lat < 472 || lat > 551 || lon < 58 || lon > 151) continue;
        final key = lat * 1000 + lon;
        final block = index._block(key);
        if (block == null) continue;
        final reader = _Reader(block);
        while (reader.hasNext) {
          final site = reader.site(key, point);
          if (site.meters <= radius) results.add(site);
        }
      }
    }
    results.sort((a, b) {
      final d = a.meters.compareTo(b.meters);
      return d == 0 ? a.stationId.compareTo(b.stationId) : d;
    });
    return results;
  }

  Uint8List? _block(int key) {
    var lo = 0, hi = _cells;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      final at = _header + mid * _entry;
      final value = _word(_data, at);
      if (value < key) {
        lo = mid + 1;
      } else if (value > key) {
        hi = mid;
      } else {
        final start = _word(_data, at + 4),
            end = mid + 1 < _cells
                ? _word(_data, at + _entry + 4)
                : _data.lengthInBytes;
        final sink = _BlockSink(_word(_data, at + 8));
        try {
          final decoder = zlib.decoder.startChunkedConversion(sink);
          decoder.add(Uint8List.sublistView(_data, start, end));
          decoder.close();
          return sink.bytes;
        } on Exception {
          throw _invalid;
        }
      }
    }
    return null;
  }
}

class _BlockSink extends ByteConversionSinkBase {
  _BlockSink(int length) : bytes = Uint8List(length);
  final Uint8List bytes;
  int pos = 0;
  @override
  void add(List<int> part) {
    if (pos + part.length > bytes.length) throw _invalid;
    bytes.setRange(pos, pos + part.length, part);
    pos += part.length;
  }

  @override
  void close() {
    if (pos != bytes.length) throw _invalid;
  }
}

class _Reader {
  _Reader(Uint8List block) : data = ByteData.sublistView(block);
  final ByteData data;
  int pos = 0;
  bool get hasNext => pos < data.lengthInBytes;
  int _take(int n) {
    final start = pos;
    pos += n;
    if (pos > data.lengthInBytes) throw _invalid;
    return start;
  }

  int u8() => data.getUint8(_take(1));
  int u16() => data.getUint16(_take(2), Endian.little);
  int u32() => _word(data, _take(4));
  String text() {
    final start = _take(u8());
    return utf8.decode(Uint8List.sublistView(data, start, pos));
  }

  RegisterSite site(int key, LatLng center) {
    final sid = u32(),
        lat = u32(),
        lon = u32(),
        station = u16(),
        flags = u8(),
        count = flags & 127;
    final address = text();
    if (sid < 1000000 ||
        sid > 9999999 ||
        lat ~/ 100000 * 1000 + lon ~/ 100000 != key ||
        address.isEmpty ||
        station == 0 ||
        count < 1 ||
        count > 6) {
      throw _invalid;
    }
    final point = LatLng(lat / 1e6, lon / 1e6);
    final sockets = <RegisterSocket>[];
    for (var i = 1; i <= count; i++) {
      final n = u8(), evse = text();
      if (n < 1 ||
          n > _connectors.length ||
          evse.isNotEmpty && (n != 1 || !_evse.hasMatch(evse))) {
        throw _invalid;
      }
      for (var j = 0; j < n; j++) {
        final type = u8(), power = u16();
        if (type >= _connectors.length) throw _invalid;
        sockets.add(
          RegisterSocket(
            i,
            _connectors[type],
            power == 0 ? null : power / 10,
            evse: evse.isEmpty ? null : evse,
          ),
        );
      }
    }
    return RegisterSite(
      stationId: '$sid',
      address: address,
      point: point,
      stationKw: station / 10,
      maintenance: flags & 128 != 0,
      ports: count,
      sockets: List.unmodifiable(sockets),
      meters: nearbyDistance(center, point),
    );
  }
}
