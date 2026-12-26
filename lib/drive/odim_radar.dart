import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart' show LatLng;

/// DWD DE1200, WGS84 polar stereographic, 1 km cells. The raster starts at
/// the north-west corner, x grows east and row numbers grow south.
int? radarCell(LatLng p) {
  if (!(p.latitude >= 45 &&
      p.latitude <= 57 &&
      p.longitude >= 2 &&
      p.longitude <= 20)) {
    return null;
  }
  const e = .08181919084262, a = 6378137.0;
  const phi = math.pi / 3;
  final m = math.cos(phi) / math.sqrt(1 - math.pow(e * math.sin(phi), 2));
  double t(double lat) {
    final es = e * math.sin(lat);
    return math.tan(math.pi / 4 - lat / 2) *
        math.pow((1 + es) / (1 - es), e / 2);
  }

  final r = a * m * t(p.latitudeInRad) / t(phi);
  final lon = (p.longitude - 10) * math.pi / 180;
  final x = ((543196.835217764 + r * math.sin(lon)) / 1000).round();
  final y = ((r * math.cos(lon) - 3622588.861931002) / 1000).round();
  if (x < 0 || x >= 1100 || y < 0 || y >= 1200) return null;
  return y * 1100 + x;
}

class _GridSink implements Sink<List<int>> {
  _GridSink(int length) : bytes = Uint8List(length);
  final Uint8List bytes;
  int _cursor = 0;
  @override
  void add(List<int> part) {
    if (_cursor + part.length > bytes.length) {
      throw const FormatException('Radar size');
    }
    bytes.setAll(_cursor, part);
    _cursor += part.length;
  }

  @override
  void close() {
    if (_cursor != bytes.length) {
      throw const FormatException('Short radar grid');
    }
  }
}

/// Strict reader only for DWD's single, full-size, zlib-compressed ODIM
/// data chunk in HDF5 v0 with scalar v1 attributes. Never follow external
/// links. Reject new layouts instead of guessing offsets or units.
class OdimGrid {
  OdimGrid(this.bytes) : data = ByteData.sublistView(bytes) {
    if (bytes.length < 12000 ||
        bytes.length > 10 * 1024 * 1024 ||
        data.getUint64(0) != 0x894844460d0a1a0a ||
        bytes[8] != 0 ||
        bytes[13] != 8 ||
        bytes[14] != 8 ||
        _u64(40) != bytes.length) {
      throw const FormatException('HDF5 header');
    }
    for (var i = 8; i < math.min(65536, bytes.length - 64); i++) {
      if (bytes[i] == 84 &&
          _u32(i) == 0x45455254 &&
          bytes[i + 4] == 1 &&
          bytes[i + 5] == 0 &&
          _u16(i + 6) == 1) {
        if (_u32(i + 28) != 0 ||
            _u64(i + 32) != 0 ||
            _u64(i + 40) != 0 ||
            _u64(i + 48) != 0) {
          throw const FormatException('Chunk layout');
        }
        _length = _u32(i + 24);
        _address = _u64(i + 56);
        _header = i;
        break;
      }
    }
    if (_header == 0 ||
        _address <= _header ||
        _address + _length > bytes.length ||
        _length < 6) {
      throw const FormatException('Data chunk');
    }
    final proj = text('projdef');
    if (number('xsize') != 1100 ||
        number('ysize') != 1200 ||
        number('xscale') != 1000 ||
        number('yscale') != 1000 ||
        ![
          '+proj=stere',
          '+lat_ts=60',
          '+lat_0=90',
          '+lon_0=10',
          '+x_0=543196.83521776402',
          '+y_0=3622588.8619310022',
          '+units=m',
          '+a=6378137',
          '+b=6356752.3142451802',
        ].every(proj.split(' ').contains)) {
      throw const FormatException('Radar projection');
    }
  }
  final Uint8List bytes;
  final ByteData data;
  int _header = 0, _address = 0, _length = 0;
  int _u16(int i) => data.getUint16(i, Endian.little);
  int _u32(int i) => data.getUint32(i, Endian.little);
  int _u64(int i) => data.getUint64(i, Endian.little);

  ({int type, int size, int offset}) _attribute(String key) {
    final name = ascii.encode('$key\u0000');
    int pad(int v) => (v + 7) & ~7;
    for (var i = 8; i < _header - name.length; i += 8) {
      if (bytes[i] != name.first ||
          bytes[i - 8] != 1 ||
          _u16(i - 6) != name.length) {
        continue;
      }
      var matches = true;
      for (var j = 1; j < name.length; j++) {
        if (name[j] != bytes[i + j]) {
          matches = false;
          break;
        }
      }
      if (!matches) continue;
      final dtype = i + pad(name.length);
      final value = dtype + pad(_u16(i - 4)) + pad(_u16(i - 2));
      final len = _u32(dtype + 4);
      if (len < 1 || len > 512 || value + len > _header) break;
      return (type: bytes[dtype] & 15, size: len, offset: value);
    }
    throw FormatException('Radar attribute $key');
  }

  String text(String key) {
    final attr = _attribute(key);
    if (attr.type != 3) throw const FormatException('Radar string');
    return ascii.decode(
      bytes
          .sublist(attr.offset, attr.offset + attr.size)
          .takeWhile((b) => b != 0)
          .toList(),
    );
  }

  double number(String key) {
    final a = _attribute(key);
    if (a.size == 8 && a.type == 0) return _u64(a.offset).toDouble();
    if (a.size == 8 && a.type == 1) {
      return data.getFloat64(a.offset, Endian.little);
    }
    throw const FormatException('Radar number');
  }

  DateTime time(String prefix) {
    final raw = text('${prefix}date') + text('${prefix}time');
    if (!RegExp(r'^\d{14}$').hasMatch(raw)) {
      throw const FormatException('Radar date');
    }
    return DateTime.parse('${raw.substring(0, 8)}T${raw.substring(8)}Z');
  }

  ByteData grid(int width) {
    final sink = _GridSink(1200 * 1100 * width);
    final decoder = ZLibDecoder().startChunkedConversion(sink);
    for (var i = _address; i < _address + _length; i += 4096) {
      decoder.add(
        Uint8List.sublistView(bytes, i, math.min(i + 4096, _address + _length)),
      );
    }
    decoder.close();
    return ByteData.sublistView(sink.bytes);
  }
}
