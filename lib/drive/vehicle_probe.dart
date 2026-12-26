import 'package:flutter/services.dart';

const probeNames = <String, String>{
  'phone.location': 'Telefon · GPS',
  'phone.gyro': 'Telefon · Drehrate',
  'phone.accel': 'Telefon · Beschleunigung',
  'phone.light': 'Telefon · Licht',
  'phone.pressure': 'Telefon · Luftdruck',
  'auto.speed': 'Android Auto · Tempo',
  'auto.range': 'Android Auto · Reichweite',
  'auto.model': 'Android Auto · Modell',
  'auto.profile': 'Android Auto · Antrieb',
  'auto.connector': 'Android Auto · Anschlüsse',
  'auto.mileage': 'Android Auto · Kilometerstand',
  'auto.location': 'Android Auto · Position',
  'auto.gyro': 'Android Auto · Drehrate',
  'auto.accel': 'Android Auto · Beschleunigung',
  'auto.compass': 'Android Auto · Kompass',
};
String probeStatus(Object? code) => switch (code) {
  'waiting' => 'Noch keine Messung',
  'denied' => 'Nicht freigegeben',
  'unsupported' => 'Nicht unterstützt',
  'disconnected' => 'Nicht verbunden',
  'unavailable' => 'Momentan nicht verfügbar',
  'seen' => 'Meldung empfangen',
  'limit' => 'Messgrenze erreicht',
  _ => 'Status unbekannt',
};

class ProbeRow {
  ProbeRow(this.raw);
  final Map raw;
  String get name => probeNames[raw['id']] ?? 'Weitere Quelle';
  String get status => probeStatus(raw['status']);
  int count(String key) =>
      raw[key] is int && raw[key] >= 0 ? raw[key] as int : 0;
  String measure(String key) {
    final v = raw[key];
    if (v is! num || !v.isFinite || v < 0) return '–';
    return '${v.toStringAsFixed(v.round() == v ? 0 : 1).replaceFirst('.', ',')} ms';
  }

  String get summary {
    final timed = count('timed'),
        invalid = count('invalid'),
        repeated = count('repeated');
    final interval = raw['interval'];
    final rate = interval is num && interval.isFinite && interval > 0
        ? '${(1000 / interval).toStringAsFixed(2).replaceFirst('.', ',')} Hz'
        : '–';
    final share = timed > 0
        ? '${(100 * count('stale') / timed).round()} %'
        : '–';
    return [
      status,
      if (count('callbacks') > 0) ...[
        '$timed datierte Meldungen · typische Rate $rate',
        'Abstand · Median ${measure('interval')} · P95 ${measure('interval95')}',
        'Latenz · Median ${measure('latency')} · P95 ${measure('latency95')}',
        '${count('gaps')} längere Pausen · veraltet $share',
        '$invalid ohne gültige Uhr · $repeated doppelt oder älter',
      ],
    ].join('\n');
  }
}

class VehicleProbe {
  const VehicleProbe(this.data);
  static const channel = MethodChannel('priocar/vehicle_probe');
  final Map data;
  static Future<VehicleProbe> request(String method, {double? antenna}) async {
    final raw = await channel.invokeMethod<Map>(
      method,
      method == 'start' ? antenna : null,
    );
    if (raw == null) {
      throw const FormatException('Diagnose nicht verfügbar');
    }
    return VehicleProbe(raw);
  }

  static Future<bool> mileage() async =>
      (await channel.invokeMethod<bool>('mileage')) == true;
  bool get running => data['running'] == true;
  Map get report => data['report'] is Map ? data['report'] as Map : const {};
  Iterable<ProbeRow> get rows =>
      (report['rows'] is List ? report['rows'] as List : const [])
          .whereType<Map>()
          .where((s) => probeNames.containsKey(s['id']))
          .map(ProbeRow.new);
  String permission(String name) => switch (data[name]) {
    true => 'Freigegeben',
    false => 'Nicht freigegeben',
    _ => 'Unbekannt',
  };
  int get seconds => report['elapsed'] is int
      ? ((report['elapsed'] as int) ~/ 1000).clamp(0, 60)
      : 0;
}
