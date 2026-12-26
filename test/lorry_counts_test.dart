import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/lorry_counts.dart';

import 'roadwork_fixture.dart';

Object row(
  int n, {
  bool heavy = false,
  int id = 8,
  int mins = 5,
  bool inclusive = false,
  String direction = 'Süd nach Nord',
  double lon = 10,
}) => {
  'Thing': {
    '@iot.id': id,
    'properties': {'richtung': direction},
  },
  'properties': {
    'serviceName': 'HH_STA_Verkehrsdaten_Kfz_Infrarotdetektoren',
    'layerName': 'Anzahl_${heavy ? "Schwerverkehr" : "Kfz"}_Zaehlstelle_5-Min',
  },
  'observedArea': {
    'type': 'Point',
    'coordinates': [lon, 53.55],
  },
  'Observations': [
    {
      'phenomenonTime':
          '${workNow.subtract(Duration(minutes: mins)).toIso8601String()}/${workNow.subtract(Duration(seconds: inclusive ? 1 : 0)).toIso8601String()}',
      'result': n,
    },
  ],
};

void main() {
  test('station, class, time, direction and geometry must all agree', () {
    final h = row(4, heavy: true);
    final pair = motorShares([row(10), h], workNow).single;
    expect(pair.mean, closeTo(5 / 12, 1e-8));
    expect(pair.deviation, greaterThan(0));
    final inclusive = row(4, heavy: true, inclusive: true);
    expect(
      motorShares([row(10, inclusive: true), inclusive], workNow),
      hasLength(1),
    );
    expect(motorShares([row(10), inclusive], workNow), isEmpty);
    for (final wrong in [
      row(3),
      row(10, mins: 15),
      row(10, id: 12),
      row(10, lon: 10.00001),
      row(10, direction: 'Nord nach Süd'),
      row(10, direction: 'Richtung 2'),
    ]) {
      expect(motorShares([h, wrong], workNow), isEmpty);
    }
    expect(motorShares([row(0), row(0, heavy: true)], workNow), isEmpty);
    expect(motorShares([row(10), h, h], workNow), isEmpty);
    expect(
      motorShares([row(10), h], workNow.add(const Duration(minutes: 16))),
      isEmpty,
    );
  });
  test(
    'same cross section never adds two sensors or the missing return direction',
    () {
      final samples = motorShares([
        for (final id in [1, 2]) ...[
          row(70, id: id),
          row(11, heavy: true, id: id),
        ],
      ], workNow);
      expect(samples, hasLength(2));
      expect(heavySites(workRoute(), samples, []).single.share.total, 70);
      expect(
        heavySites(workRoute(lat: [53.555, 53.545]), samples, []),
        isEmpty,
      );
      expect(countUrl(0).queryParameters[r'$top'], '200');
    },
  );
}
