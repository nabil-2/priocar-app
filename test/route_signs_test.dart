import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/route_signs.dart';
import 'roadwork_fixture.dart';

String row(
  int order, {
  int angle = 0,
  String reading = 'in Stationsrichtung',
  double lon = 10.00005,
  String street = 'Musterstraße',
}) =>
    '''
<w:member><hh:verkehrszeichen g:id="s$order">
<hh:aufstell_id>4</hh:aufstell_id><hh:vz_nr>${order == 1 ? "274-30" : "1040-30"}</hh:vz_nr>
<hh:strassenname>$street</hh:strassenname><hh:azimut>$angle</hh:azimut>
<hh:lesbarkeit>$reading</hh:lesbarkeit><hh:sortierung>$order</hh:sortierung>
<hh:erfassungsdatum>2021-08-03</hh:erfassungsdatum>
<hh:variabler_text>${order == 1 ? "" : "22–6 h"}</hh:variabler_text>
<hh:geom><g:Point srsName="EPSG:4326"><g:pos>$lon 53.55</g:pos></g:Point></hh:geom>
</hh:verkehrszeichen></w:member>
''';

void main() {
  List<SignGroup> match(String rows, {bool reverse = false}) {
    final parsed = readSigns(
      Uint8List.fromList(utf8.encode(collection(rows))),
      workNow,
    );
    return signGroups(
      workRoute(lat: reverse ? [53.555, 53.545] : [53.545, 53.555]),
      parsed.rows,
      workNow,
      [],
    );
  }

  test('inventory remains a dated ordered group including time plates', () {
    final posts = match(row(2) + row(1));
    expect(posts.single.signs.last.text, '22–6 h');
    expect(posts.single.signs.first.captured.year, 2021);
    expect(match(row(2)), isEmpty);
    expect(match(row(1) + row(3)), isEmpty);
  });
  test(
    'reader heading, opposite approach, transverse, parallel road and level',
    () {
      expect(match(row(1), reverse: true), isEmpty);
      expect(match(row(1, angle: 180), reverse: true), hasLength(1));
      expect(match(row(1, reading: 'quer')), isEmpty);
      expect(match(row(1, street: 'Nebenstraße')), isEmpty);
      expect(match(row(1, lon: 10.0004)), isEmpty);
      expect(match(row(1) + row(2, angle: 180)), isEmpty);
      final group = match(row(1)).single;
      expect(
        signGroups(workRoute(), group.signs, workNow, [
          (start: 0.0, end: 620.0, kind: 'bridge', name: ''),
        ]),
        isEmpty,
      );
    },
  );
  test('explicit city query only carries a coarse box and a hard limit', () {
    final url = signUrl(const LatLng(53.550123, 10.000135));
    expect(url.queryParameters['count'], '300');
    expect(
      url.queryParameters['bbox'],
      '9.9980,53.5485,10.0020,53.5515,EPSG:4326',
    );
  });
}
