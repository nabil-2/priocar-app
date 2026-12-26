import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/vehicle_probe.dart';

void main() {
  test('manifest declaration is never interpreted as an actual grant', () {
    const report = VehicleProbe({
      'projection': true,
      'fuel': false,
      'mileage': true,
      'report': {
        'rows': [
          {'id': 'auto.mileage', 'status': 'unsupported'},
          {'id': 'auto.range', 'status': 'denied'},
          {'id': 'phone.light', 'status': 'waiting'},
          {'id': 'untrusted', 'status': 'seen'},
        ],
      },
    });
    expect(report.permission('fuel'), 'Nicht freigegeben');
    expect(report.permission('mileage'), 'Freigegeben');
    expect(report.permission('speed'), 'Unbekannt');
    expect(report.rows.map((r) => r.status), [
      'Nicht unterstützt',
      'Nicht freigegeben',
      'Noch keine Messung',
    ]);
  });
  test('no rate from an isolated measurement and accurate stale share', () {
    final row = ProbeRow({
      'callbacks': 1,
      'timed': 1,
      'stale': 1,
      'latency': 2050,
      'id': 'auto.range',
      'status': 'seen',
    });
    expect(row.summary, contains('veraltet 100 %'));
    expect(row.summary, contains('2050 ms'));
    expect(row.summary, isNot(contains('Hz')));
    final many = ProbeRow({
      'callbacks': 4,
      'timed': 3,
      'stale': 1,
      'interval': 500,
      'interval95': 1200,
      'repeated': 1,
      'id': 'auto.speed',
      'status': 'seen',
    });
    expect(many.summary, contains('2,00 Hz'));
    expect(many.summary, contains('33 %'));
    expect(many.summary, contains('1200 ms'));
  });
}
