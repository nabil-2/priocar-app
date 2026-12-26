import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/bus_lanes.dart';
import 'package:priobike/drive/route.dart';
import 'roadwork_fixture.dart';

void main() {
  test('Hamburg convention, parallel alignment, two approaches and levels', () {
    final data = readBusLanes(
      Uint8List.fromList(
        utf8.encode(
          collection('''
      <w:member><hh:busfahrstreifen g:id="b">
      <hh:wnr_strassenname>Musterstraße</hh:wnr_strassenname>
      <hh:radfahrer>Ja</hh:radfahrer>
      <hh:taxi>Nein</hh:taxi>
      <hh:bemerkung>zeitlich begrenzt</hh:bemerkung>
      <hh:geom><g:LineString srsName="EPSG:4326"><g:posList>10 53.55 10 53.551 10 53.552</g:posList></g:LineString></hh:geom>
      </hh:busfahrstreifen></w:member>'''),
        ),
      ),
      workNow,
    );
    expect(data.rows.single.bikes, isTrue);
    expect(data.rows.single.taxis, isFalse);
    for (final lat in [
      [53.545, 53.555],
      [53.555, 53.545],
    ]) {
      final spans = busOverlaps(workRoute(lat: lat), data.rows, []);
      expect(spans, hasLength(1));
      expect(spans.single.end - spans.single.start, closeTo(222, 2));
      expect(busUncertain(spans, spans.single.end + 10), isTrue);
      expect(busUncertain(spans, spans.single.end + 450), isFalse);
    }
    expect(busOverlaps(workRoute(lon: 10.00035), data.rows, []), isEmpty);
    expect(
      busOverlaps(workRoute(street: 'Querstraße'), data.rows, []),
      isEmpty,
    );
    expect(
      busOverlaps(workRoute(), data.rows, [
        (start: 0.0, end: 1000.0, kind: 'tunnel', name: ''),
      ]),
      isEmpty,
    );
  });
  test(
    'directed car access excludes missing links and temporary bus approach',
    () {
      final graph = <List<LaneLink>>[
        [
          (car: true, next: {0}),
          (car: null, next: {1}),
          (car: false, next: {1}),
          (car: true, next: {1}),
        ],
        [
          (car: false, next: {0}),
          (car: true, next: {0}),
        ],
      ];
      expect(carLanes(graph, {0}), {3});
      expect(carLanes(graph, {1}), isEmpty);
    },
  );
  test('suppress guidance on the phone and projection without losing turn', () {
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [10, 53.545],
              [10, 53.548],
              [10, 53.55],
            ],
          },
          'duration': 63,
          'legs': [
            {
              'steps': [
                {
                  'name': 'Musterstraße',
                  'maneuver': {
                    'type': 'depart',
                    'location': [10, 53.545],
                  },
                  'intersections': [
                    {
                      'location': [10, 53.548],
                      'lanes': [
                        {
                          'valid': true,
                          'indications': ['straight'],
                          'valid_indication': 'straight',
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ],
    });
    final before = route.progress(const LatLng(53.545, 10));
    expect(before.guidance, isNotNull);
    expect(route.projectionLanes, hasLength(1));
    route.setLaneUncertainty(true);
    expect(before.guidance, isNull);
    expect(route.projectionLanes, isEmpty);
    route.setLaneUncertainty(false);
    expect(before.guidance, isNotNull);
    expect(route.projectionLanes, hasLength(1));
    route.setLaneUncertainty(true);
    route.restrictLaneGuidance((at) => at < 400);
    route.setLaneUncertainty(false);
    expect(route.projectionLanes, isEmpty);
    expect(before.guidance, isNull);
    expect(
      route.progress(const LatLng(53.545, 10)).instruction,
      before.instruction,
    );
  });
}
