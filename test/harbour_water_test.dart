import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/harbour_water.dart';
import 'package:priobike/drive/harbour_zone.dart';
import 'roadwork_fixture.dart';

void main() {
  DateTime t(int minutes) => workNow.add(Duration(minutes: minutes));
  String gauge(List<int> levels) => jsonEncode([
    for (final (i, h) in levels.indexed)
      {
        'timestamp': t(5 * (i - levels.length + 1)).toIso8601String(),
        'value': h,
      },
  ]);
  test('falling gauge, outlier, stale observation, unknown datum', () {
    final level = HarbourWater.parse(
      gauge([530, 525, 520, 910, 510, 505, 500]),
      workNow,
    );
    expect(level.trend, -60);
    expect(level.summary(workNow), contains('fallend'));
    expect(level.summary(workNow), contains('über Pegelnull'));
    expect(level.summary(workNow), isNot(contains('NHN')));
    expect(level.summary(t(21)), contains('veraltet'));
    expect(HarbourWater.parse(gauge([500, 510]), workNow).trend, isNull);
    expect(() => HarbourWater.parse('[]', workNow), throwsFormatException);
  });
  test('official storm alert with expiry, future and cancellation', () {
    final alert = <String, Object>{
      'status': 'Actual',
      'msgType': 'Alert',
      'sent': t(-3).toIso8601String(),
      'info': [
        {'headline': 'Sturmflut', 'expires': t(60).toIso8601String()},
      ],
    };
    expect(floodAlert(alert, workNow), isNotNull);
    expect(floodAlert(alert, t(60)), isNull);
    expect(floodAlert(alert, t(-4)), isNull);
    expect(floodAlert({...alert, 'msgType': 'Cancel'}, workNow), isNull);
    expect(floodAlert({...alert, 'status': 'Test'}, workNow), isNull);
  });
  test('exclude holes and protected hinterland from a named polygon', () {
    final data = Uint8List.fromList(
      utf8.encode(
        collection('''
      <w:member xmlns:a="http://www.deegree.org/app"><a:evakuierungsgebiete>
      <a:gn>Beispiel</a:gn><a:geom><g:Polygon srsName="EPSG:4326">
      <g:exterior><g:LinearRing><g:posList>9.9 53.5 10 53.5 10 53.6 9.9 53.6 9.9 53.5</g:posList></g:LinearRing></g:exterior>
      <g:interior><g:LinearRing><g:posList>9.92 53.52 9.98 53.52 9.98 53.58 9.92 53.58 9.92 53.52</g:posList></g:LinearRing></g:interior>
      </g:Polygon></a:geom></a:evakuierungsgebiete></w:member>'''),
      ),
    );
    expect(zonesAt(data, const LatLng(53.51, 9.95)), ['Beispiel']);
    expect(zonesAt(data, const LatLng(53.55, 9.95)), isEmpty);
    expect(zonesAt(data, const LatLng(53.7, 9.95)), isEmpty);
  });
}
